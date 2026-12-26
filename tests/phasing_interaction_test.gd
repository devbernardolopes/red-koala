extends Node

## Phasing interaction prompts: a phasing player bumping into (or
## click-walking onto) a phasable door or breakable wall passes through
## with no Action panel, since it can occupy the tile — while marked
## (unphasable) cells and walking movers still prompt for door choices
## as before. Breakable terrain never prompts on bump: breaking is a
## deliberate choice. The interact_target action (keyboard/controller)
## opens the same panel for the faced or stood-on tile on demand, and
## the deliberate right-click approach forces its prompt. Expectations
## derive from the authored resources.

class PhasingInteractionUniverse:
	extends Universe

	var cursor_tile: Vector2i = Vector2i.ZERO

	func _ready() -> void:
		# The test wires every member by hand (see mouse_stairs test).
		pass

	func _world_tile_at_cursor() -> Vector2i:
		return cursor_tile

	func _known_tiles_for(_actor: Entity) -> Dictionary[Vector2i, bool]:
		var known: Dictionary[Vector2i, bool] = {}
		for x: int in range(-2, 9):
			for y: int in range(-2, 19):
				known[Vector2i(x, y)] = true
		return known


class PhasingInteractionTurnManager:
	extends TurnManager

	var test_board: Board = null
	var spent_actions: int = 0

	func on_player_action() -> void:
		if state == State.PLAYER and actions and actions.has_acted():
			spent_actions += 1
		actions.begin_turn(current_actor)
		actions.board = test_board


const WALL_CELL: Vector2i = Vector2i(2, 0)
const SYNTH_CELL: Vector2i = Vector2i(2, 2)
const SYNTH_MARKED_CELL: Vector2i = Vector2i(2, 4)
const DOOR_CELL: Vector2i = Vector2i(2, 6)
const DOOR_MARKED_CELL: Vector2i = Vector2i(2, 8)
const CLICK_WALL_CELL: Vector2i = Vector2i(2, 10)
const CLICK_DOOR_CELL: Vector2i = Vector2i(2, 12)
const RIGHT_DOOR_CELL: Vector2i = Vector2i(2, 14)

