extends Node

## Phase-3 brain pieces: bounded wandering around home, patrol-area
## movement to picked destinations, and gathering visible desired items
## (auto_take) through the destination step. Also verifies the inferred
## root-PNG authoring: apple/orange/peach foods, rock/stone throwables,
## and the rat (forager) / tortoise entity scenes.

var failures: PackedStringArray = []

var _human_race: RaceData = null
var _base_abilities: AbilityScores = null
var _guard_tree: BehaviorTree = null
var _forager_tree: BehaviorTree = null
var _apple_data: ItemData = null

var _level: Level = null
var _board: Board = null
var _actions: EntityActions = null
var _perception: Perception = null


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_human_race = load(
			"res://resources/races/human.tres") as RaceData
	_guard_tree = load(
			"res://ai/brains/guard.tres") as BehaviorTree
	_forager_tree = load(
			"res://ai/brains/forager.tres") as BehaviorTree
	_apple_data = load(
			"res://resources/items/foods/apple.tres") as ItemData
	_expect(_human_race != null and _guard_tree != null
			and _forager_tree != null and _apple_data != null,
			"Patrol/gather content should load.")
	if (_human_race and _guard_tree and _forager_tree and _apple_data):
		_base_abilities = AbilityScores.new()
		for code: StringName in AbilityScores.CODES:
			_base_abilities.set_score(code, 10)
		_test_inferred_assets()
		await _test_guard_wander_stays_bounded()
		await _test_patrol_area_stays_in_radius()
		await _test_gathers_visible_apple()
		await _test_ignores_undesired_carrot()
	_report_and_finish()


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _report_and_finish() -> void:
	if failures.is_empty():
		print("Patrol/gather brain tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


## The root-PNG inferences: foods and throwables load with the expected
## ids, and the rat/tortoise scenes root entities carrying their data
## (the rat also the forager brain and fruit in auto_take).
func _test_inferred_assets() -> void:
	for food_path: String in [
			"res://resources/items/foods/orange.tres",
			"res://resources/items/foods/peach.tres"]:
		var food: ItemData = load(food_path) as ItemData
		_expect(food != null and (food.id == &"orange"
				or food.id == &"peach"),
				"Food resource should load: %s" % food_path)
	for item_path: String in [
			"res://resources/items/tools/rock.tres",
			"res://resources/items/tools/stone.tres"]:
		var thrown: ItemData = load(item_path) as ItemData
		_expect(thrown != null and (thrown.id == &"rock"
				or thrown.id == &"stone"),
				"Throwable resource should load: %s" % item_path)
	var rat: Entity = (
			load("res://scenes/entities/animals/rat.tscn")
			as PackedScene).instantiate() as Entity
	_expect(rat != null and rat.data != null and rat.data.id == &"rat",
			"The rat scene should root a rat entity.")
	if rat:
		var brain: BrainComponent = (
				rat.get_node_or_null("BrainComponent") as BrainComponent)
		_expect(brain != null and brain.behavior_tree == _forager_tree,
				"The rat should forage.")
		_expect(rat.auto_take.has(_apple_data),
				"The rat should auto-take apples.")
		rat.free()
	var tortoise: Entity = (
			load("res://scenes/entities/animals/tortoise.tscn")
			as PackedScene).instantiate() as Entity
	_expect(tortoise != null and tortoise.data != null
			and tortoise.data.id == &"tortoise",
			"The tortoise scene should root a tortoise entity.")
	if tortoise:
		tortoise.free()


## The guard's idle wander is bounded to radius 3 of its home tile.
func _test_guard_wander_stays_bounded() -> void:
	_setup_world()
	var guard: Entity = _place_actor(
			"Guard", Vector2i(0, 0), _guard_tree)
	await _settle_brain(guard)
	for _turn: int in 10:
		_begin_turn(guard)
		_brain_turn(guard)
		_expect(_actions.has_acted(),
				"The bounded guard should act every turn.")
		_expect(_chebyshev(_board.get_origin(guard), Vector2i(0, 0)) <= 3,
				"The guard drifted out of bounds: %s"
				% str(_board.get_origin(guard)))
	_teardown_world()


## The forager with nothing to gather patrols within radius 4 of home
## and keeps moving between picked destinations.
func _test_patrol_area_stays_in_radius() -> void:
	_setup_world()
	var forager: Entity = _place_actor(
			"Forager", Vector2i(0, 0), _forager_tree)
	await _settle_brain(forager)
	var visited: Dictionary[Vector2i, bool] = {}
	for _turn: int in 12:
		_begin_turn(forager)
		_brain_turn(forager)
		_expect(_actions.has_acted(),
				"The patrolling forager should act every turn.")
		var origin: Vector2i = _board.get_origin(forager)
		visited[origin] = true
		_expect(_chebyshev(origin, Vector2i(0, 0)) <= 4,
				"The forager left its patrol radius: %s" % str(origin))
	_expect(visited.size() > 1,
			"The forager should actually patrol (move), visited=%d tiles."
			% visited.size())
	_teardown_world()


## A forager that desires apples walks to the visible apple and
## auto-takes it on arrival.
func _test_gathers_visible_apple() -> void:
	_setup_world()
	var forager: Entity = _place_actor(
			"Forager", Vector2i(0, 0), _forager_tree)
	forager.auto_take = [_apple_data]
	var apple: Item = _place_item(
			"res://scenes/items/foods/apple.tscn", Vector2i(3, 0))
	await _settle_brain(forager)
	var collected: bool = false
	for _turn: int in 8:
		_begin_turn(forager)
		_brain_turn(forager)
		if forager.inventory.has(apple):
			collected = true
			break
	_expect(collected,
			"The forager should gather the visible apple, origin=%s, "
			% str(_board.get_origin(forager))
			+ "inventory=%d." % forager.inventory.size())
	_teardown_world()


## Items outside auto_take are never gathered, even when walked over.
func _test_ignores_undesired_carrot() -> void:
	_setup_world()
	var forager: Entity = _place_actor(
			"Forager", Vector2i(0, 0), _forager_tree)
	forager.auto_take = [_apple_data]
	var carrot: Item = _place_item(
			"res://scenes/items/foods/carrot.tscn", Vector2i(2, 0))
	await _settle_brain(forager)
	for _turn: int in 4:
		_begin_turn(forager)
		_brain_turn(forager)
	_expect(not forager.inventory.has(carrot),
			"The forager should not take undesired items.")
	_expect(_board.get_elements_at(Vector2i(2, 0)).has(carrot),
			"The carrot should still lie on its tile.")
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


func _place_actor(entity_name: String, origin: Vector2i,
		tree: BehaviorTree) -> Entity:
	var entity_data: EntityData = EntityData.new()
	entity_data.race = _human_race
	entity_data.base_abilities = _base_abilities
	var entity: Entity = Entity.new()
	entity.data = entity_data
	entity.display_name = entity_name
	entity.walkable = false
	entity.fov = 10
	var brain: BrainComponent = BrainComponent.new()
	brain.behavior_tree = tree
	entity.add_child(brain)
	_level.add_child(entity)
	_board.place(entity, origin)
	entity.max_hit_points = 50
	entity.hit_points = 50
	return entity


func _place_item(scene_path: String, origin: Vector2i) -> Item:
	var item: Item = (load(scene_path) as PackedScene).instantiate() as Item
	_level.add_child(item)
	_board.place(item, origin)
	return item


func _chebyshev(a: Vector2i, b: Vector2i) -> int:
	var delta: Vector2i = a - b
	return maxi(absi(delta.x), absi(delta.y))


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
