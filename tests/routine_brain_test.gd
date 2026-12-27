extends Node

## Phase-4 brain pieces: the day-guard routine end to end on a fixture
## level — patrol a two-point circuit for 2 laps, gather a visible apple,
## go home through a locked door (unlock, enter, close, lock), move to
## the rest spot inside, wait out the wait phase, and resume patrolling.
## The door sits in a terrain wall column so the only short way east is
## through it; the guard carries an equipped key for its lock.

var failures: PackedStringArray = []

var _human_race: RaceData = null
var _main_hand: AnatomyData = null
var _base_abilities: AbilityScores = null
var _day_guard_tree: BehaviorTree = null
var _apple_data: ItemData = null
var _wall_terrain: TerrainData = null

var _level: Level = null
var _board: Board = null
var _actions: EntityActions = null
var _perception: Perception = null


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_human_race = load(
			"res://resources/races/human.tres") as RaceData
	_main_hand = load(
			"res://resources/bodyparts/shared/main_hand.tres") as AnatomyData
	_day_guard_tree = load(
			"res://ai/brains/day_guard.tres") as BehaviorTree
	_apple_data = load(
			"res://resources/items/foods/apple.tres") as ItemData
	_wall_terrain = load(
			"res://resources/terrain/wall.tres") as TerrainData
	_expect(_human_race != null and _main_hand != null
			and _day_guard_tree != null and _apple_data != null
			and _wall_terrain != null,
			"Routine brain content should load.")
	if (_human_race and _main_hand and _day_guard_tree
			and _apple_data and _wall_terrain):
		_base_abilities = AbilityScores.new()
		for code: StringName in AbilityScores.CODES:
			_base_abilities.set_score(code, 10)
		await _test_day_guard_routine()
	_report_and_finish()


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _report_and_finish() -> void:
	if failures.is_empty():
		print("Routine brain tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _test_day_guard_routine() -> void:
	_setup_world()
	# Wall column at x=5 with the house door at (5,0); the guard's home
	# side is west, the rest spot two tiles east of the door.
	for y: int in range(-8, 9):
		if y != 0:
			_board.set_terrain(Vector2i(5, y), _wall_terrain)
	var door: Door = _make_door(Vector2i(5, 0))
	var guard: Entity = _place_guard(Vector2i(0, 0))
	_place_patrol_point(&"test", 0, Vector2i(0, 2))
	_place_patrol_point(&"test", 1, Vector2i(0, -2))
	var apple: Item = _place_item(
			"res://scenes/items/foods/apple.tscn", Vector2i(1, 1))
	await _settle_brain(guard)
	var brain: BrainComponent = guard.brain as BrainComponent
	var phases_seen: Array[StringName] = []
	var collected_apple: bool = false
	var door_locked_inside: bool = false
	var waited_inside: bool = false
	var completed: bool = false
	for _turn: int in 400:
		_begin_turn(guard)
		_brain_turn(guard)
		var phase: StringName = brain.bt_player.get_blackboard().get_var(
				BrainBlackboard.ROUTINE_PHASE, &"", false)
		if phases_seen.is_empty() or phases_seen.back() != phase:
			phases_seen.append(phase)
		if guard.inventory.has(apple):
			collected_apple = true
		if (phase == &"rest" and door.is_locked()
				and _board.get_origin(guard).x > 5):
			door_locked_inside = true
		if phase == &"wait" and _board.get_origin(guard).x > 5:
			waited_inside = true
		if (phases_seen.size() >= 6
				and phases_seen[0] == &"patrol"
				and phases_seen.back() == &"patrol"
				and waited_inside):
			completed = true
			break
	_expect(phases_seen == [
			&"patrol", &"gather", &"door", &"rest", &"wait", &"patrol"],
			"The routine should cycle patrol->gather->door->rest->wait"
			+ "->patrol, saw %s." % str(phases_seen))
	_expect(completed,
			"The routine should complete a full cycle within the turns.")
	_expect(collected_apple,
			"The guard should gather the apple in its gather phase.")
	_expect(door_locked_inside,
			"The guard should lock the door from inside during rest.")
	_expect(not door.is_open(),
			"The door should end the cycle shut (locked), not open.")
	_teardown_world()


func _setup_world() -> void:
	_level = Level.new()
	_board = Board.new()
	_board.name = "Board"
	_level.add_child(_board)
	add_child(_level)
	_level.ensure_references()
	_actions = EntityActions.new()
	add_child(_actions)
	_actions.board = _board
	_perception = Perception.new(_board)
	_actions.perception = _perception


func _teardown_world() -> void:
	Journal.speaker = null
	Journal.clear()
	if is_instance_valid(_actions):
		_actions.free()
	_actions = null
	if is_instance_valid(_level):
		_level.free()
	_level = null
	_board = null
	_perception = null


func _place_guard(origin: Vector2i) -> Entity:
	var entity_data: EntityData = EntityData.new()
	entity_data.race = _human_race
	entity_data.base_abilities = _base_abilities
	var entity: Entity = Entity.new()
	entity.data = entity_data
	entity.display_name = "DayGuard"
	entity.walkable = false
	entity.fov = 10
	entity.auto_take = [_apple_data]
	var brain: BrainComponent = BrainComponent.new()
	brain.behavior_tree = _day_guard_tree
	brain.circuit_id = &"test"
	brain.routine_door_name = &"HouseDoor"
	entity.add_child(brain)
	_level.add_child(entity)
	_board.place(entity, origin)
	entity.max_hit_points = 50
	entity.hit_points = 50
	var key_data: ItemData = ItemData.new()
	key_data.id = &"test_key"
	key_data.name = "Test Key"
	key_data.equipped_on = [_main_hand]
	var key_item: Item = Item.new()
	key_item.data = key_data
	entity.inventory = [key_item]
	_expect(entity.equip(key_item) == Entity.EquipResult.EQUIPPED,
			"The guard fixture should equip its door key.")
	return entity


func _make_door(origin: Vector2i) -> Door:
	var door: Door = Door.new()
	door.name = "HouseDoor"
	var wall: Wall = Wall.new()
	wall.name = "Wall"
	door.add_child(wall)
	var lock: LockData = LockData.new()
	lock.key_id = &"test_key"
	door.lock_data = lock
	_level.add_child(door)
	door.wall.visible = false
	_board.place(door, origin)
	return door


func _place_patrol_point(circuit_id: StringName, order: int,
		origin: Vector2i) -> void:
	var point: PatrolPoint = PatrolPoint.new()
	point.circuit_id = circuit_id
	point.order = order
	_level.add_child(point)
	point.global_position = Board.tile_to_world(origin, 1)


func _place_item(scene_path: String, origin: Vector2i) -> Item:
	var item: Item = (load(scene_path) as PackedScene).instantiate() as Item
	_level.add_child(item)
	_board.place(item, origin)
	return item


func _settle_brain(actor: Entity) -> void:
	var brain: BrainComponent = actor.brain as BrainComponent
	brain.configure(_actions, _perception)
	for _frame: int in 3:
		await get_tree().process_frame


func _brain_turn(actor: Entity) -> void:
	(actor.brain as BrainComponent).take_turn()


func _begin_turn(actor: Entity) -> void:
	_actions.begin_turn(actor)
	_actions.board = _board


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
