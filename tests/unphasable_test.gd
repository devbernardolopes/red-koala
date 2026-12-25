extends Node

## Unphasable cells (phase 3): cells painted on a level's Unphasable
## marker layer are treated as if the mover were not phasing, so whatever
## blocks a walking entity there (wall or tree structure, closed door,
## wall element) also blocks a phasing one — while unmarked cells, open
## doors, destroyed walls, flying and walking movers all behave as
## before. The mark layer stays in the editor only: it is hidden in game
## and kept out of terrain loading, repainting and bounds. Expectations
## derive from the authored terrain resources and painted tiles.

class UnphasableTestUniverse:
	extends Universe

	func _ready() -> void:
		# The test wires every member by hand (see mouse_stairs test).
		pass

	func _world_tile_at_cursor() -> Vector2i:
		return Vector2i.ZERO

	func _known_tiles_for(_actor: Entity) -> Dictionary[Vector2i, bool]:
		var known: Dictionary[Vector2i, bool] = {}
		for x: int in range(-2, 13):
			for y: int in range(-2, 31):
				known[Vector2i(x, y)] = true
		return known


class UnphasableTestTurnManager:
	extends TurnManager

	var test_board: Board = null
	var spent_actions: int = 0

	func on_player_action() -> void:
		if state == State.PLAYER and actions and actions.has_acted():
			spent_actions += 1
		actions.begin_turn(current_actor)
		actions.board = test_board


const UNMARKED_WALL: Vector2i = Vector2i(2, 0)
const MARKED_WALL: Vector2i = Vector2i(2, 2)
const MARKED_TREE: Vector2i = Vector2i(2, 4)
const DESTROY_WALL: Vector2i = Vector2i(2, 6)
const MARKED_DOOR: Vector2i = Vector2i(2, 8)
const MARKED_FLOOR: Vector2i = Vector2i(2, 10)
const DIAGONAL_WALL: Vector2i = Vector2i(2, 12)
const HELD_WALL: Vector2i = Vector2i(3, 14)
const CLICK_MARKED_WALL: Vector2i = Vector2i(3, 16)
const CLICK_PLAIN_WALL: Vector2i = Vector2i(3, 18)
const REMEMBERED_WALL: Vector2i = Vector2i(6, 20)
const BLIND_WALL: Vector2i = Vector2i(3, 25)
const DOOR_PLAIN: Vector2i = Vector2i(2, 24)
const WALL_ELEMENT: Vector2i = Vector2i(2, 26)
const FLY_WALL: Vector2i = Vector2i(2, 28)
const FLY_FLOOR: Vector2i = Vector2i(2, 29)
const FAR_MARK: Vector2i = Vector2i(200, 200)

