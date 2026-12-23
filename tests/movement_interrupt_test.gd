extends Node

## Movement interruption toggle (new-features-06 phase 1): with
## [member Universe.interrupt_movement_on_new_foe] on, a hostile that was
## not visible when a held direction press or a click-to-move began —
## even one revealed by the first step of a press — cancels the movement
## before the next step, while a foe already visible at the start never
## blocks it. With the toggle off, newly seen foes stop neither movement
## kind. The toggle is read at check time, so flipping it mid-movement
## takes effect on the next step.

class InterruptTestUniverse:
	extends Universe

	func _ready() -> void:
		# The test wires every member by hand (see mouse_stairs test).
		pass

	func _world_tile_at_cursor() -> Vector2i:
		return Vector2i.ZERO

	func _known_tiles_for(_actor: Entity) -> Dictionary[Vector2i, bool]:
		var known: Dictionary[Vector2i, bool] = {}
		for x: int in range(-2, 12):
			for y: int in range(-2, 5):
				known[Vector2i(x, y)] = true
		return known


class InterruptTestTurnManager:
	extends TurnManager

	var test_board: Board = null

	func on_player_action() -> void:
		# Keep the same player turn open so held repeats and multi-step
		# click paths can move one tile per process call.
		actions.begin_turn(current_actor)
		actions.board = test_board


