extends Node

## Holes: ground-bound entities fall in and are trapped, lose their next
## action, then roll DEX to climb out and move. Larger entities reveal
## concealed holes without falling; flying and levitating entities cross
## freely, and gaining flight frees a trapped entity where it stands.

class HoleTestUniverse:
	extends Universe

	func set_active_player(_entity: Entity) -> void:
		pass


var failures: PackedStringArray = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_holes()
	if failures.is_empty():
		print("Holes tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _test_holes() -> void:
	var universe: HoleTestUniverse = HoleTestUniverse.new()
	var level: Level = Level.new()
	add_child(level)
	var board: Board = Board.new()
	level.add_child(board)
	level.board = board
	var ground: TileMapLayer = TileMapLayer.new()
	ground.name = "Ground"
	ground.tile_set = load("res://resources/tilesets/terrain.tres") as TileSet
	for x: int in range(-1, 8):
		for y: int in range(-1, 9):
			ground.set_cell(Vector2i(x, y), 0, Vector2i(1, 0))
	level.add_child(ground)

	var environment: EnvironmentSystem = EnvironmentSystem.new()
	environment.setup(universe)
	environment.connect_board(board)

	var actor: Entity = _make_entity(level, true)
	board.place(actor, Vector2i.ZERO)
	var hole: Hole = Hole.new()
	hole.concealed = true
	level.add_child(hole)
	board.place(hole, Vector2i.RIGHT)
	_expect(hole.escape_dc == 10, "The default escape DC should be 10.")
	_expect(not hole.visible, "A concealed hole should start hidden.")

	universe.party = [actor]
	universe.active_level = level
	universe.current_player_entity = actor
	Journal.clear()
	Journal.speaker = actor

	var actions: EntityActions = EntityActions.new()
	actions.perception = Perception.new(board)
	var turn_manager: TurnManager = TurnManager.new()
	turn_manager.setup(universe)
	turn_manager.actions = actions
	actions.universe = null

	actions.begin_turn(actor)
	_expect(
			actions.move(actor, Vector2i.RIGHT),
			"Stepping onto a hole should still make the move.")
	_expect(
			actor.trapped_in == hole and actor.trapped_skip_actions == 1,
			"The actor should fall in and owe one passed action.")
	_expect(
			not hole.concealed and hole.visible,
			"Falling should reveal the hole.")
	_expect(
			_journal_has("fell into a hole"),
			"Falling should journal the fall.")

	# The next party turn passes automatically and spends its energy.
	actor.energy = 5
	turn_manager._begin_party_member(actor)
	_expect(
			actor.trapped_skip_actions == 0 and actor.energy == 4,
			"The trapped party turn should auto-pass and spend energy.")
	_expect(
			_journal_has("loses the action"),
			"The auto-pass should journal the lost action.")
	_expect(
			actor.trapped_in == hole,
			"Auto-passing should not free the trapped actor.")

	# A blocked direction costs nothing while trapped.
	var wall: Wall = Wall.new()
	wall.walkable = false
	level.add_child(wall)
	board.place(wall, Vector2i.ZERO)
	actions.begin_turn(actor)
	_expect(
			not actions.move(actor, Vector2i.LEFT)
			and not actions.has_acted(),
			"A blocked direction while trapped should refuse for free.")
	board.unregister(wall)
	wall.free()

	# A failed escape roll spends the action and stays trapped.
	hole.escape_dc = 99
	var labels_before_stuck: int = _label_count(level)
	actions.begin_turn(actor)
	_expect(
			actions.move(actor, Vector2i.LEFT),
			"A failed escape should still spend the action.")
	_expect(
			actions.has_acted()
			and board.get_origin(actor) == Vector2i.RIGHT
			and actor.trapped_in == hole,
			"A failed escape should leave the actor trapped in place.")
	_expect(
			_label_count(level) == labels_before_stuck + 1
			and _journal_has("cannot climb out"),
			"A failed escape should label STUCK and journal it.")

	# A successful roll climbs out and moves in the same action.
	hole.escape_dc = -10
	actions.begin_turn(actor)
	_expect(
			actions.move(actor, Vector2i.LEFT),
			"A successful escape should move in the same action.")
	_expect(
			actor.trapped_in == null
			and board.get_origin(actor) == Vector2i.ZERO,
			"The actor should climb out and land on the destination.")

	# Falling again, then gaining flight frees the actor where it stands.
	actions.begin_turn(actor)
	actions.move(actor, Vector2i.RIGHT)
	_expect(
			actor.trapped_in == hole,
			"The actor should fall in again on the second visit.")
	var flight: PropertyData = _grant_property(actor, &"flight")
	_expect(
			actor.trapped_in == null
			and board.get_origin(actor) == Vector2i.RIGHT,
			"Gaining flight should free the actor on the spot.")
	actor.remove_property(flight)
	_expect(
			actor.trapped_in == hole,
			"Losing flight over the hole should drop the actor back in.")

	# CPU actors auto-pass the same way.
	var monster: Entity = _make_entity(level, false)
	var monster_hole: Hole = Hole.new()
	level.add_child(monster_hole)
	board.place(monster_hole, Vector2i(1, 5))
	board.place(monster, Vector2i(0, 5))
	monster.energy = 5
	monster_hole.trap(monster)
	turn_manager._begin_actor(monster)
	_expect(
			monster.trapped_skip_actions == 0 and monster.energy == 4,
			"A trapped CPU actor should auto-pass and spend energy.")

	# A larger entity reveals a concealed hole without falling.
	var big_hole: Hole = Hole.new()
	big_hole.concealed = true
	level.add_child(big_hole)
	board.place(big_hole, Vector2i(2, 3))
	var big: Entity = _make_entity(level, false)
	big.tile_size = 2
	board.place(big, Vector2i(0, 3))
	actions.begin_turn(big)
	actions.move(big, Vector2i.RIGHT)
	_expect(
			big.trapped_in == null and not big_hole.concealed,
			"A bigger entity should reveal the hole without falling.")

	# Flying and levitating entities cross untouched and reveal nothing.
	var flyer: Entity = _make_entity(level, false)
	_grant_property(flyer, &"flight")
	board.place(flyer, Vector2i(0, 6))
	var fly_hole: Hole = Hole.new()
	fly_hole.concealed = true
	level.add_child(fly_hole)
	board.place(fly_hole, Vector2i(1, 6))
	actions.begin_turn(flyer)
	actions.move(flyer, Vector2i.RIGHT)
	_expect(
			flyer.trapped_in == null and fly_hole.concealed,
			"A flyer should cross a concealed hole without effect.")

	var levitator: Entity = _make_entity(level, false)
	_grant_property(levitator, &"levitation")
	board.place(levitator, Vector2i(0, 7))
	var levitate_hole: Hole = Hole.new()
	levitate_hole.concealed = true
	level.add_child(levitate_hole)
	board.place(levitate_hole, Vector2i(1, 7))
	actions.begin_turn(levitator)
	actions.move(levitator, Vector2i.RIGHT)
	_expect(
			levitator.trapped_in == null and levitate_hole.concealed,
			"A levitator should cross a concealed hole without effect.")

	# Phasing alone does not save an entity.
	var phasing: Entity = _make_entity(level, false)
	phasing.is_phasing = true
	board.place(phasing, Vector2i(0, 8))
	var phase_hole: Hole = Hole.new()
	level.add_child(phase_hole)
	board.place(phase_hole, Vector2i(1, 8))
	actions.begin_turn(phasing)
	actions.move(phasing, Vector2i.RIGHT)
	_expect(
			phasing.trapped_in == phase_hole,
			"A phasing entity should still fall into the hole.")

	# Magic teleport destinations exclude trap holes for ground-bound
	# movers, include them for flyers and once filled. First free the actor
	# by flight so the hole tile itself is unoccupied.
	_grant_property(actor, &"flight")
	actions.begin_turn(actor)
	actions.move(actor, Vector2i.LEFT)
	var walker: Entity = _make_entity(level, false)
	board.place(walker, Vector2i(6, 6))
	var walker_origins: Array[Vector2i] = board.collect_teleport_origins(
			walker, level)
	_expect(
			not walker_origins.has(Vector2i.RIGHT)
			and walker_origins.has(Vector2i(2, 0)),
			"Teleport origins should exclude the trap hole for a walker.")
	var flyer_origins: Array[Vector2i] = board.collect_teleport_origins(
			flyer, level)
	_expect(
			flyer_origins.has(Vector2i.RIGHT),
			"Teleport origins should include the hole for a flyer.")
	hole.filled = true
	_expect(
			board.collect_teleport_origins(walker, level).has(Vector2i.RIGHT),
			"A filled hole should qualify as a teleport destination again.")

	Journal.speaker = null
	actions.free()
	turn_manager.free()
	environment.free()
	universe.free()
	level.free()


func _journal_has(text: String) -> bool:
	for entry: String in Journal.entries:
		if entry.to_lower().contains(text):
			return true
	return false


func _label_count(the_level: Level) -> int:
	var result: int = 0
	for child: Node in the_level.get_children():
		if child is FloatingLabel:
			result += 1
	return result


func _make_entity(the_level: Level, playable: bool) -> Entity:
	var entity: Entity = Entity.new()
	entity.walkable = false
	entity.is_playable = playable
	the_level.add_child(entity)
	return entity


func _grant_property(entity: Entity, property_id: StringName) -> PropertyData:
	var property: PropertyData = PropertyData.new()
	property.id = property_id
	property.name = String(property_id).capitalize()
	entity.add_property(property)
	return property


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
