extends Node

## Breakable trees (phase 5a): trees take typed damage through the
## structure system with wood's material scaling, keep their painted
## variant column through both damage stages (chopped, or scorched by
## fire), kind switches, pre-damaged authoring and destruction, and
## leave a walkable stump (charred when fire destroys them) painted on
## the Underfoot layer below entities, items and volatiles. Brick
## walls resolve exactly as before. Expectations derive from the
## authored tree/stump/material resources and painted tiles.

var failures: PackedStringArray = []
var _universe: Universe = null
var _level: Level = null
var _board: Board = null
var _ground_layer: TileMapLayer = null
var _underfoot_layer: TileMapLayer = null
var _walls_layer: TileMapLayer = null
var _volatiles_node: Node2D = null
var _items_node: Node2D = null
var _entities_node: Node2D = null
var _tile_set: TileSet = null
var _tree_data: TerrainData = null
var _stump_data: TerrainData = null
var _charred_data: TerrainData = null
var _grass_data: TerrainData = null
var _floor_data: TerrainData = null
var _brick_data: TerrainData = null

const VARIANT_COUNT: int = 9
const SLASH_ROW: int = 0
const FIRE_ROW: int = 2
const SWITCH_CELL: Vector2i = Vector2i(4, 4)
const SEEDED_CHOPPED_CELL: Vector2i = Vector2i(5, 8)
const SEEDED_SCORCHED_CELL: Vector2i = Vector2i(3, 10)
const BRICK_CELL: Vector2i = Vector2i(0, 12)
const AUTHORED_STUMP_CELL: Vector2i = Vector2i(6, 14)


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	await _test_trees()
	if failures.is_empty():
		print("Tree damage tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _load_terrain(filename: String) -> TerrainData:
	return load("res://resources/terrain/" + filename) as TerrainData


func _test_trees() -> void:
	_tile_set = load("res://resources/tilesets/terrain.tres") as TileSet
	_tree_data = _load_terrain("tree.tres")
	_stump_data = _load_terrain("tree_stump.tres")
	_charred_data = _load_terrain("charred_stump.tres")
	_grass_data = _load_terrain("grass.tres")
	_floor_data = _load_terrain("dungeon_floor.tres")
	_brick_data = _load_terrain("brick_wall.tres")
	_expect(_tile_set != null and _tree_data != null and _stump_data != null
			and _charred_data != null and _grass_data != null
			and _floor_data != null and _brick_data != null,
			"Tree test content should load.")
	if not (_tile_set and _tree_data and _stump_data and _charred_data
			and _grass_data and _floor_data and _brick_data):
		return
	_test_authored_data()
	_setup_level()
	_test_seeded()
	_test_slash_variants()
	_test_fire_variants()
	_test_kind_switching()
	_test_material_scaling()
	_test_stump_traversal()
	_test_brick_unchanged()
	_test_rendering()

	_universe.free()
	_level.free()


func _test_authored_data() -> void:
	var wood: MaterialData = _tree_data.material
	_expect(_tree_data.is_structure and _tree_data.breakable
			and _tree_data.max_hp == 30
			and _tree_data.damage_stages.size() == 2
			and _tree_data.drops.is_empty()
			and _tree_data.column_from_painted_tile
			and _tree_data.broken_into == _stump_data
			and _tree_data.broken_into_by_kind.get(&"fire") == _charred_data,
			"The authored tree should be breakable with two stages, "
			+ "no drops, a stump and a charred stump for fire.")
	for stage: TerrainDamageStage in _tree_data.damage_stages:
		_expect(stage.column_from_painted_tile
				and stage.kind_tiles.has(&"fire")
				and stage.kind_tiles[&"fire"].y != stage.tile_atlas_coords.y,
				"Each tree stage should keep the painted column and "
				+ "author a distinct fire tile.")
	_expect(wood != null
			and int(wood.damage_modifiers.get(&"fire", 0)) == -100
			and int(wood.damage_modifiers.get(&"slash", 0)) == -50
			and int(wood.damage_modifiers.get(&"bludgeon", 0)) == 50
			and int(wood.damage_modifiers.get(&"pierce", 0)) == 50,
			"Wood should author fire -100, slash -50, bludgeon and "
			+ "pierce +50.")
	for stump: TerrainData in [_stump_data, _charred_data]:
		_expect(stump.is_structure and stump.walkable
				and not stump.blocks_sight and not stump.breakable
				and stump.column_from_painted_tile,
				("%s should be a walkable, sight-open, unbreakable "
				+ "structure keeping the painted column.") % stump.id)
	var damaged_source: TileSetAtlasSource = (
			_tile_set.get_source(_stump_data.tile_source_id)
			as TileSetAtlasSource)
	_expect(damaged_source != null
			and String(damaged_source.texture.resource_path)
					.ends_with("trees_damaged.png")
			and damaged_source.texture_region_size == Vector2i(64, 64)
			and damaged_source.has_tile(_charred_data.tile_atlas_coords),
			"The stumps should draw from the derived damaged sheet "
			+ "as a tileset source.")


func _setup_level() -> void:
	_level = Level.new()
	_board = Board.new()
	_board.name = "Board"
	_level.add_child(_board)
	_level.board = _board
	_ground_layer = _make_layer("Ground")
	_underfoot_layer = _make_layer("Underfoot")
	_volatiles_node = Node2D.new()
	_volatiles_node.name = "Volatiles"
	_level.add_child(_volatiles_node)
	_items_node = Node2D.new()
	_items_node.name = "Items"
	_level.add_child(_items_node)
	_walls_layer = _make_layer("Walls")
	_entities_node = Node2D.new()
	_entities_node.name = "Entities"
	_level.add_child(_entities_node)

	# The trace origin west of the slash stumps: open grass.
	_ground_layer.set_cell(Vector2i(-1, SLASH_ROW),
			_grass_data.tile_source_id, _grass_data.tile_atlas_coords)
	for variant: int in range(VARIANT_COUNT):
		_paint_tree(Vector2i(variant, SLASH_ROW), variant)
		_paint_tree(Vector2i(variant, FIRE_ROW), variant)
	_paint_tree(SWITCH_CELL, SWITCH_CELL.x)
	for index: int in range(4):
		_paint_tree(Vector2i(index, 6), index)
	var chopped_stage: TerrainDamageStage = _tree_data.damage_stages[1]
	_ground_layer.set_cell(SEEDED_CHOPPED_CELL,
			_grass_data.tile_source_id, _grass_data.tile_atlas_coords)
	_walls_layer.set_cell(SEEDED_CHOPPED_CELL, chopped_stage.tile_source_id,
			Vector2i(SEEDED_CHOPPED_CELL.x, chopped_stage.tile_atlas_coords.y))
	var scorched_stage: TerrainDamageStage = _tree_data.damage_stages[0]
	_ground_layer.set_cell(SEEDED_SCORCHED_CELL,
			_grass_data.tile_source_id, _grass_data.tile_atlas_coords)
	_walls_layer.set_cell(SEEDED_SCORCHED_CELL, scorched_stage.tile_source_id,
			Vector2i(SEEDED_SCORCHED_CELL.x,
					scorched_stage.kind_tiles[&"fire"].y))
	_ground_layer.set_cell(BRICK_CELL, _floor_data.tile_source_id,
			_floor_data.tile_atlas_coords)
	_walls_layer.set_cell(BRICK_CELL, _brick_data.tile_source_id,
			_brick_data.tile_atlas_coords)
	# An authored stump, painted directly on Underfoot in variant 6.
	_ground_layer.set_cell(AUTHORED_STUMP_CELL,
			_grass_data.tile_source_id, _grass_data.tile_atlas_coords)
	_underfoot_layer.set_cell(AUTHORED_STUMP_CELL,
			_stump_data.tile_source_id,
			Vector2i(AUTHORED_STUMP_CELL.x, _stump_data.tile_atlas_coords.y))

	_universe = Universe.new()
	_level.setup(_universe)


func _make_layer(layer_name: String) -> TileMapLayer:
	var layer: TileMapLayer = TileMapLayer.new()
	layer.name = layer_name
	layer.tile_set = _tile_set
	_level.add_child(layer)
	return layer


func _paint_tree(cell: Vector2i, variant: int) -> void:
	_ground_layer.set_cell(cell, _grass_data.tile_source_id,
			_grass_data.tile_atlas_coords)
	_walls_layer.set_cell(cell, _tree_data.tile_source_id,
			Vector2i(variant, _tree_data.tile_atlas_coords.y))


func _test_seeded() -> void:
	var chopped_stage: TerrainDamageStage = _tree_data.damage_stages[1]
	_expect(_board.get_structure(SEEDED_CHOPPED_CELL) == _tree_data
			and _board.get_damage_stage(SEEDED_CHOPPED_CELL) == 2
			and _board.get_terrain_damage(SEEDED_CHOPPED_CELL)
					== _board.stage_damage_threshold(_tree_data, 2)
			and _resolved_coords(SEEDED_CHOPPED_CELL)
					== Vector2i(SEEDED_CHOPPED_CELL.x,
							chopped_stage.tile_atlas_coords.y),
			"A variant-5 tree painted with the stage-2 tile should "
			+ "load pre-damaged at stage 2 in its own column.")
	var scorched_stage: TerrainDamageStage = _tree_data.damage_stages[0]
	_expect(_board.get_structure(SEEDED_SCORCHED_CELL) == _tree_data
			and _board.get_damage_stage(SEEDED_SCORCHED_CELL) == 1
			and _board.get_terrain_damage(SEEDED_SCORCHED_CELL)
					== _board.stage_damage_threshold(_tree_data, 1)
			and _board.get_last_damage_kind(SEEDED_SCORCHED_CELL) == &"fire"
			and _resolved_coords(SEEDED_SCORCHED_CELL)
					== Vector2i(SEEDED_SCORCHED_CELL.x,
							scorched_stage.kind_tiles[&"fire"].y),
			"A variant-3 tree painted with the scorched stage-1 tile "
			+ "should load pre-damaged by fire in its own column.")
	_expect(_board.get_structure(AUTHORED_STUMP_CELL) == _stump_data
			and _resolved_coords(AUTHORED_STUMP_CELL)
					== Vector2i(AUTHORED_STUMP_CELL.x,
							_stump_data.tile_atlas_coords.y)
			and _painted_source(_underfoot_layer, AUTHORED_STUMP_CELL)
					== _stump_data.tile_source_id
			and _painted_source(_walls_layer, AUTHORED_STUMP_CELL) == -1,
			"An authored variant-6 stump should load on Underfoot "
			+ "in its own column, over its ground.")


func _test_slash_variants() -> void:
	for variant: int in range(VARIANT_COUNT):
		var cell: Vector2i = Vector2i(variant, SLASH_ROW)
		_expect(_resolved_coords(cell)
				== Vector2i(variant, _tree_data.tile_atlas_coords.y),
				"Variant %d should start in its painted column." % variant)
		_destroy_variant(cell, variant, &"slash", 8, _stump_data)


func _test_fire_variants() -> void:
	for variant: int in range(VARIANT_COUNT):
		var cell: Vector2i = Vector2i(variant, FIRE_ROW)
		_destroy_variant(cell, variant, &"fire", 6, _charred_data)


## Three hits of [param kind] at [param amount] walk one variant
## through both stages and into [param remains], asserting the
## painted column survives every transition (amounts are chosen
## against the authored wood modifiers to land one stage per hit).
func _destroy_variant(cell: Vector2i, variant: int, kind: StringName,
		amount: int, remains: TerrainData) -> void:
	for stage_index: int in range(_tree_data.damage_stages.size()):
		var stage: TerrainDamageStage = (
				_tree_data.damage_stages[stage_index])
		_board.damage_terrain_typed(cell, amount, kind)
		var expected_row: int = stage.tile_atlas_coords.y
		if stage.kind_tiles.has(kind):
			expected_row = stage.kind_tiles[kind].y
		_expect(_board.get_damage_stage(cell) == stage_index + 1
				and _resolved_coords(cell) == Vector2i(variant, expected_row)
				and _resolved_source(cell) == stage.tile_source_id
				and _painted_coords(_walls_layer, cell)
						== Vector2i(variant, expected_row),
				("Variant %d should show stage %d (%s) in its own "
				+ "column.") % [variant, stage_index + 1, kind])
	_board.damage_terrain_typed(cell, amount, kind)
	_expect(_board.get_structure(cell) == remains
			and _resolved_coords(cell)
					== Vector2i(variant, remains.tile_atlas_coords.y)
			and _resolved_source(cell) == remains.tile_source_id
			and _painted_source(_underfoot_layer, cell)
					== remains.tile_source_id
			and _painted_coords(_underfoot_layer, cell)
					== Vector2i(variant, remains.tile_atlas_coords.y)
			and _painted_source(_walls_layer, cell) == -1,
			("Variant %d destroyed by %s should leave its remains in "
			+ "its own column on Underfoot.") % [variant, kind])


func _test_kind_switching() -> void:
	var variant: int = SWITCH_CELL.x
	var first_stage: TerrainDamageStage = _tree_data.damage_stages[0]
	_board.damage_terrain_typed(SWITCH_CELL, 8, &"slash")
	_expect(_board.get_damage_stage(SWITCH_CELL) == 1
			and _resolved_coords(SWITCH_CELL)
					== Vector2i(variant, first_stage.tile_atlas_coords.y),
			"The switch cell should chop at stage 1 first.")
	_board.damage_terrain_typed(SWITCH_CELL, 2, &"fire")
	_expect(_board.get_damage_stage(SWITCH_CELL) == 1
			and _resolved_coords(SWITCH_CELL)
					== Vector2i(variant, first_stage.kind_tiles[&"fire"].y)
			and _painted_coords(_walls_layer, SWITCH_CELL)
					== Vector2i(variant, first_stage.kind_tiles[&"fire"].y),
			"Kind switching to fire should reshow the same stage "
			+ "scorched, same column.")
	_board.damage_terrain_typed(SWITCH_CELL, 1, &"slash")
	_expect(_board.get_damage_stage(SWITCH_CELL) == 1
			and _resolved_coords(SWITCH_CELL)
					== Vector2i(variant, first_stage.tile_atlas_coords.y)
			and _painted_coords(_walls_layer, SWITCH_CELL)
					== Vector2i(variant, first_stage.tile_atlas_coords.y),
			"Kind switching back to slash should reshow it chopped, "
			+ "same column.")


func _test_material_scaling() -> void:
	var kinds: Array[StringName] = [&"slash", &"bludgeon", &"pierce", &"fire"]
	for index: int in range(kinds.size()):
		var kind: StringName = kinds[index]
		var cell: Vector2i = Vector2i(index, 6)
		var modifier: int = int(
				_tree_data.material.damage_modifiers.get(kind, 0))
		var expected: int = maxi(
				1, roundi(10.0 * float(100 - modifier) / 100.0))
		_board.damage_terrain_typed(cell, 10, kind)
		_expect(_board.get_terrain_damage(cell) == expected,
				"10 %s against wood (%d) should deal %d."
				% [kind, modifier, expected])


func _test_stump_traversal() -> void:
	var stump_cell: Vector2i = Vector2i(0, SLASH_ROW)
	_expect(_board.get_structure(stump_cell) == _stump_data
			and not _board.is_tile_blocked(stump_cell)
			and not _board.blocks_sight(stump_cell)
			and not _board.is_projectile_solid(stump_cell),
			"A stump should be walkable, sight-open and projectile-open.")
	var mover: Entity = Entity.new()
	_expect(_board.can_occupy(mover, stump_cell, Helper.MoveMode.WALK),
			"An entity should be able to stand on a stump cell.")
	_board.set_terrain(Vector2i(3, SLASH_ROW), _brick_data)
	var trace: Dictionary = _board.trace_projectile(
			Vector2i(-1, SLASH_ROW), Vector2i.RIGHT, 6, mover)
	var path: Array = trace.get("path", [])
	_expect(path.has(Vector2i(0, SLASH_ROW))
			and path.has(Vector2i(1, SLASH_ROW))
			and path.has(Vector2i(2, SLASH_ROW))
			and trace.get("blocked", Vector2i.ZERO)
					== Vector2i(3, SLASH_ROW),
			"A projectile should pass over stumps and stop at the "
			+ "brick wall behind them.")
	mover.free()


func _test_brick_unchanged() -> void:
	var first_stage: TerrainDamageStage = _brick_data.damage_stages[0]
	_board.damage_terrain_typed(BRICK_CELL, 10, &"slash")
	_board.damage_terrain_typed(BRICK_CELL, 10, &"slash")
	_expect(_board.get_damage_stage(BRICK_CELL) == 1
			and _resolved_coords(BRICK_CELL) == first_stage.tile_atlas_coords
			and _resolved_source(BRICK_CELL) == first_stage.tile_source_id
			and _painted_coords(_walls_layer, BRICK_CELL)
					== first_stage.tile_atlas_coords,
			"A brick wall should resolve its exact authored stage "
			+ "tile as before.")


func _test_rendering() -> void:
	_expect(_underfoot_layer.get_index() < _volatiles_node.get_index()
			and _underfoot_layer.get_index() < _items_node.get_index()
			and _underfoot_layer.get_index() < _walls_layer.get_index()
			and _underfoot_layer.get_index() < _entities_node.get_index(),
			"The Underfoot layer should sit below volatiles, items, "
			+ "walls and entities.")
	var texture: Texture2D = load(
			"res://assets/tiles/trees_damaged.png") as Texture2D
	var image: Image = texture.get_image() if texture else null
	_expect(image != null and image.get_size() == Vector2i(576, 448)
			and image.get_pixelv(Vector2i(
					32, _stump_data.tile_atlas_coords.y * 64 + 2)).a == 0.0
			and image.get_pixelv(Vector2i(
					32, _stump_data.tile_atlas_coords.y * 64 + 60)).a > 0.0,
			"The derived sheet should be nine columns by seven rows "
			+ "with transparent space above each stump trunk.")
	var level_scene: PackedScene = load(
			"res://scenes/levels/level_01.tscn") as PackedScene
	_expect(level_scene != null, "Level 01 should load for layer order.")
	if level_scene:
		var instance: Node = level_scene.instantiate()
		var underfoot: Node = instance.get_node_or_null("Underfoot")
		var fog: Node = instance.get_node_or_null("FogOfWar")
		var entities: Node = instance.get_node_or_null("Entities")
		_expect(underfoot != null and fog != null and entities != null
				and underfoot.get_index() < fog.get_index()
				and underfoot.get_index() < entities.get_index(),
				"In level_01 the Underfoot layer should sit below "
				+ "fog and entities, so stumps follow terrain fog.")
		instance.free()


func _resolved_coords(cell: Vector2i) -> Vector2i:
	return _board.resolve_structure_tile(cell).get(
			"atlas_coords", Vector2i(-1, -1)) as Vector2i


func _resolved_source(cell: Vector2i) -> int:
	return int(_board.resolve_structure_tile(cell).get("source_id", -1))


func _painted_coords(layer: TileMapLayer, cell: Vector2i) -> Vector2i:
	return layer.get_cell_atlas_coords(cell)


func _painted_source(layer: TileMapLayer, cell: Vector2i) -> int:
	return layer.get_cell_source_id(cell)


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
