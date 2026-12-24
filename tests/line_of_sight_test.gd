extends Node

## Line of sight through diagonal wall junctions: a sight line must not
## squeeze through the shared corner point of two sight-blocking tiles, a
## single blocking tile at a crossed corner blocks the diagonal like every
## other corner-cutting rule on the board, and shallow lines are blocked by
## every tile the segment actually touches. Expectations derive from the
## authored wall terrain and the painted level_01 walls.

var failures: PackedStringArray = []
var _wall_data: TerrainData = null


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_wall_data = load("res://resources/terrain/wall.tres") as TerrainData
	_expect(_wall_data != null and _wall_data.blocks_sight,
			"Precondition: the authored wall terrain should block sight.")
	if _wall_data:
		_test_enclosed_room()
		_test_corner_graze()
		_test_shallow_slope()
		await _test_level01_corners()
	if failures.is_empty():
		print("Line of sight tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


## The enclosed room from the bug report: corners are empty tiles, the two
## walls beside each corner touch only diagonally.
##   .xxxx
##   x...x
##   x...x
##   x...x
##   .xxxx
func _test_enclosed_room() -> void:
	var board: Board = _new_board()
	for x: int in range(1, 6):
		board.set_terrain(Vector2i(x, 0), _wall_data)
		board.set_terrain(Vector2i(x, 4), _wall_data)
	for y: int in range(1, 4):
		board.set_terrain(Vector2i(0, y), _wall_data)
		board.set_terrain(Vector2i(5, y), _wall_data)
	var observer: Entity = _make_entity(true)
	board.place(observer, Vector2i(0, 0))
	var target: Entity = _make_entity(false)
	board.place(target, Vector2i(2, 2))
	var perception: Perception = Perception.new(board)
	_expect(board.blocks_sight(Vector2i(1, 0))
			and board.blocks_sight(Vector2i(0, 1))
			and not board.blocks_sight(Vector2i(0, 0))
			and not board.blocks_sight(Vector2i(1, 1)),
			"Precondition: the room corner walls should block sight and "
			+ "the corner and first interior tile should not.")
	_expect(not board.has_line_of_sight(Vector2i(0, 0), Vector2i(1, 1)),
			"Sight from the outside corner should not reach the first "
			+ "interior tile through the diagonal wall junction.")
	_expect(not board.has_line_of_sight(Vector2i(1, 1), Vector2i(0, 0)),
			"Sight through the diagonal wall junction should also be "
			+ "blocked from inside the room.")
	_expect(not board.has_line_of_sight(Vector2i(0, 0), Vector2i(2, 2)),
			"Sight from the outside corner should not reach deeper "
			+ "interior tiles through the diagonal wall junction.")
	_expect(not board.has_line_of_sight(Vector2i(-2, -2), Vector2i(2, 2)),
			"Sight along the diagonal extension of the room corner "
			+ "should not reach the interior.")
	_expect(not perception.can_see(observer, target),
			"An observer on the outside corner should not see an entity "
			+ "inside the room.")
	var lit_tiles: Array[Vector2i] = perception.lit_tiles(observer)
	_expect(lit_tiles.has(Vector2i(1, 0)) and lit_tiles.has(Vector2i(0, 1)),
			"The corner wall tiles themselves should still be lit.")
	var interior_lit: bool = false
	for x: int in range(1, 5):
		for y: int in range(1, 4):
			if lit_tiles.has(Vector2i(x, y)):
				interior_lit = true
	_expect(not interior_lit,
			"No interior floor tile should be lit from outside the "
			+ "enclosed room.")
	_free_board(board, [observer, target])


## One blocking tile at a crossed corner blocks the diagonal, exactly like
## Board.can_step and the projectile traces: no corner-cutting anywhere.
func _test_corner_graze() -> void:
	var board: Board = _new_board()
	_expect(board.has_line_of_sight(Vector2i(0, 0), Vector2i(1, 1)),
			"An open diagonal should have clear sight.")
	board.set_terrain(Vector2i(1, 0), _wall_data)
	_expect(not board.has_line_of_sight(Vector2i(0, 0), Vector2i(1, 1)),
			"A single wall at the crossed corner should block diagonal "
			+ "sight past it.")
	_expect(not board.has_line_of_sight(Vector2i(0, 0), Vector2i(2, 0)),
			"A straight wall between observer and target should block "
			+ "sight.")
	_expect(board.has_line_of_sight(Vector2i(0, 0), Vector2i(1, 0)),
			"A wall tile itself should still be visible (the destination "
			+ "endpoint is ignored).")
	board.set_terrain(Vector2i(1, 0), null)
	board.set_terrain(Vector2i(0, 1), _wall_data)
	_expect(not board.has_line_of_sight(Vector2i(0, 0), Vector2i(1, 1)),
			"A single wall at the other crossed corner should also block "
			+ "diagonal sight past it.")
	board.set_terrain(Vector2i(0, 1), null)
	board.set_terrain(Vector2i(1, 1), _wall_data)
	_expect(board.has_line_of_sight(Vector2i(0, 0), Vector2i(1, 1)),
			"A diagonal wall destination should be visible.")
	_expect(not board.has_line_of_sight(Vector2i(0, 0), Vector2i(2, 2)),
			"A diagonal wall between observer and target should block "
			+ "sight beyond it.")
	_free_board(board, [])


## On a shallow slope the segment can pass through a sliver of a tile that
## a centre-sampling walk never visits; that tile still blocks. A tile the
## segment never touches must not block, however close its centre lies.
func _test_shallow_slope() -> void:
	var board: Board = _new_board()
	board.set_terrain(Vector2i(2, 0), _wall_data)
	_expect(not board.has_line_of_sight(Vector2i(0, 0), Vector2i(4, 1)),
			"A shallow sight line clipping the corner of a wall tile "
			+ "should be blocked by it.")
	_expect(not board.has_line_of_sight(Vector2i(4, 1), Vector2i(0, 0)),
			"Shallow sight blocked by a clipped wall tile should be "
			+ "blocked in reverse too.")
	_expect(not board.has_line_of_sight(Vector2i(0, 0), Vector2i(3, 1)),
			"A sight line crossing the corner shared with a wall tile "
			+ "should be blocked by it.")
	board.set_terrain(Vector2i(2, 0), null)
	board.set_terrain(Vector2i(1, 1), _wall_data)
	_expect(board.has_line_of_sight(Vector2i(0, 0), Vector2i(4, 1)),
			"A wall tile the shallow sight line never touches should not "
			+ "block it.")
	_free_board(board, [])


## Level 01 as authored: find its diagonal wall junctions from the painted
## walls themselves and require every one of them to block sight.
func _test_level01_corners() -> void:
	var level_scene: PackedScene = load(
			"res://scenes/levels/level_01.tscn") as PackedScene
	_expect(level_scene != null, "Level 01 should load.")
	if not level_scene:
		return
	var level: Level = level_scene.instantiate() as Level
	add_child(level)
	await get_tree().process_frame
	level.ensure_references()
	var board: Board = level.board
	_expect(board != null, "Level 01 should have a board.")
	if not board:
		level.free()
		return
	level.load_elements()
	var bounds: Rect2i = board.get_bounds()
	var junctions: Array[Vector2i] = []
	for x: int in range(bounds.position.x, bounds.end.x):
		for y: int in range(bounds.position.y, bounds.end.y):
			var tile: Vector2i = Vector2i(x, y)
			if (not board.blocks_sight(tile)
					and not board.blocks_sight(tile + Vector2i(1, 1))
					and board.blocks_sight(tile + Vector2i(1, 0))
					and board.blocks_sight(tile + Vector2i(0, 1))):
				junctions.append(tile)
	_expect(not junctions.is_empty(),
			"Precondition: level 01 should paint diagonal wall junctions "
			+ "like the enclosed room's corners.")
	var leaked: bool = false
	for junction: Vector2i in junctions:
		if board.has_line_of_sight(junction, junction + Vector2i(1, 1)):
			leaked = true
	_expect(not leaked,
			"Sight should not pass through any diagonal wall junction "
			+ "painted in level 01.")
	level.free()


func _new_board() -> Board:
	var board: Board = Board.new()
	add_child(board)
	return board


func _make_entity(playable: bool) -> Entity:
	var entity: Entity = Entity.new()
	entity.walkable = false
	entity.is_playable = playable
	return entity


func _free_board(board: Board, elements: Array) -> void:
	board.free()
	for element: Base in elements:
		element.free()


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
