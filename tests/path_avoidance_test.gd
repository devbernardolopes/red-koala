extends Node

## Path tests for teleport pads: pads are ordinary floor now. Playable (and
## monster) movers route straight across them, a plain click onto a pad
## rests there, and only an explicit double-click use (or panel use) teleports.

class OpenPathTestUniverse:
	extends Universe

	func _known_tiles_for(_actor: Entity) -> Dictionary[Vector2i, bool]:
		var known: Dictionary[Vector2i, bool] = {}
		for x: int in range(-2, 10):
			for y: int in range(-2, 4):
				known[Vector2i(x, y)] = true
		return known


class PathMoveTestTurnManager:
	extends TurnManager

	var test_board: Board = null

	func on_player_action() -> void:
		# Keep the same player turn open so a multi-step click path can move
		# one tile per _process_path_move call.
		actions.begin_turn(current_actor)
		actions.board = test_board


var failures: PackedStringArray = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_pads_are_ordinary_floor()
	_test_destination_is_pad()
	_test_only_route_crosses_pad()
	_test_pads_that_do_nothing()
	_test_concealed_pad()
	_test_adjacent_stand_tile()
	_test_multi_tile_mover()
	_test_harmful_terrain_still_avoided()
	_test_click_paths_with_universe()
	if failures.is_empty():
		print("Path avoidance tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _test_pads_are_ordinary_floor() -> void:
	var board: Board = _new_board()
	var actor: Entity = _make_actor(Vector2i.ZERO, true)
	board.place(actor, Vector2i.ZERO)
	var pad: TeleportPad = _make_pad(Vector2i(2, 0))
	board.place(pad, Vector2i(2, 0))
	var pad_destination: TeleportPad = _make_pad(Vector2i(6, 0))
	board.place(pad_destination, Vector2i(6, 0))
	pad.destination = pad_destination

	var default_path: Array[Vector2i] = board.find_path(actor, Vector2i(4, 0))
	_expect(
			default_path.has(Vector2i(2, 0)),
			"Default options should route straight across the pad (monsters).")
	_expect(
			default_path.back() == Vector2i(4, 0),
			"The default route should reach the destination.")

	var options: PathOptions = _avoid_options()
	var crossing: Array[Vector2i] = board.find_path(
			actor, Vector2i(4, 0), Helper.MoveMode.WALK, options)
	_expect(
			crossing.has(Vector2i(2, 0)),
			"A pad is ordinary floor: even an avoiding route crosses it.")
	_expect(
			crossing.back() == Vector2i(4, 0),
			"The crossing route should still reach the destination.")
	_free_board(board, [actor, pad, pad_destination])


func _test_destination_is_pad() -> void:
	var board: Board = _new_board()
	var actor: Entity = _make_actor(Vector2i.ZERO, true)
	board.place(actor, Vector2i.ZERO)
	var pad: TeleportPad = _make_pad(Vector2i(2, 0))
	board.place(pad, Vector2i(2, 0))
	var pad_destination: TeleportPad = _make_pad(Vector2i(6, 0))
	board.place(pad_destination, Vector2i(6, 0))
	pad.destination = pad_destination
	var other_pad: TeleportPad = _make_pad(Vector2i(4, 0))
	board.place(other_pad, Vector2i(4, 0))
	var other_destination: TeleportPad = _make_pad(Vector2i(7, 0))
	board.place(other_destination, Vector2i(7, 0))
	other_pad.destination = other_destination

	var path: Array[Vector2i] = board.find_path(
			actor, Vector2i(2, 0), Helper.MoveMode.WALK, _avoid_options())
	_expect(path.back() == Vector2i(2, 0), "A clicked pad should be entered.")
	var beyond: Array[Vector2i] = board.find_path(
			actor, Vector2i(5, 0), Helper.MoveMode.WALK, _avoid_options())
	_expect(
			beyond.has(Vector2i(2, 0)) and beyond.has(Vector2i(4, 0)),
			"Pads along the way are ordinary floor, destination or not.")
	_free_board(
			board, [actor, pad, pad_destination, other_pad, other_destination])


func _test_only_route_crosses_pad() -> void:
	var board: Board = _new_board()
	var actor: Entity = _make_actor(Vector2i.ZERO, true)
	board.place(actor, Vector2i.ZERO)
	var pad: TeleportPad = _make_pad(Vector2i(2, 0))
	board.place(pad, Vector2i(2, 0))
	var pad_destination: TeleportPad = _make_pad(Vector2i(6, 0))
	board.place(pad_destination, Vector2i(6, 0))
	pad.destination = pad_destination
	var walls: Array[Node] = []
	for x: int in range(-1, 5):
		for y: int in range(-1, 2):
			if y == 0 and x >= 0 and x <= 3:
				continue
			walls.append(_make_wall(board, Vector2i(x, y)))
	var elements: Array = [actor, pad, pad_destination]
	elements.append_array(walls)

	var options: PathOptions = _avoid_options()
	var path: Array[Vector2i] = board.find_path(
			actor, Vector2i(3, 0), Helper.MoveMode.WALK, options)
	_expect(
			path.has(Vector2i(2, 0)),
			"A route that must cross the pad should go straight over it.")
	_expect(
			path.back() == Vector2i(3, 0),
			"The crossing route should reach the destination past the pad.")
	_free_board(board, elements)


func _test_pads_that_do_nothing() -> void:
	var board: Board = _new_board()
	var actor: Entity = _make_actor(Vector2i.ZERO, true)
	board.place(actor, Vector2i.ZERO)
	var inactive_pad: TeleportPad = _make_pad(Vector2i(2, 0))
	board.place(inactive_pad, Vector2i(2, 0))
	var inactive_destination: TeleportPad = _make_pad(Vector2i(6, 0))
	board.place(inactive_destination, Vector2i(6, 0))
	inactive_pad.destination = inactive_destination
	inactive_pad.active = false
	var destinationless_actor: Entity = _make_actor(Vector2i(0, 2), true)
	board.place(destinationless_actor, Vector2i(0, 2))
	var destinationless_pad: TeleportPad = _make_pad(Vector2i(2, 2))
	board.place(destinationless_pad, Vector2i(2, 2))

	var options: PathOptions = _avoid_options()
	var inactive_path: Array[Vector2i] = board.find_path(
			actor, Vector2i(4, 0), Helper.MoveMode.WALK, options)
	_expect(
			inactive_path.has(Vector2i(2, 0)),
			"An inactive pad should be crossed like ordinary floor.")
	var destinationless_path: Array[Vector2i] = board.find_path(
			destinationless_actor, Vector2i(4, 2), Helper.MoveMode.WALK,
			options)
	_expect(
			destinationless_path.has(Vector2i(2, 2)),
			"A pad without a destination should be crossed like floor.")
	_free_board(
			board, [actor, inactive_pad, inactive_destination,
					destinationless_actor, destinationless_pad])


func _test_concealed_pad() -> void:
	var board: Board = _new_board()
	var player: Entity = _make_actor(Vector2i.ZERO, true)
	board.place(player, Vector2i.ZERO)
	var player_pad: TeleportPad = _make_pad(Vector2i(2, 0))
	board.place(player_pad, Vector2i(2, 0))
	var player_destination: TeleportPad = _make_pad(Vector2i(6, 0))
	board.place(player_destination, Vector2i(6, 0))
	player_pad.destination = player_destination
	player_pad.concealed = true
	var monster: Entity = _make_actor(Vector2i(0, 2), false)
	board.place(monster, Vector2i(0, 2))
	var monster_pad: TeleportPad = _make_pad(Vector2i(2, 2))
	board.place(monster_pad, Vector2i(2, 2))
	var monster_destination: TeleportPad = _make_pad(Vector2i(6, 2))
	board.place(monster_destination, Vector2i(6, 2))
	monster_pad.destination = monster_destination
	monster_pad.concealed = true

	var options: PathOptions = _avoid_options()
	var player_path: Array[Vector2i] = board.find_path(
			player, Vector2i(4, 0), Helper.MoveMode.WALK, options)
	_expect(
			player_path.has(Vector2i(2, 0)),
			"A concealed pad should be crossed like ordinary floor.")
	var monster_path: Array[Vector2i] = board.find_path(
			monster, Vector2i(4, 2), Helper.MoveMode.WALK, options)
	_expect(
			monster_path.has(Vector2i(2, 2)),
			"A concealed pad should be crossed by a monster with the flag.")
	_free_board(
			board, [player, player_pad, player_destination,
					monster, monster_pad, monster_destination])


func _test_adjacent_stand_tile() -> void:
	var board: Board = _new_board()
	var actor: Entity = _make_actor(Vector2i.ZERO, true)
	board.place(actor, Vector2i.ZERO)
	var pad: TeleportPad = _make_pad(Vector2i(1, 0))
	board.place(pad, Vector2i(1, 0))
	var pad_destination: TeleportPad = _make_pad(Vector2i(6, 0))
	board.place(pad_destination, Vector2i(6, 0))
	pad.destination = pad_destination
	var target: Entity = _make_actor(Vector2i(2, 0), false)
	board.place(target, Vector2i(2, 0))

	var path: Array[Vector2i] = board.find_path_to_adjacent(
			actor, target, Helper.MoveMode.WALK, _avoid_options())
	_expect(not path.is_empty(), "An adjacent stand tile should still exist.")
	_expect(
			path.has(Vector2i(1, 0)),
			"A stand tile on a pad is ordinary floor and may be chosen.")
	_free_board(board, [actor, pad, pad_destination, target])


func _test_multi_tile_mover() -> void:
	var board: Board = _new_board()
	var actor: Entity = Entity.new()
	actor.tile_size = 2
	actor.is_playable = true
	board.place(actor, Vector2i.ZERO)
	var pad: TeleportPad = _make_pad(Vector2i(2, 1))
	board.place(pad, Vector2i(2, 1))
	var pad_destination: TeleportPad = _make_pad(Vector2i(7, 3))
	board.place(pad_destination, Vector2i(7, 3))
	pad.destination = pad_destination

	var path: Array[Vector2i] = board.find_path(
			actor, Vector2i(4, 0), Helper.MoveMode.WALK, _avoid_options())
	_expect(not path.is_empty(), "A multi-tile mover should still find a route.")
	if not path.is_empty():
		_expect(
				path.back() == Vector2i(4, 0),
				"A multi-tile mover should still reach the destination.")
	var overlaps_pad: bool = false
	for origin: Vector2i in path:
		if Board.footprint_cells(origin, 2).has(Vector2i(2, 1)):
			overlaps_pad = true
			break
	_expect(
			overlaps_pad,
			"A multi-tile mover should cross a pad under any footprint cell.")
	_free_board(board, [actor, pad, pad_destination])


func _test_harmful_terrain_still_avoided() -> void:
	var board: Board = _new_board()
	var actor: Entity = _make_actor(Vector2i.ZERO, true)
	board.place(actor, Vector2i.ZERO)
	var lava: TerrainData = load("res://resources/terrain/lava.tres")
	board.set_terrain(Vector2i(1, 0), lava)

	var options: PathOptions = PathOptions.new()
	options.avoid_harmful = true
	var path: Array[Vector2i] = board.find_path(
			actor, Vector2i(2, 0), Helper.MoveMode.WALK, options)
	_expect(
			not path.has(Vector2i(1, 0)),
			"Harmful terrain should still be avoided with avoid_harmful.")
	_expect(
			path.back() == Vector2i(2, 0),
			"Avoiding lava should still reach the destination.")
	_free_board(board, [actor])


func _test_click_paths_with_universe() -> void:
	var universe: OpenPathTestUniverse = OpenPathTestUniverse.new()
	var level: Level = Level.new()
	var board: Board = Board.new()
	level.board = board
	var actor: Entity = Entity.new()
	actor.is_playable = true
	var pad: TeleportPad = TeleportPad.new()
	var pad_destination: TeleportPad = TeleportPad.new()
	pad.destination = pad_destination
	board.place(actor, Vector2i.ZERO)
	board.place(pad, Vector2i(2, 0))
	board.place(pad_destination, Vector2i(7, 0))
	var actions: EntityActions = EntityActions.new()
	actions.begin_turn(actor)
	actions.board = board
	var turn_manager: PathMoveTestTurnManager = PathMoveTestTurnManager.new()
	turn_manager.test_board = board
	turn_manager.actions = actions
	turn_manager.current_actor = actor
	turn_manager.state = TurnManager.State.PLAYER
	universe.active_level = level
	universe.hud = Hud.new()
	universe.turn_manager = turn_manager
	universe.current_player_entity = actor
	var previous_speaker: Entity = Journal.speaker
	Journal.speaker = null

	universe._start_path_move(Vector2i(5, 0))
	_run_path_move(universe)
	_expect(
			board.get_origin(actor) == Vector2i(5, 0),
			"A click path should walk straight over a pad to the clicked tile.")
	_expect(
			not universe._path_move_active,
			"A click path should finish at its destination.")

	universe._start_path_move(Vector2i(2, 0))
	_run_path_move(universe)
	_expect(
			board.get_origin(actor) == Vector2i(2, 0),
			"Clicking the pad itself should rest on it, never teleport.")
	_expect(
			not universe._path_move_active,
			"The path move should end cleanly on arrival.")

	universe._handle_world_double_click(Vector2i(2, 0))
	_expect(
			universe._path_move_active
			and universe._path_move_kind == Universe.PathMoveKind.TELEPORT_PAD
			and universe._path_move_target == pad,
			"Double-clicking the pad underfoot should start a pad-use path.")
	_run_path_move(universe)
	_expect(
			board.get_origin(actor) == Vector2i(7, 0),
			"Double-clicking the pad underfoot should use it and teleport.")
	_expect(
			not universe._path_move_active
			and universe._path_move_destination == Vector2i.ZERO,
			"The path move should end cleanly after teleporting.")

	universe._handle_world_double_click(Vector2i(2, 0))
	_expect(
			universe._path_move_active
			and universe._path_move_kind == Universe.PathMoveKind.TELEPORT_PAD,
			"Double-clicking a distant pad should start a pad-use path.")
	_run_path_move(universe)
	_expect(
			board.get_origin(actor) == Vector2i(7, 0),
			"A distant pad double-click should walk there and use it.")
	_expect(
			not universe._path_move_active,
			"The distant pad path should finish after teleporting.")

	Journal.speaker = previous_speaker
	universe.hud.free()
	universe.free()
	turn_manager.free()
	actions.free()
	level.free()
	board.free()
	actor.free()
	pad.free()
	pad_destination.free()


func _run_path_move(universe: OpenPathTestUniverse) -> void:
	for _step: int in 10:
		if not universe._path_move_active:
			return
		universe._process_path_move(1.0)


func _new_board() -> Board:
	var board: Board = Board.new()
	add_child(board)
	return board


func _make_actor(tile: Vector2i, playable: bool) -> Entity:
	var actor: Entity = Entity.new()
	actor.is_playable = playable
	actor.position = Board.tile_to_world(tile)
	return actor


func _make_pad(tile: Vector2i) -> TeleportPad:
	var pad: TeleportPad = TeleportPad.new()
	pad.position = Board.tile_to_world(tile)
	return pad


func _make_wall(board: Board, tile: Vector2i) -> Wall:
	var wall: Wall = Wall.new()
	wall.walkable = false
	board.place(wall, tile)
	return wall


func _avoid_options() -> PathOptions:
	var options: PathOptions = PathOptions.new()
	options.avoid_path_elements = true
	return options


func _free_board(board: Board, elements: Array) -> void:
	board.free()
	for element: Base in elements:
		element.free()


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