var failures: PackedStringArray = []
var _floor_data: TerrainData = null
var _wall_data: TerrainData = null
var _tree_data: TerrainData = null
var _terrain_break_cells: Array[Vector2i] = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	await _test_unphasable()
	await _test_authored_levels()
	_test_level_without_layer()
	if failures.is_empty():
		print("Unphasable tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _load_terrain(filename: String) -> TerrainData:
	return load("res://resources/terrain/" + filename) as TerrainData


func _has_bit(modes: int, mode: Helper.MoveMode) -> bool:
	return (modes & (1 << int(mode))) != 0


func _test_unphasable() -> void:
	var main_hand: AnatomyData = load(
			"res://resources/bodyparts/shared/main_hand.tres") as AnatomyData
	var hud_scene: PackedScene = load("res://scenes/hud/hud.tscn") as PackedScene
	var unphasable_tiles: TileSet = load(
			"res://resources/tilesets/unphasable.tres") as TileSet
	_floor_data = _load_terrain("dungeon_floor.tres")
	_wall_data = _load_terrain("wall.tres")
	_tree_data = _load_terrain("tree.tres")
	_expect(main_hand != null and hud_scene != null and unphasable_tiles != null
			and _floor_data != null and _wall_data != null
			and _tree_data != null,
			"Unphasable test content should load.")
	if not (main_hand and hud_scene and unphasable_tiles and _floor_data
			and _wall_data and _tree_data):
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
	var flyer: Entity = _make_entity(entity_data, "Bat", false)
	flyer.is_flying = true

	var universe: UnphasableTestUniverse = UnphasableTestUniverse.new()
	var hud: Hud = hud_scene.instantiate() as Hud
	hud.name = "Hud"
	universe.add_child(hud)
	var canvas_modulate: CanvasModulate = CanvasModulate.new()
	canvas_modulate.name = "CanvasModulate"
	universe.add_child(canvas_modulate)
	var filters: CanvasLayer = CanvasLayer.new()
	filters.name = "Filters"
	universe.add_child(filters)
	var turn_manager: UnphasableTestTurnManager = UnphasableTestTurnManager.new()
	turn_manager.name = "TurnManager"
	universe.add_child(turn_manager)

	var level: Level = Level.new()
	universe.add_child(level)
	var board: Board = Board.new()
	board.name = "Board"
	level.add_child(board)
	level.board = board
	var ground_layer: TileMapLayer = TileMapLayer.new()
	ground_layer.name = "Ground"
	ground_layer.tile_set = load(
			"res://resources/tilesets/terrain.tres") as TileSet
	level.add_child(ground_layer)
	for x: int in range(-2, 13):
		for y: int in range(-2, 31):
			ground_layer.set_cell(Vector2i(x, y), _floor_data.tile_source_id,
					_floor_data.tile_atlas_coords)
	var walls_layer: TileMapLayer = TileMapLayer.new()
	walls_layer.name = "Walls"
	walls_layer.tile_set = ground_layer.tile_set
	level.add_child(walls_layer)
	for wall_cell: Vector2i in [UNMARKED_WALL, MARKED_WALL, DESTROY_WALL,
			DIAGONAL_WALL, BLIND_WALL]:
		walls_layer.set_cell(wall_cell, _wall_data.tile_source_id,
				_wall_data.tile_atlas_coords)
	walls_layer.set_cell(MARKED_TREE, _tree_data.tile_source_id,
			_tree_data.tile_atlas_coords)
	var unphasable_layer: TileMapLayer = TileMapLayer.new()
	unphasable_layer.name = "Unphasable"
	unphasable_layer.tile_set = unphasable_tiles
	level.add_child(unphasable_layer)
	for mark_cell: Vector2i in [MARKED_WALL, MARKED_TREE, DESTROY_WALL,
			MARKED_DOOR, MARKED_FLOOR, DIAGONAL_WALL, HELD_WALL,
			CLICK_MARKED_WALL, REMEMBERED_WALL, BLIND_WALL, WALL_ELEMENT,
			FLY_WALL, FLY_FLOOR, FAR_MARK]:
		unphasable_layer.set_cell(mark_cell, 0, Vector2i.ZERO)
	var entities_node: Node2D = Node2D.new()
	entities_node.name = "Entities"
	level.add_child(entities_node)
	entities_node.add_child(actor)
	entities_node.add_child(flyer)
	board.place(actor, Vector2i.ZERO)
	board.place(flyer, Vector2i(0, 28))

	var fog: FogOfWar = FogOfWar.new()
	fog.name = "FogOfWar"
	level.add_child(fog)
	level.fog_of_war = fog
	var fog_full: TileMapLayer = TileMapLayer.new()
	fog_full.name = "FogFull"
	fog_full.tile_set = load(
			"res://resources/tilesets/dungeon_fog.tres") as TileSet
	fog_full.set_cell(Vector2i.ZERO, 0, Vector2i.ZERO)
	fog.add_child(fog_full)

	var actions: EntityActions = EntityActions.new()
	turn_manager.add_child(actions)
	actions.board = board
	actions.perception = Perception.new(board)
	actions.stun_chance = 0.0
	actions.confusion_chance = 0.0
	turn_manager.actions = actions
	turn_manager.perception = actions.perception
	turn_manager.test_board = board
	actions.terrain_break_confirmation_requested.connect(
			func(_entity: Entity, cell: Vector2i) -> void:
				_terrain_break_cells.append(cell))

	add_child(universe)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame

	level.board = board
	level.ensure_references()
	universe.hud = hud
	universe.turn_manager = turn_manager
	universe.active_level = level
	universe.party = [actor]
	universe.current_player_entity = actor
	universe.held_move = HeldMove.new()
	Journal.speaker = actor

	level.load_terrain()
	if not board.terrain_changed.is_connected(level._on_board_terrain_changed):
		board.terrain_changed.connect(level._on_board_terrain_changed)

	# Synthetic non-breakable walls for the held/click rows, where a break
	# prompt would swallow the step being exercised.
	var synth_wall: TerrainData = TerrainData.new()
	synth_wall.is_structure = true
	synth_wall.walkable = false
	synth_wall.blocks_sight = true
	synth_wall.tile_source_id = _wall_data.tile_source_id
	synth_wall.tile_atlas_coords = _wall_data.tile_atlas_coords
	for synth_cell: Vector2i in [HELD_WALL, CLICK_MARKED_WALL,
			CLICK_PLAIN_WALL, REMEMBERED_WALL, FLY_WALL]:
		board.set_terrain(synth_cell, synth_wall)
	for corridor_y: int in [15, 17, 19]:
		for x: int in range(1, 7):
			board.set_terrain(Vector2i(x, corridor_y), synth_wall)
	for x: int in range(1, 10):
		board.set_terrain(Vector2i(x, 21), synth_wall)

	var door: Door = Door.new()
	var door_wall: Wall = Wall.new()
	door_wall.name = "Wall"
	door.add_child(door_wall)
	level.add_child(door)
	door.wall.visible = false
	board.place(door, MARKED_DOOR)
	var plain_door: Door = Door.new()
	var plain_door_wall: Wall = Wall.new()
	plain_door_wall.name = "Wall"
	plain_door.add_child(plain_door_wall)
	level.add_child(plain_door)
	plain_door.wall.visible = false
	board.place(plain_door, DOOR_PLAIN)
	var wall_element: Wall = Wall.new()
	wall_element.walkable = false
	level.add_child(wall_element)
	board.place(wall_element, WALL_ELEMENT)

	fog.setup(level)
	fog.refresh()

	var fixture: Dictionary = {
		"universe": universe,
		"board": board,
		"actor": actor,
		"flyer": flyer,
		"turn_manager": turn_manager,
		"actions": actions,
		"fog": fog,
		"door": door,
		"synth_wall": synth_wall,
	}
	_test_board_rules(fixture)
	_test_phasing_steps(fixture)
	_test_doors(fixture)
	_test_destroyed_wall(fixture)
	_test_diagonal(fixture)
	_test_blind_touch(fixture)
	_test_held_key(fixture)
	_test_click_to_move(fixture)
	_test_remembered(fixture)
	_test_flying_and_walking(fixture)

	Input.action_release(&"right")
	Journal.speaker = null
	universe.free()


func _begin(fixture: Dictionary, entity: Entity) -> void:
	var turn_manager: UnphasableTestTurnManager = (
			fixture["turn_manager"] as UnphasableTestTurnManager)
	var actions: EntityActions = fixture["actions"] as EntityActions
	var board: Board = fixture["board"] as Board
	turn_manager.state = TurnManager.State.PLAYER
	turn_manager.current_actor = fixture["actor"] as Entity
	turn_manager.spent_actions = 0
	actions.begin_turn(entity)
	actions.board = board
	Journal.clear()


func _place(fixture: Dictionary, entity: Entity, tile: Vector2i) -> void:
	(fixture["board"] as Board).place(entity, tile)


func _test_board_rules(fixture: Dictionary) -> void:
	var board: Board = fixture["board"] as Board
	var actor: Entity = fixture["actor"] as Entity
	_expect(board.is_unphasable(MARKED_WALL) and board.is_unphasable(FAR_MARK)
			and not board.is_unphasable(UNMARKED_WALL),
			"Level loading should mark exactly the painted Unphasable cells.")
	_expect(board.get_terrain(FAR_MARK) == null
			and not board.get_bounds().has_point(FAR_MARK),
			"A lone painted mark should load no terrain and grow no bounds.")
	_expect(board.resolve_move_mode(MARKED_WALL, Helper.MoveMode.PHASE)
			== Helper.MoveMode.WALK
			and board.resolve_move_mode(UNMARKED_WALL, Helper.MoveMode.PHASE)
				== Helper.MoveMode.PHASE
			and board.resolve_move_mode(MARKED_WALL, Helper.MoveMode.WALK)
				== Helper.MoveMode.WALK
			and board.resolve_move_mode(MARKED_WALL, Helper.MoveMode.FLY)
				== Helper.MoveMode.FLY,
			"Only phasing on a marked cell should resolve to walking.")
	_expect(board.is_tile_blocked(MARKED_WALL, actor, Helper.MoveMode.PHASE)
			and not board.is_tile_blocked(UNMARKED_WALL, actor, Helper.MoveMode.PHASE)
			and board.is_tile_blocked(MARKED_TREE, actor, Helper.MoveMode.PHASE)
			and not board.is_tile_blocked(MARKED_FLOOR, actor, Helper.MoveMode.PHASE),
			"A phasing tile check should block on marked wall/tree and "
			+ "pass on unmarked wall and marked floor.")
	_expect(board.is_tile_blocked(UNMARKED_WALL, actor, Helper.MoveMode.WALK)
			and board.is_tile_blocked(UNMARKED_WALL, actor, Helper.MoveMode.FLY)
			and not board.is_tile_blocked(MARKED_FLOOR, actor, Helper.MoveMode.WALK),
			"Walking and flying checks should be unchanged by marks.")
	_place(fixture, actor, Vector2i(1, 12))
	_expect(not board.can_step(actor, Vector2i(1, 1), Helper.MoveMode.PHASE),
			"A marked wall corner should refuse a phasing diagonal step.")
	board.set_unphasable(DIAGONAL_WALL, false)
	_expect(board.can_step(actor, Vector2i(1, 1), Helper.MoveMode.PHASE),
			"Unmarked, the same diagonal corner should pass phasing.")
	board.set_unphasable(DIAGONAL_WALL, true)


func _test_phasing_steps(fixture: Dictionary) -> void:
	var board: Board = fixture["board"] as Board
	var actor: Entity = fixture["actor"] as Entity
	var actions: EntityActions = fixture["actions"] as EntityActions
	actor.is_phasing = true

	_begin(fixture, actor)
	_place(fixture, actor, Vector2i(1, 0))
	_expect(actions.bump(actor, Vector2i.RIGHT, false, false)
			and actions.has_acted() and board.get_origin(actor) == UNMARKED_WALL,
			"A phasing step should pass through an unmarked wall.")

	_begin(fixture, actor)
	_place(fixture, actor, Vector2i(1, 2))
	_expect(not actions.bump(actor, Vector2i.RIGHT, false, false)
			and not actions.has_acted()
			and board.get_origin(actor) == Vector2i(1, 2),
			"A marked wall should refuse a phasing bump for free.")

	_begin(fixture, actor)
	_place(fixture, actor, Vector2i(1, 2))
	_expect(not actions.move(actor, Vector2i.RIGHT)
			and not actions.has_acted()
			and board.get_origin(actor) == Vector2i(1, 2),
			"A marked wall should refuse a direct phasing move for free.")

	_begin(fixture, actor)
	_place(fixture, actor, Vector2i(1, 4))
	_expect(not actions.bump(actor, Vector2i.RIGHT, false, false)
			and not actions.has_acted()
			and board.get_origin(actor) == Vector2i(1, 4),
			"A marked tree should refuse a phasing bump for free.")

	_begin(fixture, actor)
	_place(fixture, actor, Vector2i(1, 10))
	_expect(actions.bump(actor, Vector2i.RIGHT, false, false)
			and board.get_origin(actor) == MARKED_FLOOR,
			"A mark on open floor should have no effect on a phasing step.")

	_begin(fixture, actor)
	_place(fixture, actor, Vector2i(1, 26))
	_expect(not actions.bump(actor, Vector2i.RIGHT, false, false)
			and not actions.has_acted()
			and board.get_origin(actor) == Vector2i(1, 26),
			"A marked wall element should refuse a phasing bump for free.")


func _test_doors(fixture: Dictionary) -> void:
	var board: Board = fixture["board"] as Board
	var actor: Entity = fixture["actor"] as Entity
	var actions: EntityActions = fixture["actions"] as EntityActions
	var door: Door = fixture["door"] as Door
	actor.is_phasing = true

	_begin(fixture, actor)
	_place(fixture, actor, Vector2i(1, 8))
	_expect(not actions.move(actor, Vector2i.RIGHT)
			and not actions.has_acted()
			and board.get_origin(actor) == Vector2i(1, 8),
			"A marked closed door should refuse a phasing move for free.")

	_begin(fixture, actor)
	_expect(actions.interact_with_object(actor, door, Door.ACTION_OPEN),
			"The marked door should still open by interaction.")
	_begin(fixture, actor)
	_expect(actions.move(actor, Vector2i.RIGHT)
			and board.get_origin(actor) == MARKED_DOOR,
			"Through the opened marked door a phasing step should pass.")

	_begin(fixture, actor)
	_place(fixture, actor, Vector2i(1, 24))
	_expect(actions.move(actor, Vector2i.RIGHT)
			and board.get_origin(actor) == DOOR_PLAIN,
			"An unmarked closed door should still let phasing pass.")


func _test_destroyed_wall(fixture: Dictionary) -> void:
	var board: Board = fixture["board"] as Board
	var actor: Entity = fixture["actor"] as Entity
	var actions: EntityActions = fixture["actions"] as EntityActions
	actor.is_phasing = true

	_terrain_break_cells.clear()
	_begin(fixture, actor)
	_place(fixture, actor, Vector2i(1, 6))
	_expect(not actions.bump(actor, Vector2i.RIGHT)
			and not actions.has_acted()
			and _terrain_break_cells == [DESTROY_WALL]
			and board.get_origin(actor) == Vector2i(1, 6),
			"Bumping a marked breakable wall should keep today's break "
			+ "prompt and spend nothing.")
	_terrain_break_cells.clear()
	_begin(fixture, actor)
	_place(fixture, actor, Vector2i(1, 0))
	_expect(actions.bump(actor, Vector2i.RIGHT)
			and board.get_origin(actor) == UNMARKED_WALL
			and _terrain_break_cells.is_empty(),
			"A phasing bump into an unmarked breakable wall should pass "
			+ "through with no break prompt.")

	_expect(board.damage_terrain(DESTROY_WALL, _wall_data.max_hp)
			and board.get_structure(DESTROY_WALL) == null
			and board.get_ground(DESTROY_WALL) != null
			and board.get_ground(DESTROY_WALL)
					== _load_terrain("rubble.tres"),
			"Destroying the marked wall should apply its broken_into "
			+ "ground.")
	_begin(fixture, actor)
	_place(fixture, actor, Vector2i(1, 6))
	_expect(actions.bump(actor, Vector2i.RIGHT, false, false)
			and board.get_origin(actor) == DESTROY_WALL,
			"A destroyed marked wall should stop blocking phasing.")


func _test_diagonal(fixture: Dictionary) -> void:
	var board: Board = fixture["board"] as Board
	var actor: Entity = fixture["actor"] as Entity
	var actions: EntityActions = fixture["actions"] as EntityActions
	actor.is_phasing = true

	_begin(fixture, actor)
	_place(fixture, actor, Vector2i(1, 12))
	_expect(not actions.bump(actor, Vector2i(1, 1), false, false)
			and not actions.has_acted()
			and board.get_origin(actor) == Vector2i(1, 12),
			"A diagonal step past a marked wall corner should be refused "
			+ "for free.")
	board.set_unphasable(DIAGONAL_WALL, false)
	_begin(fixture, actor)
	_expect(actions.bump(actor, Vector2i(1, 1), false, false)
			and board.get_origin(actor) == Vector2i(2, 13),
			"Without the mark the same diagonal should pass phasing.")
	board.set_unphasable(DIAGONAL_WALL, true)


func _test_blind_touch(fixture: Dictionary) -> void:
	var actor: Entity = fixture["actor"] as Entity
	var actions: EntityActions = fixture["actions"] as EntityActions
	var fog: FogOfWar = fixture["fog"] as FogOfWar
	# A bare blindness property: the authored one requires a can_see body
	# part this fixture's anatomy does not have (see other tests).
	var blindness_data: PropertyData = PropertyData.new()
	blindness_data.id = &"blindness"
	actor.add_property(blindness_data)
	actor.is_phasing = true

	_begin(fixture, actor)
	_place(fixture, actor, Vector2i(2, 25))
	_expect(not fog.is_tile_visible(BLIND_WALL)
			and not fog.get_known_blocked_modes().has(BLIND_WALL),
			"Precondition: the blind wall tile should be unseen and "
			+ "unlearned.")
	_expect(not actions.bump(actor, Vector2i.RIGHT, false, false)
			and not actions.has_acted()
			and actions.last_move_learned_blocker,
			"A blind phasing bump into a marked wall should refuse for "
			+ "free and report touch learning.")
	var modes: int = fog.get_known_blocked_modes().get(BLIND_WALL, 0)
	_expect(_has_bit(modes, Helper.MoveMode.WALK)
			and _has_bit(modes, Helper.MoveMode.PHASE),
			"Touch learning should remember the marked wall as blocked "
			+ "for walking and phasing.")
	actor.remove_property(blindness_data)


func _test_held_key(fixture: Dictionary) -> void:
	var universe: Universe = fixture["universe"] as Universe
	var board: Board = fixture["board"] as Board
	var actor: Entity = fixture["actor"] as Entity
	var turn_manager: UnphasableTestTurnManager = (
			fixture["turn_manager"] as UnphasableTestTurnManager)
	actor.is_phasing = true

	_begin(fixture, actor)
	_place(fixture, actor, Vector2i(0, 14))
	Input.action_release(&"right")
	universe._unhandled_input(_action_event(&"right"))
	Input.action_press(&"right")
	_expect(board.get_origin(actor) == Vector2i(1, 14)
			and universe.held_move.active,
			"A held press should step and start the hold.")
	universe._process_held_move(1.0)
	_expect(board.get_origin(actor) == Vector2i(2, 14)
			and universe.held_move.active,
			"Held repeats should walk up to the marked wall.")
	var spent_before: int = turn_manager.spent_actions
	universe._process_held_move(1.0)
	_expect(not universe.held_move.active
			and board.get_origin(actor) == Vector2i(2, 14)
			and turn_manager.spent_actions == spent_before,
			"The repeat into the marked wall should cancel the hold "
			+ "without spending the turn.")
	Input.action_release(&"right")


func _test_click_to_move(fixture: Dictionary) -> void:
	var universe: Universe = fixture["universe"] as Universe
	var board: Board = fixture["board"] as Board
	var actor: Entity = fixture["actor"] as Entity
	actor.is_phasing = true

	_begin(fixture, actor)
	_place(fixture, actor, Vector2i(0, 16))
	universe._start_path_move(Vector2i(5, 16))
	var visited_marked: Array[Vector2i] = _drive_path(fixture)
	_expect(not universe._path_move_active
			and not visited_marked.has(CLICK_MARKED_WALL),
			"A click path should never enter the marked wall cell.")

	_begin(fixture, actor)
	_place(fixture, actor, Vector2i(0, 18))
	universe._start_path_move(Vector2i(5, 18))
	var visited_plain: Array[Vector2i] = _drive_path(fixture)
	_expect(visited_plain.has(CLICK_PLAIN_WALL)
			and board.get_origin(actor) == Vector2i(5, 18)
			and not universe._path_move_active,
			"A click path should phase through the unmarked wall to its "
			+ "destination.")


func _test_remembered(fixture: Dictionary) -> void:
	var universe: Universe = fixture["universe"] as Universe
	var board: Board = fixture["board"] as Board
	var actor: Entity = fixture["actor"] as Entity
	var fog: FogOfWar = fixture["fog"] as FogOfWar
	actor.is_phasing = true

	_begin(fixture, actor)
	_place(fixture, actor, Vector2i(4, 20))
	fog.refresh()
	var seen_modes: int = fog.get_known_blocked_modes().get(REMEMBERED_WALL, 0)
	_expect(fog.is_tile_visible(REMEMBERED_WALL)
			and _has_bit(seen_modes, Helper.MoveMode.PHASE)
			and _has_bit(seen_modes, Helper.MoveMode.WALK),
			"Precondition: seeing the marked wall should remember it "
			+ "blocked for phasing and walking.")
	_place(fixture, actor, Vector2i(0, 20))
	fog.refresh()
	_expect(not fog.is_tile_visible(REMEMBERED_WALL),
			"Precondition: the marked wall should be out of sight.")
	var path: Array[Vector2i] = board.find_path(
			actor, Vector2i(9, 20), Helper.MoveMode.PHASE,
			universe._path_options_for(actor))
	_expect(not path.has(REMEMBERED_WALL),
			"Remembered blocked modes should keep a phasing path out of "
			+ "the marked wall.")
	_begin(fixture, actor)
	universe._start_path_move(Vector2i(9, 20))
	var visited: Array[Vector2i] = _drive_path(fixture)
	_expect(not universe._path_move_active
			and not visited.has(REMEMBERED_WALL),
			"Click-to-move on remembered knowledge should never enter "
			+ "the marked wall.")


func _test_flying_and_walking(fixture: Dictionary) -> void:
	var board: Board = fixture["board"] as Board
	var actor: Entity = fixture["actor"] as Entity
	var flyer: Entity = fixture["flyer"] as Entity
	var actions: EntityActions = fixture["actions"] as EntityActions

	_begin(fixture, flyer)
	_place(fixture, flyer, Vector2i(1, 28))
	_expect(not actions.move(flyer, Vector2i.RIGHT)
			and not actions.has_acted()
			and board.get_origin(flyer) == Vector2i(1, 28),
			"A marked wall should block flying exactly as an unmarked "
			+ "one does.")
	_begin(fixture, flyer)
	_place(fixture, flyer, Vector2i(1, 29))
	_expect(actions.move(flyer, Vector2i.RIGHT)
			and board.get_origin(flyer) == FLY_FLOOR,
			"A marked open floor should pass flying.")
	_begin(fixture, flyer)
	_place(fixture, flyer, Vector2i(1, 0))
	_expect(not actions.move(flyer, Vector2i.RIGHT)
			and board.get_origin(flyer) == Vector2i(1, 0),
			"Flying into an unmarked wall should refuse as before.")

	actor.is_phasing = false
	_begin(fixture, actor)
	_place(fixture, actor, Vector2i(1, 2))
	_expect(not actions.move(actor, Vector2i.RIGHT)
			and board.get_origin(actor) == Vector2i(1, 2),
			"A walking mover should be refused by the marked wall as "
			+ "before.")
	actor.is_phasing = true


func _test_authored_levels() -> void:
	var unphasable_path: String = "res://resources/tilesets/unphasable.tres"
	for scene_path: String in [
		"res://scenes/levels/level_01.tscn",
		"res://scenes/levels/level_02.tscn",
		"res://scenes/levels/red_dungeon.tscn",
	]:
		var packed: PackedScene = load(scene_path) as PackedScene
		_expect(packed != null, "Level scene %s should load." % scene_path)
		if not packed:
			continue
		var level: Node = packed.instantiate()
		add_child(level)
		await get_tree().process_frame
		var marks: TileMapLayer = level.get_node_or_null(
				"Unphasable") as TileMapLayer
		var walls: TileMapLayer = level.get_node_or_null(
				"Walls") as TileMapLayer
		_expect(marks != null and marks.tile_set != null
				and marks.tile_set.resource_path == unphasable_path
				and not marks.visible
				and marks.get_index() > walls.get_index(),
				("Level %s should carry a runtime-hidden Unphasable "
				+ "layer above Walls with the marker tileset.") % scene_path)
		remove_child(level)
		level.free()


func _test_level_without_layer() -> void:
	var level: Level = Level.new()
	var board: Board = Board.new()
	board.name = "Board"
	level.add_child(board)
	level.board = board
	var tile_set: TileSet = load(
			"res://resources/tilesets/terrain.tres") as TileSet
	var ground_layer: TileMapLayer = TileMapLayer.new()
	ground_layer.name = "Ground"
	ground_layer.tile_set = tile_set
	ground_layer.set_cell(Vector2i.ZERO, _floor_data.tile_source_id,
			_floor_data.tile_atlas_coords)
	ground_layer.set_cell(Vector2i.RIGHT, _floor_data.tile_source_id,
			_floor_data.tile_atlas_coords)
	level.add_child(ground_layer)
	var walls_layer: TileMapLayer = TileMapLayer.new()
	walls_layer.name = "Walls"
	walls_layer.tile_set = tile_set
	walls_layer.set_cell(Vector2i.RIGHT, _wall_data.tile_source_id,
			_wall_data.tile_atlas_coords)
	level.add_child(walls_layer)

	level.load_terrain()
	_expect(board.get_structure(Vector2i.RIGHT) == _wall_data
			and not board.is_unphasable(Vector2i.RIGHT)
			and board.resolve_move_mode(Vector2i.RIGHT, Helper.MoveMode.PHASE)
				== Helper.MoveMode.PHASE,
			"A level without an Unphasable layer should load cleanly with "
			+ "no marks.")
	level.free()


func _drive_path(fixture: Dictionary) -> Array[Vector2i]:
	var universe: Universe = fixture["universe"] as Universe
	var board: Board = fixture["board"] as Board
	var actor: Entity = fixture["actor"] as Entity
	var visited: Array[Vector2i] = []
	var steps: int = 0
	while universe._path_move_active and steps < 40:
		universe._process_path_move(1.0)
		visited.append(board.get_origin(actor))
		steps += 1
	return visited


func _action_event(action: StringName) -> InputEventAction:
	var event: InputEventAction = InputEventAction.new()
	event.action = action
	event.pressed = true
	return event


func _make_entity(entity_data: EntityData, entity_name: String,
		playable: bool) -> Entity:
	var entity: Entity = Entity.new()
	entity.data = entity_data
	# Fixture geometry assumes radius-4 sight (e.g. the remembered-wall
	# retreat); the Entity default FOV is now 8, so pin it here.
	entity.fov = 4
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