var failures: PackedStringArray = []
var _universe: PhasingInteractionUniverse = null
var _board: Board = null
var _actor: Entity = null
var _turn_manager: PhasingInteractionTurnManager = null
var _actions: EntityActions = null
var _hud: Hud = null
var _door_right: Door = null
var _floor_data: TerrainData = null
var _synth_wall: TerrainData = null
var _interaction_count: int = 0
var _break_count: int = 0
var _terrain_break_count: int = 0


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	await _test_phasing_interaction()
	if failures.is_empty():
		print("Phasing interaction tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _load_terrain(filename: String) -> TerrainData:
	return load("res://resources/terrain/" + filename) as TerrainData


func _test_phasing_interaction() -> void:
	var main_hand: AnatomyData = load(
			"res://resources/bodyparts/shared/main_hand.tres") as AnatomyData
	var hud_scene: PackedScene = load("res://scenes/hud/hud.tscn") as PackedScene
	var unphasable_tiles: TileSet = load(
			"res://resources/tilesets/unphasable.tres") as TileSet
	_floor_data = _load_terrain("dungeon_floor.tres")
	var wall_data: TerrainData = _load_terrain("wall.tres")
	_expect(main_hand != null and hud_scene != null and unphasable_tiles != null
			and _floor_data != null and wall_data != null,
			"Phasing interaction test content should load.")
	if not (main_hand and hud_scene and unphasable_tiles and _floor_data
			and wall_data):
		return

	_synth_wall = TerrainData.new()
	_synth_wall.is_structure = true
	_synth_wall.walkable = false
	_synth_wall.blocks_sight = true
	_synth_wall.breakable = true
	_synth_wall.max_hp = 1
	_synth_wall.tile_source_id = wall_data.tile_source_id
	_synth_wall.tile_atlas_coords = wall_data.tile_atlas_coords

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
	_actor = _make_entity(entity_data, "Aria")

	_universe = PhasingInteractionUniverse.new()
	_hud = hud_scene.instantiate() as Hud
	_hud.name = "Hud"
	_universe.add_child(_hud)
	var canvas_modulate: CanvasModulate = CanvasModulate.new()
	canvas_modulate.name = "CanvasModulate"
	_universe.add_child(canvas_modulate)
	var filters: CanvasLayer = CanvasLayer.new()
	filters.name = "Filters"
	_universe.add_child(filters)
	_turn_manager = PhasingInteractionTurnManager.new()
	_turn_manager.name = "TurnManager"
	_universe.add_child(_turn_manager)

	var level: Level = Level.new()
	_universe.add_child(level)
	_board = Board.new()
	_board.name = "Board"
	level.add_child(_board)
	level.board = _board
	var tile_set: TileSet = load(
			"res://resources/tilesets/terrain.tres") as TileSet
	var ground_layer: TileMapLayer = TileMapLayer.new()
	ground_layer.name = "Ground"
	ground_layer.tile_set = tile_set
	level.add_child(ground_layer)
	for x: int in range(-2, 9):
		for y: int in range(-2, 19):
			ground_layer.set_cell(Vector2i(x, y), _floor_data.tile_source_id,
					_floor_data.tile_atlas_coords)
	var walls_layer: TileMapLayer = TileMapLayer.new()
	walls_layer.name = "Walls"
	walls_layer.tile_set = tile_set
	level.add_child(walls_layer)
	for wall_cell: Vector2i in [WALL_CELL, CLICK_WALL_CELL]:
		walls_layer.set_cell(wall_cell, wall_data.tile_source_id,
				wall_data.tile_atlas_coords)
	var unphasable_layer: TileMapLayer = TileMapLayer.new()
	unphasable_layer.name = "Unphasable"
	unphasable_layer.tile_set = unphasable_tiles
	level.add_child(unphasable_layer)
	for mark_cell: Vector2i in [SYNTH_MARKED_CELL, DOOR_MARKED_CELL]:
		unphasable_layer.set_cell(mark_cell, 0, Vector2i.ZERO)
	var entities_node: Node2D = Node2D.new()
	entities_node.name = "Entities"
	level.add_child(entities_node)
	entities_node.add_child(_actor)
	_board.place(_actor, Vector2i.ZERO)

	_actions = EntityActions.new()
	_turn_manager.add_child(_actions)
	_actions.board = _board
	_actions.perception = Perception.new(_board)
	_actions.stun_chance = 0.0
	_actions.confusion_chance = 0.0
	_turn_manager.actions = _actions
	_turn_manager.perception = _actions.perception
	_turn_manager.test_board = _board

	add_child(_universe)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame

	level.board = _board
	level.ensure_references()
	_universe.hud = _hud
	_universe.turn_manager = _turn_manager
	_universe.active_level = level
	_universe.party = [_actor]
	_universe.current_player_entity = _actor
	_universe.held_move = HeldMove.new()
	_hud.choice_activated.connect(_universe._on_choice_activated)
	_actions.interaction_choices_requested.connect(
			_universe._on_interaction_choices_requested)
	_actions.break_confirmation_requested.connect(
			_universe._on_break_confirmation_requested)
	_actions.terrain_break_confirmation_requested.connect(
			_universe._on_terrain_break_confirmation_requested)
	_actions.interaction_choices_requested.connect(
			func(_entity: Entity, _target: Base, _choices: Array) -> void:
				_interaction_count += 1)
	_actions.break_confirmation_requested.connect(
			func(_entity: Entity, _target: Base) -> void:
				_break_count += 1)
	_actions.terrain_break_confirmation_requested.connect(
			func(_entity: Entity, _cell: Vector2i) -> void:
				_terrain_break_count += 1)
	Journal.speaker = _actor

	level.load_terrain()
	if not _board.terrain_changed.is_connected(level._on_board_terrain_changed):
		_board.terrain_changed.connect(level._on_board_terrain_changed)
	_board.set_terrain(SYNTH_CELL, _synth_wall)
	_board.set_terrain(SYNTH_MARKED_CELL, _synth_wall)
	_make_door(level, DOOR_CELL)
	_make_door(level, DOOR_MARKED_CELL)
	_make_door(level, CLICK_DOOR_CELL)
	_door_right = _make_door(level, RIGHT_DOOR_CELL)

	_test_phasing_bumps()
	_test_marked_prompts()
	_test_walking_regression()
	_test_held_key()
	_test_left_click()
	_test_right_click()
	_test_keyboard_interact()

	Input.action_release(&"right")
	Journal.speaker = null
	_universe.free()


func _make_door(level: Level, cell: Vector2i) -> Door:
	var door: Door = Door.new()
	var wall: Wall = Wall.new()
	wall.name = "Wall"
	door.add_child(wall)
	level.add_child(door)
	door.wall.visible = false
	_board.place(door, cell)
	return door


func _reset(tile: Vector2i, phasing: bool = true) -> void:
	_actor.is_phasing = phasing
	_board.place(_actor, tile)
	_turn_manager.state = TurnManager.State.PLAYER
	_turn_manager.current_actor = _actor
	_turn_manager.spent_actions = 0
	_actions.begin_turn(_actor)
	_actions.board = _board
	_interaction_count = 0
	_break_count = 0
	_terrain_break_count = 0
	if _hud.has_confirmation():
		_universe._dismiss_confirmation()
	Journal.clear()


func _prompt_total() -> int:
	return _interaction_count + _break_count + _terrain_break_count


func _test_phasing_bumps() -> void:
	_reset(Vector2i(1, 6))
	_expect(_actions.bump(_actor, Vector2i.RIGHT)
			and _actions.has_acted()
			and _board.get_origin(_actor) == DOOR_CELL
			and _prompt_total() == 0 and not _hud.has_confirmation(),
			"A phasing bump into a closed door should pass through with "
			+ "no panel.")

	_reset(Vector2i(1, 0))
	_expect(_actions.bump(_actor, Vector2i.RIGHT)
			and _board.get_origin(_actor) == WALL_CELL
			and _prompt_total() == 0 and not _hud.has_confirmation(),
			"A phasing bump into a breakable wall should pass through "
			+ "with no break prompt.")

	_reset(Vector2i(1, 2))
	_expect(_actions.bump(_actor, Vector2i.RIGHT)
			and _board.get_origin(_actor) == SYNTH_CELL
			and _prompt_total() == 0 and not _hud.has_confirmation(),
			"A phasing bump into a synthetic breakable wall should pass "
			+ "through with no prompt.")


func _test_marked_prompts() -> void:
	_reset(Vector2i(1, 8))
	_expect(not _actions.bump(_actor, Vector2i.RIGHT)
			and not _actions.has_acted()
			and _board.get_origin(_actor) == Vector2i(1, 8)
			and _interaction_count == 1 and _hud.has_confirmation()
			and _universe._confirmation_kind
					== Universe.ConfirmationKind.INTERACTION,
			"A marked door should still prompt a phasing bump and not move.")

	_reset(Vector2i(1, 4))
	_expect(not _actions.bump(_actor, Vector2i.RIGHT)
			and not _actions.has_acted()
			and _board.get_origin(_actor) == Vector2i(1, 4)
			and _terrain_break_count == 0 and not _hud.has_confirmation(),
			"A marked breakable wall should refuse a phasing bump "
			+ "silently: terrain breaks never prompt on bump.")


func _test_walking_regression() -> void:
	_reset(Vector2i(1, 6), false)
	_expect(not _actions.bump(_actor, Vector2i.RIGHT)
			and _board.get_origin(_actor) == Vector2i(1, 6)
			and _interaction_count == 1 and _hud.has_confirmation(),
			"A walking bump into a door should still prompt without moving.")

	_reset(Vector2i(1, 0), false)
	_expect(not _actions.bump(_actor, Vector2i.RIGHT)
			and not _actions.has_acted()
			and _board.get_origin(_actor) == Vector2i(1, 0)
			and _terrain_break_count == 0 and not _hud.has_confirmation(),
			"A walking bump into a breakable wall should be refused "
			+ "without moving or prompting.")


func _test_held_key() -> void:
	_reset(Vector2i(0, 6))
	Input.action_release(&"right")
	_universe._unhandled_input(_action_event(&"right"))
	Input.action_press(&"right")
	_expect(_board.get_origin(_actor) == Vector2i(1, 6)
			and _universe.held_move.active,
			"A held press should step and start the hold.")
	for _repeat: int in range(2):
		if not _universe.held_move.active:
			break
		_universe._process_held_move(1.0)
	_expect(_board.get_origin(_actor) == Vector2i(3, 6)
			and _universe.held_move.active
			and _prompt_total() == 0 and not _hud.has_confirmation(),
			"Held repeats should phase through the door with no panel "
			+ "and keep holding.")
	Input.action_release(&"right")


func _test_left_click() -> void:
	_reset(Vector2i(0, 12))
	_universe._start_path_move(CLICK_DOOR_CELL)
	var visited_door: Array[Vector2i] = _drive_path()
	_expect(visited_door.has(CLICK_DOOR_CELL)
			and _board.get_origin(_actor) == CLICK_DOOR_CELL
			and not _universe._path_move_active
			and _prompt_total() == 0 and not _hud.has_confirmation(),
			"Left-clicking a door while phasing should walk onto it "
			+ "with no panel.")

	_reset(Vector2i(0, 10))
	_universe._start_path_move(CLICK_WALL_CELL)
	var visited_wall: Array[Vector2i] = _drive_path()
	_expect(visited_wall.has(CLICK_WALL_CELL)
			and _board.get_origin(_actor) == CLICK_WALL_CELL
			and not _universe._path_move_active
			and _prompt_total() == 0 and not _hud.has_confirmation(),
			"Left-clicking a wall while phasing should walk onto it "
			+ "with no break prompt.")


func _test_right_click() -> void:
	_reset(Vector2i(0, 14))
	_universe._on_world_secondary_clicked(RIGHT_DOOR_CELL, _door_right)
	_drive_path()
	_expect(_hud.has_confirmation()
			and _universe._confirmation_kind
					== Universe.ConfirmationKind.INTERACTION
			and _row_metas().has(&"open")
			and _board.get_origin(_actor) == Vector2i(1, 14),
			"Right-clicking a door while phasing should still walk up "
			+ "and open its panel.")
	var spent_before_open: int = _turn_manager.spent_actions
	_universe._on_choice_activated(&"open")
	_expect(_door_right.walkable
			and _turn_manager.spent_actions == spent_before_open + 1
			and not _hud.has_confirmation(),
			"Opening the right-clicked door should spend one turn.")


func _test_keyboard_interact() -> void:
	_expect(InputMap.has_action(&"interact_target"),
			"The interact_target action should exist.")
	var has_key_event: bool = false
	var has_joy_event: bool = false
	for event: InputEvent in InputMap.action_get_events(&"interact_target"):
		if event is InputEventKey:
			has_key_event = true
		elif event is InputEventJoypadButton:
			has_joy_event = true
	_expect(has_key_event and has_joy_event,
			"interact_target should bind both a keyboard key and a "
			+ "joypad button.")

	_reset(Vector2i(1, 6))
	_actor.facing = Helper.Facing.EAST
	_press_action(&"interact_target")
	_expect(_hud.has_confirmation()
			and _universe._confirmation_kind
					== Universe.ConfirmationKind.INTERACTION
			and _row_metas().has(&"open")
			and _turn_manager.spent_actions == 0
			and _board.get_origin(_actor) == Vector2i(1, 6),
			"interact_target facing a door should open its panel "
			+ "without moving or spending.")
	_press_action(&"interact_target")
	_expect(not _hud.has_confirmation() and _turn_manager.spent_actions == 0,
			"Pressing interact_target again should toggle the panel closed.")

	_reset(DOOR_CELL)
	_actor.facing = Helper.Facing.EAST
	_press_action(&"interact_target")
	_expect(_hud.has_confirmation()
			and _universe._confirmation_kind
					== Universe.ConfirmationKind.INTERACTION
			and _row_metas().has(&"open"),
			"interact_target while standing on a door should open its "
			+ "panel.")

	_reset(Vector2i(1, 2))
	_actor.facing = Helper.Facing.EAST
	_press_action(&"interact_target")
	_expect(_hud.has_confirmation()
			and _universe._confirmation_kind
					== Universe.ConfirmationKind.TERRAIN_BREAK,
			"interact_target facing a breakable wall should open its "
			+ "break prompt.")
	_universe._on_choice_activated(true)
	_expect(_turn_manager.spent_actions == 1
			and _board.get_structure(SYNTH_CELL) == null
			and _board.get_ground(SYNTH_CELL) == _floor_data
			and not _hud.has_confirmation(),
			"Breaking via interact_target should spend one turn and "
			+ "destroy the wall.")

	_reset(Vector2i(0, 10))
	_actor.facing = Helper.Facing.NORTH
	_press_action(&"interact_target")
	_expect(not _hud.has_confirmation() and _turn_manager.spent_actions == 0,
			"interact_target with no faced or stood-on target should "
			+ "do nothing.")


func _drive_path() -> Array[Vector2i]:
	var visited: Array[Vector2i] = []
	var steps: int = 0
	while _universe._path_move_active and steps < 40:
		_universe._process_path_move(1.0)
		visited.append(_board.get_origin(_actor))
		steps += 1
	return visited


func _press_action(action: StringName) -> void:
	_universe._unhandled_input(_action_event(action))


func _action_event(action: StringName) -> InputEventAction:
	var event: InputEventAction = InputEventAction.new()
	event.action = action
	event.pressed = true
	return event


func _row_metas() -> Array[StringName]:
	var result: Array[StringName] = []
	for row: Dictionary in _hud.action_panel.get_rows():
		result.append(row.get("meta") as StringName)
	return result


func _make_entity(entity_data: EntityData, entity_name: String) -> Entity:
	var entity: Entity = Entity.new()
	entity.data = entity_data
	entity.display_name = entity_name
	entity.is_playable = true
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