var failures: PackedStringArray = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	await _test_movement_interrupt()
	if failures.is_empty():
		print("Movement interrupt tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _test_movement_interrupt() -> void:
	var main_hand: AnatomyData = load(
			"res://resources/bodyparts/shared/main_hand.tres") as AnatomyData
	var hud_scene: PackedScene = load("res://scenes/hud/hud.tscn") as PackedScene
	_expect(main_hand != null and hud_scene != null,
			"Movement interrupt test content should load.")
	_expect(InputMap.has_action(&"right"),
			"The right input action should be bound.")
	if not main_hand or not hud_scene:
		return

	var race: RaceData = RaceData.new()
	var body: BodyData = BodyData.new()
	body.anatomy = [main_hand]
	race.body = body
	var abilities: AbilityScores = AbilityScores.new()
	for code: StringName in AbilityScores.CODES:
		abilities.set_score(code, 10)
	var entity_data: EntityData = EntityData.new()
	entity_data.race = race
	entity_data.base_abilities = abilities
	var actor: Entity = _make_entity(entity_data, "Aria", true)
	var hostile: Entity = _make_entity(entity_data, "Goblin", false)
	hostile.team = Helper.EntityTeam.FOE

	var universe: InterruptTestUniverse = InterruptTestUniverse.new()
	var hud: Hud = hud_scene.instantiate() as Hud
	hud.name = "Hud"
	universe.add_child(hud)
	var canvas_modulate: CanvasModulate = CanvasModulate.new()
	canvas_modulate.name = "CanvasModulate"
	universe.add_child(canvas_modulate)
	var filters: CanvasLayer = CanvasLayer.new()
	filters.name = "Filters"
	universe.add_child(filters)
	var turn_manager: InterruptTestTurnManager = InterruptTestTurnManager.new()
	turn_manager.name = "TurnManager"
	universe.add_child(turn_manager)

	var level: Level = Level.new()
	universe.add_child(level)
	var board: Board = Board.new()
	board.name = "Board"
	level.add_child(board)
	level.board = board
	var items_node: Node2D = Node2D.new()
	items_node.name = "Items"
	level.add_child(items_node)
	var entities_node: Node2D = Node2D.new()
	entities_node.name = "Entities"
	level.add_child(entities_node)
	var decals_node: Node2D = Node2D.new()
	decals_node.name = "Decals"
	level.add_child(decals_node)

	entities_node.add_child(actor)
	board.place(actor, Vector2i.ZERO)
	entities_node.add_child(hostile)
	board.place(hostile, Vector2i(5, 0))

	var actions: EntityActions = EntityActions.new()
	turn_manager.add_child(actions)
	actions.board = board
	actions.perception = Perception.new(board)
	turn_manager.actions = actions
	turn_manager.perception = actions.perception
	turn_manager.test_board = board

	add_child(universe)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame

	level.board = board
	universe.hud = hud
	universe.turn_manager = turn_manager
	universe.active_level = level
	universe.party = [actor]
	universe.current_player_entity = actor
	universe.held_move = HeldMove.new()
	Journal.speaker = actor
	actions.begin_turn(actor)
	actions.board = board

	var fixture: Dictionary = {
		"universe": universe,
		"board": board,
		"actor": actor,
		"hostile": hostile,
		"turn_manager": turn_manager,
		"actions": actions,
		"perception": turn_manager.perception,
	}
	_expect(universe.interrupt_movement_on_new_foe,
			"Movement interruption should default to on.")
	var sight_range: int = turn_manager.perception.effective_fov_radius(actor)
	_expect(sight_range >= 3,
			"Precondition: the actor sight range should allow a foe to be "
			+ "revealed by one step and still leave room beyond it.")
	var reveal_tile: Vector2i = Vector2i(sight_range + 1, 0)
	var path_destination: Vector2i = Vector2i(sight_range - 1, 0)

	# Held key, toggle on: a foe revealed by the first step of the press
	# cancels the hold before the next repeat.
	_reset_scenario(fixture, Vector2i.ZERO, reveal_tile, true)
	_expect(not _hostile_visible(fixture),
			"Precondition: the foe should start just out of sight.")
	_press_right(fixture)
	_expect(board.get_origin(actor) == Vector2i(1, 0)
			and universe.held_move.active and _hostile_visible(fixture),
			"A held press should take its first step, reveal the foe and "
			+ "start the hold.")
	_drive_held(fixture, 1)
	_expect(not universe.held_move.active
			and board.get_origin(actor) == Vector2i(1, 0),
			"Toggle on: a foe revealed by the first held step should cancel "
			+ "the hold before the next repeat.")
	# Re-pressing takes a fresh baseline, so the now-visible foe does not
	# block walking any more.
	_press_right(fixture)
	_expect(board.get_origin(actor) == Vector2i(2, 0)
			and universe.held_move.active,
			"Re-pressing the direction after an interrupt should step and "
			+ "start a new hold.")
	_drive_held(fixture, 1)
	_expect(universe.held_move.active
			and board.get_origin(actor) == Vector2i(3, 0),
			"A foe already visible at a fresh press should not block held "
			+ "walking.")

	# Held key, toggle on: a foe visible before the press never blocks.
	_reset_scenario(fixture, Vector2i.ZERO, Vector2i(1, 1), true)
	_expect(_hostile_visible(fixture),
			"Precondition: the foe should be visible before the press.")
	_press_right(fixture)
	_drive_held(fixture, 1)
	_expect(universe.held_move.active
			and board.get_origin(actor) == Vector2i(2, 0),
			"Toggle on: an already-visible foe should not cancel a held "
			+ "move.")

	# Held key, toggle off: a newly revealed foe stops nothing.
	_reset_scenario(fixture, Vector2i.ZERO, reveal_tile, false)
	_press_right(fixture)
	_drive_held(fixture, 2)
	_expect(universe.held_move.active
			and board.get_origin(actor) == Vector2i(3, 0),
			"Toggle off: a newly revealed foe should not stop held walking.")

	# Held key: flipping the toggle on mid-hold takes effect on the next
	# repeat (the baseline was still taken at the press).
	_reset_scenario(fixture, Vector2i.ZERO, reveal_tile, false)
	_press_right(fixture)
	universe.interrupt_movement_on_new_foe = true
	_drive_held(fixture, 1)
	_expect(not universe.held_move.active
			and board.get_origin(actor) == Vector2i(1, 0),
			"Turning the toggle on mid-hold should cancel the hold at the "
			+ "next repeat when a new foe is visible.")

	# Click-to-move, toggle on: a foe revealed after the first path step
	# cancels the path before the following step.
	_reset_scenario(fixture, Vector2i.ZERO, reveal_tile, true)
	_expect(not _hostile_visible(fixture),
			"Precondition: the foe should start just out of sight.")
	universe._start_path_move(path_destination)
	_expect(universe._path_move_active,
			"A click should start a path move.")
	universe._process_path_move(1.0)
	_expect(board.get_origin(actor) == Vector2i(1, 0)
			and universe._path_move_active and _hostile_visible(fixture),
			"The first path step should reveal the foe and keep moving.")
	universe._process_path_move(1.0)
	_expect(not universe._path_move_active
			and board.get_origin(actor) == Vector2i(1, 0),
			"Toggle on: a newly revealed foe should cancel a click path "
			+ "before the next step.")

	# Click-to-move, toggle off: the path walks past the newly seen foe.
	_reset_scenario(fixture, Vector2i.ZERO, reveal_tile, false)
	universe._start_path_move(path_destination)
	_drive_path(fixture)
	_expect(board.get_origin(actor) == path_destination
			and not universe._path_move_active,
			"Toggle off: a newly revealed foe should not stop a click path.")

	# Click-to-move, toggle on: a foe visible at the click never blocks.
	_reset_scenario(fixture, Vector2i.ZERO, Vector2i(1, 1), true)
	universe._start_path_move(path_destination)
	_drive_path(fixture)
	_expect(board.get_origin(actor) == path_destination
			and not universe._path_move_active,
			"Toggle on: an already-visible foe should not cancel a click "
			+ "path.")

	# Click-to-move: flipping the toggle off mid-path lets it continue.
	_reset_scenario(fixture, Vector2i.ZERO, reveal_tile, true)
	universe._start_path_move(path_destination)
	universe._process_path_move(1.0)
	universe.interrupt_movement_on_new_foe = false
	_drive_path(fixture)
	_expect(board.get_origin(actor) == path_destination
			and not universe._path_move_active,
			"Turning the toggle off mid-path should let the path finish on "
			+ "the next step.")

	Input.action_release(&"right")
	Journal.speaker = null
	universe.free()


func _reset_scenario(fixture: Dictionary, actor_tile: Vector2i,
		hostile_tile: Vector2i, toggle_on: bool) -> void:
	var universe: Universe = fixture["universe"] as Universe
	var board: Board = fixture["board"] as Board
	var actor: Entity = fixture["actor"] as Entity
	var hostile: Entity = fixture["hostile"] as Entity
	var turn_manager: TurnManager = fixture["turn_manager"] as TurnManager
	var actions: EntityActions = fixture["actions"] as EntityActions
	Input.action_release(&"right")
	universe._cancel_held_move()
	universe.interrupt_movement_on_new_foe = toggle_on
	board.place(actor, actor_tile)
	board.place(hostile, hostile_tile)
	turn_manager.state = TurnManager.State.PLAYER
	turn_manager.current_actor = actor
	actions.begin_turn(actor)
	actions.board = board
	Journal.clear()


## One fresh direction press: the input event drives the first step (and
## takes the held baseline) in [method Universe._unhandled_input]; the
## pressed state then lets [method Universe._process_held_move] repeat it.
func _press_right(fixture: Dictionary) -> void:
	var universe: Universe = fixture["universe"] as Universe
	Input.action_release(&"right")
	universe._unhandled_input(_action_event(&"right"))
	Input.action_press(&"right")


func _drive_held(fixture: Dictionary, repeats: int) -> void:
	var universe: Universe = fixture["universe"] as Universe
	for _repeat: int in range(repeats):
		if not universe.held_move.active:
			return
		universe._process_held_move(1.0)


func _drive_path(fixture: Dictionary) -> void:
	var universe: Universe = fixture["universe"] as Universe
	var steps: int = 0
	while universe._path_move_active and steps < 40:
		universe._process_path_move(1.0)
		steps += 1


func _hostile_visible(fixture: Dictionary) -> bool:
	var actor: Entity = fixture["actor"] as Entity
	var hostile: Entity = fixture["hostile"] as Entity
	var perception: Perception = fixture["perception"] as Perception
	return perception.visible_hostiles(actor).has(hostile)


func _action_event(action: StringName) -> InputEventAction:
	var event: InputEventAction = InputEventAction.new()
	event.action = action
	event.pressed = true
	return event


func _make_entity(entity_data: EntityData, entity_name: String,
		playable: bool) -> Entity:
	var entity: Entity = Entity.new()
	entity.data = entity_data
	entity.display_name = entity_name
	entity.is_playable = playable
	entity.walkable = false
	entity.team = Helper.EntityTeam.FRIEND
	var polygon: Polygon2D = Polygon2D.new()
	polygon.polygon = PackedVector2Array([
		Vector2(-8, -8), Vector2(8, -8), Vector2(8, 8), Vector2(-8, 8),
	])
	entity.add_child(polygon)
	return entity


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
