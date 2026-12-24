extends Node

## Ground/structure terrain split: each cell holds a permanent ground plus
## an optional structure on top, so destroying a structure reveals the
## ground. Covers the Board set/get/damage semantics, data-driven tile
## painting with authored variants preserved across load, registration and
## movement, and level_01's trees and brick walls (moved onto the Walls
## layer) staying solid, sight-blocking and painted. Expectations derive
## from the authored terrain resources and painted tiles.

var failures: PackedStringArray = []
var _terrain_events: Array[Vector2i] = []
var _tile_events: Array[Vector2i] = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	await _test_board_split()
	_test_level_painting()
	await _test_level01()
	if failures.is_empty():
		print("Terrain structure tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _load_terrain(filename: String) -> TerrainData:
	return load("res://resources/terrain/" + filename) as TerrainData


func _test_board_split() -> void:
	var floor_data: TerrainData = _load_terrain("dungeon_floor.tres")
	var grass_data: TerrainData = _load_terrain("grass.tres")
	var rubble_data: TerrainData = _load_terrain("rubble.tres")
	var water_data: TerrainData = _load_terrain("water.tres")
	var wall_data: TerrainData = _load_terrain("wall.tres")
	var brick_data: TerrainData = _load_terrain("brick_wall.tres")
	var tree_data: TerrainData = _load_terrain("tree.tres")
	_expect(floor_data != null and grass_data != null and rubble_data != null
			and water_data != null and wall_data != null
			and brick_data != null and tree_data != null,
			"Authored terrain resources should load.")
	if not (floor_data and grass_data and rubble_data and water_data
			and wall_data and brick_data and tree_data):
		return
	_expect(not ResourceLoader.exists(
					"res://resources/terrain/brick_wall_01.tres")
			and not ResourceLoader.exists(
					"res://resources/terrain/brick_wall_02.tres")
			and not ResourceLoader.exists(
					"res://resources/terrain/brick_wall_03.tres")
			and not ResourceLoader.exists(
					"res://resources/terrain/tree_01.tres"),
			"The split brick/tree resources should replace the old numbered ones.")
	_expect(not floor_data.is_structure and not grass_data.is_structure
			and not rubble_data.is_structure and not water_data.is_structure,
			"Floor, grass, rubble and water should be grounds, not structures.")
	_expect(wall_data.is_structure and brick_data.is_structure
			and tree_data.is_structure,
			"Wall, brick wall and tree should be structures.")
	_expect(brick_data.broken_into == null,
			"Brick wall should have no broken_into override, so destroying "
			+ "it reveals the ground under it.")
	_expect(wall_data.broken_into != null,
			"Wall should keep a broken_into override.")

	# Every authored terrain resource carries a tile to draw.
	var directory: DirAccess = DirAccess.open("res://resources/terrain/")
	_expect(directory != null, "The terrain resource directory should open.")
	if directory:
		directory.list_dir_begin()
		var filename: String = directory.get_next()
		while not filename.is_empty():
			if filename.ends_with(".tres"):
				var authored: TerrainData = _load_terrain(filename)
				_expect(authored != null and authored.tile_source_id >= 0,
						"Terrain resource %s should author a tile to draw."
						% filename)
			filename = directory.get_next()
		directory.list_dir_end()

	var board: Board = Board.new()
	board.terrain_changed.connect(
			func(cell: Vector2i) -> void: _terrain_events.append(cell))
	board.tile_changed.connect(
			func(cell: Vector2i) -> void: _tile_events.append(cell))
	var cell: Vector2i = Vector2i(0, 0)

	# Ground alone, then a structure over it.
	board.set_terrain(cell, floor_data)
	_expect(board.get_ground(cell) == floor_data
			and board.get_structure(cell) == null
			and board.get_terrain(cell) == floor_data,
			"A ground alone should be the ground and the effective terrain.")
	_terrain_events.clear()
	board.set_terrain(cell, wall_data)
	_expect(board.get_ground(cell) == floor_data
			and board.get_structure(cell) == wall_data
			and board.get_terrain(cell) == wall_data,
			"A structure over a ground should keep the ground beneath it.")
	_expect(_terrain_events == [cell],
			"Setting a structure should emit terrain_changed once.")
	_terrain_events.clear()
	_tile_events.clear()
	board.set_terrain(cell, wall_data)
	_expect(_terrain_events.is_empty() and _tile_events == [cell],
			"Re-setting the same structure should still emit tile_changed "
			+ "but not terrain_changed.")
	# A new ground replaces the ground and removes the structure.
	board.set_terrain(cell, grass_data)
	_expect(board.get_ground(cell) == grass_data
			and board.get_structure(cell) == null
			and board.get_terrain(cell) == grass_data,
			"Setting a ground should replace the ground and remove any "
			+ "structure.")
	# Destroying a breakable structure reveals the ground beneath it.
	board.set_terrain(cell, brick_data)
	_terrain_events.clear()
	_tile_events.clear()
	_expect(not board.damage_terrain(cell, 1)
			and board.get_structure(cell) == brick_data
			and board.get_terrain_damage(cell) == 1
			and _terrain_events.is_empty() and _tile_events == [cell],
			"Partial damage below the first stage should keep the "
			+ "structure, emit tile_changed only, and accumulate.")
	_terrain_events.clear()
	_expect(not board.damage_terrain(cell, brick_data.max_hp - 2)
			and board.get_structure(cell) == brick_data
			and board.get_terrain_damage(cell) == brick_data.max_hp - 1
			and _terrain_events == [cell],
			"Crossing a damage stage should emit terrain_changed once.")
	_terrain_events.clear()
	_expect(board.damage_terrain(cell, 1)
			and board.get_structure(cell) == null
			and board.get_ground(cell) == grass_data
			and board.get_terrain(cell) == grass_data
			and board.get_terrain_damage(cell) == 0
			and _terrain_events == [cell],
			"Destroying a structure should reveal the ground beneath it "
			+ "and reset its damage.")
	# Null removes both; removing again changes nothing.
	board.set_terrain(cell, null)
	_expect(board.get_ground(cell) == null and board.get_structure(cell) == null
			and board.get_terrain(cell) == null,
			"Setting null terrain should remove ground and structure.")
	_terrain_events.clear()
	board.set_terrain(cell, null)
	_expect(_terrain_events.is_empty(),
			"Removing already-absent terrain should not emit terrain_changed.")

	# A structure alone has no ground, and still blocks and hides sight
	# through the effective terrain.
	var tree_cell: Vector2i = Vector2i(5, 0)
	board.set_terrain(tree_cell, tree_data)
	_expect(board.get_ground(tree_cell) == null
			and board.get_structure(tree_cell) == tree_data
			and board.get_terrain(tree_cell) == tree_data
			and not tree_data.walkable and board.is_tile_blocked(tree_cell)
			and tree_data.blocks_sight and board.blocks_sight(tree_cell),
			"A lone structure should be effective, solid and sight-blocking.")

	# broken_into, when authored, overrides what destruction leaves behind.
	var override_structure: TerrainData = TerrainData.new()
	override_structure.is_structure = true
	override_structure.breakable = true
	override_structure.max_hp = 5
	override_structure.broken_into = rubble_data
	var override_cell: Vector2i = Vector2i(1, 0)
	board.set_terrain(override_cell, floor_data)
	board.set_terrain(override_cell, override_structure)
	_expect(board.damage_terrain(override_cell, override_structure.max_hp)
			and board.get_structure(override_cell) == null
			and board.get_ground(override_cell) == rubble_data
			and board.get_terrain(override_cell) == rubble_data,
			"Destroying a structure with broken_into should apply it as "
			+ "the new effective terrain.")

	# Destroying a ground with no override leaves the cell bare.
	var ground_only: TerrainData = TerrainData.new()
	ground_only.breakable = true
	ground_only.max_hp = 3
	var bare_cell: Vector2i = Vector2i(2, 0)
	board.set_terrain(bare_cell, ground_only)
	_expect(board.damage_terrain(bare_cell, ground_only.max_hp)
			and board.get_ground(bare_cell) == null
			and board.get_terrain(bare_cell) == null,
			"Destroying a ground with no broken_into should leave no terrain.")

	# Occupancy changes emit tile_changed but never terrain_changed.
	var occupied_cell: Vector2i = Vector2i(3, 0)
	board.set_terrain(occupied_cell, floor_data)
	_terrain_events.clear()
	_tile_events.clear()
	var mover: Entity = Entity.new()
	board.place(mover, occupied_cell)
	board.move_element(mover, Vector2i(4, 0))
	board.unregister(mover)
	mover.free()
	_expect(_terrain_events.is_empty() and not _tile_events.is_empty(),
			"Registering, moving and unregistering should not emit "
			+ "terrain_changed.")
	board.free()


func _test_level_painting() -> void:
	var floor_data: TerrainData = _load_terrain("dungeon_floor.tres")
	var grass_data: TerrainData = _load_terrain("grass.tres")
	var rubble_data: TerrainData = _load_terrain("rubble.tres")
	var water_data: TerrainData = _load_terrain("water.tres")
	var wall_data: TerrainData = _load_terrain("wall.tres")
	var brick_data: TerrainData = _load_terrain("brick_wall.tres")
	var tree_data: TerrainData = _load_terrain("tree.tres")
	var tile_set: TileSet = load(
			"res://resources/tilesets/terrain.tres") as TileSet
	_expect(tile_set != null, "The terrain tileset should load.")
	if not tile_set or not (floor_data and grass_data and rubble_data
			and water_data and wall_data and brick_data and tree_data):
		return

	var level: Level = Level.new()
	var board: Board = Board.new()
	board.name = "Board"
	level.add_child(board)
	level.board = board
	var ground_layer: TileMapLayer = TileMapLayer.new()
	ground_layer.name = "Ground"
	ground_layer.tile_set = tile_set
	level.add_child(ground_layer)
	var walls_layer: TileMapLayer = TileMapLayer.new()
	walls_layer.name = "Walls"
	walls_layer.tile_set = tile_set
	level.add_child(walls_layer)

	# Painted variants of each authored terrain.
	var water_cell: Vector2i = Vector2i(0, 0)
	var water_variant: Vector2i = _variant_coords(water_data, Vector2i(7, 0))
	ground_layer.set_cell(water_cell, water_data.tile_source_id, water_variant)
	var brick_cell: Vector2i = Vector2i(1, 0)
	ground_layer.set_cell(brick_cell, floor_data.tile_source_id,
			floor_data.tile_atlas_coords)
	var brick_variant: Vector2i = _variant_coords(brick_data, Vector2i(2, 1))
	walls_layer.set_cell(brick_cell, brick_data.tile_source_id, brick_variant)
	var tree_cell: Vector2i = Vector2i(2, 0)
	ground_layer.set_cell(tree_cell, grass_data.tile_source_id,
			grass_data.tile_atlas_coords)
	var tree_variant: Vector2i = _variant_coords(tree_data, Vector2i(5, 0))
	walls_layer.set_cell(tree_cell, tree_data.tile_source_id, tree_variant)
	var wall_cell: Vector2i = Vector2i(3, 0)
	ground_layer.set_cell(wall_cell, rubble_data.tile_source_id,
			rubble_data.tile_atlas_coords)
	walls_layer.set_cell(wall_cell, wall_data.tile_source_id,
			wall_data.tile_atlas_coords)

	var universe: Universe = Universe.new()
	level.setup(universe)
	_expect(board.get_ground(water_cell) == water_data
			and board.get_ground(brick_cell) == floor_data
			and board.get_structure(brick_cell) == brick_data
			and board.get_ground(tree_cell) == grass_data
			and board.get_structure(tree_cell) == tree_data
			and board.get_structure(wall_cell) == wall_data,
			"Loading should split painted grounds and structures.")
	_expect(_painted_at(ground_layer, water_cell) == water_variant
			and _painted_at(walls_layer, brick_cell) == brick_variant
			and _painted_at(walls_layer, tree_cell) == tree_variant
			and _painted_at(walls_layer, wall_cell)
					== wall_data.tile_atlas_coords,
			"Loading should keep authored painted variants.")
	_expect(board.is_tile_blocked(tree_cell) and board.blocks_sight(tree_cell),
			"A loaded tree should be solid and block sight.")

	# An entity registering on and moving across painted cells must not
	# repaint their variants.
	board.terrain_changed.connect(
			func(changed_cell: Vector2i) -> void: _terrain_events.append(changed_cell))
	_terrain_events.clear()
	var mover: Entity = Entity.new()
	board.place(mover, water_cell)
	board.move_element(mover, brick_cell)
	board.move_element(mover, tree_cell)
	board.unregister(mover)
	mover.free()
	_expect(_terrain_events.is_empty()
			and _painted_at(ground_layer, water_cell) == water_variant
			and _painted_at(walls_layer, brick_cell) == brick_variant
			and _painted_at(walls_layer, tree_cell) == tree_variant,
			"Registering and moving across painted cells should leave "
			+ "their variants painted.")

	# Destroying the brick structure erases only its (variant) tile and
	# reveals the painted ground, which stays as painted.
	_expect(board.damage_terrain(brick_cell, brick_data.max_hp)
			and board.get_structure(brick_cell) == null
			and board.get_terrain(brick_cell) == floor_data
			and walls_layer.get_cell_source_id(brick_cell) == -1
			and _painted_at(ground_layer, brick_cell)
					== floor_data.tile_atlas_coords,
			"Destroying a painted brick structure should erase its tile "
			+ "and reveal the painted ground.")

	# Changing a ground repaints its canonical tile from the resource.
	board.set_terrain(water_cell, grass_data)
	_expect(_painted_at(ground_layer, water_cell) == grass_data.tile_atlas_coords
			and ground_layer.get_cell_source_id(water_cell)
					== grass_data.tile_source_id,
			"Changing a ground should repaint the resource's tile.")

	# Setting a new ground over a tree removes the structure tile; the
	# ground tile already painted for it is left alone.
	board.set_terrain(tree_cell, grass_data)
	_expect(board.get_structure(tree_cell) == null
			and walls_layer.get_cell_source_id(tree_cell) == -1
			and _painted_at(ground_layer, tree_cell)
					== grass_data.tile_atlas_coords,
			"Setting a ground over a tree should remove only the structure.")

	# Replacing a structure paints the new resource's canonical tile and
	# keeps the ground beneath.
	board.set_terrain(wall_cell, tree_data)
	_expect(board.get_ground(wall_cell) == rubble_data
			and board.get_structure(wall_cell) == tree_data
			and walls_layer.get_cell_source_id(wall_cell)
					== tree_data.tile_source_id
			and _painted_at(walls_layer, wall_cell)
					== tree_data.tile_atlas_coords,
			"Replacing a structure should paint the new resource's tile "
			+ "over the kept ground.")

	level.free()
	universe.free()


func _test_level01() -> void:
	var wall_data: TerrainData = _load_terrain("wall.tres")
	var brick_data: TerrainData = _load_terrain("brick_wall.tres")
	var tree_data: TerrainData = _load_terrain("tree.tres")
	var level_scene: PackedScene = load(
			"res://scenes/levels/level_01.tscn") as PackedScene
	_expect(level_scene != null, "Level 01 should load.")
	if not level_scene or not (wall_data and brick_data and tree_data):
		return
	var level: Level = level_scene.instantiate() as Level
	add_child(level)
	await get_tree().process_frame
	level.ensure_references()
	var board: Board = level.board
	var ground_layer: TileMapLayer = level.get_node_or_null(
			"Ground") as TileMapLayer
	var walls_layer: TileMapLayer = level.get_node_or_null(
			"Walls") as TileMapLayer
	_expect(board != null and ground_layer != null and walls_layer != null
			and level.get_node_or_null("AboveAboveGround") == null,
			"Level 01 should have Ground and Walls layers and no "
			+ "AboveAboveGround layer.")
	if not (board and ground_layer and walls_layer):
		level.free()
		return
	var ground_before: Dictionary = _painted_snapshot(ground_layer)
	var walls_before: Dictionary = _painted_snapshot(walls_layer)
	var tree_cells: Array[Vector2i] = _cells_with_terrain_id(
			walls_layer, tree_data.id)
	var brick_cells: Array[Vector2i] = _cells_with_terrain_id(
			walls_layer, brick_data.id)
	var wall_cells: Array[Vector2i] = _cells_with_terrain_id(
			walls_layer, wall_data.id)
	_expect(not tree_cells.is_empty() and not brick_cells.is_empty()
			and not wall_cells.is_empty(),
			"Precondition: level 01 should paint tree, brick wall and wall "
			+ "tiles on its Walls layer.")

	level.load_elements()
	for cell: Vector2i in tree_cells:
		_expect(board.get_structure(cell) == tree_data
				and board.get_terrain(cell) == tree_data
				and board.get_ground(cell) != null
				and board.is_tile_blocked(cell) and board.blocks_sight(cell),
				("A level 01 tree at %s should be a structure over a ground, "
				+ "solid and sight-blocking.") % cell)
	for cell: Vector2i in brick_cells:
		_expect(board.get_structure(cell) == brick_data
				and board.get_terrain(cell) == brick_data
				and board.get_ground(cell) != null
				and board.is_tile_blocked(cell) and board.blocks_sight(cell),
				("A level 01 brick wall at %s should be a structure over a "
				+ "ground, solid and sight-blocking.") % cell)
	for cell: Vector2i in wall_cells:
		_expect(board.get_structure(cell) == wall_data
				and board.get_terrain(cell) == wall_data
				and board.get_ground(cell) != null,
				("A level 01 wall at %s should be a structure over a ground."
				% cell))
	_expect(_painted_snapshot(ground_layer) == ground_before
			and _painted_snapshot(walls_layer) == walls_before,
			"Loading level 01 should leave every painted ground and "
			+ "structure tile exactly as authored.")
	level.free()


## A painted variant of [param terrain]: [param preferred] when that tile
## carries the terrain's id in the tileset, else the resource's own tile.
func _variant_coords(terrain: TerrainData, preferred: Vector2i) -> Vector2i:
	var tile_set: TileSet = load(
			"res://resources/tilesets/terrain.tres") as TileSet
	var source: TileSetAtlasSource = tile_set.get_source(terrain.tile_source_id) \
			as TileSetAtlasSource
	if source:
		var tile_data: TileData = source.get_tile_data(preferred, 0)
		if tile_data and StringName(
				str(tile_data.get_custom_data("terrain_id"))) == terrain.id:
			return preferred
	return terrain.tile_atlas_coords


func _painted_at(layer: TileMapLayer, cell: Vector2i) -> Vector2i:
	return layer.get_cell_atlas_coords(cell)


func _painted_snapshot(layer: TileMapLayer) -> Dictionary:
	var snapshot: Dictionary = {}
	for cell: Vector2i in layer.get_used_cells():
		snapshot[cell] = [
			layer.get_cell_source_id(cell),
			layer.get_cell_atlas_coords(cell),
			layer.get_cell_alternative_tile(cell),
		]
	return snapshot


func _cells_with_terrain_id(layer: TileMapLayer,
		terrain_id: StringName) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for cell: Vector2i in layer.get_used_cells():
		var tile_data: TileData = layer.get_cell_tile_data(cell)
		if tile_data and StringName(
				str(tile_data.get_custom_data("terrain_id"))) == terrain_id:
			result.append(cell)
	return result


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
