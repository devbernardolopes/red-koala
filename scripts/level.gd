class_name Level
extends Node2D

@export var party_members: Array[Entity] = []
@export var starting_player: Entity = null
## The [LevelData] this level was instantiated from, assigned by the
## universe on creation. Null for levels built by hand (tests).
var data: LevelData = null

var board: Board = null
var fog_of_war: FogOfWar = null
var board_debug_overlay: Node2D = null
var decals_node: Node2D = null
var volatiles_node: Node2D = null
var goals_node: Node2D = null
var items_node: Node2D = null
var projectiles_node: Node2D = null
var crates_node: Node2D = null
var entities_node: Node2D = null
var walls_node: TileMapLayer = null
## Walkable structures (stumps) paint here, under entities, items and
## volatiles; everything in the tree after this node draws above them.
var underfoot_node: TileMapLayer = null
## Editor-only marker layer: painted cells are unphasable (see
## [method Board.resolve_move_mode]). Visible while editing, hidden in
## game, and never part of terrain loading, repainting or bounds.
var unphasable_node: TileMapLayer = null
## Editor-only marker layer: painted cells are hard-blocked for every
## mover and mode (see [method Board.is_tile_blocked]), meant for
## map-border seals rather than in-world features. Visible while
## editing, hidden in game, and never part of terrain loading,
## repainting or bounds. Levels without this layer simply load no
## hard blocks.
var hard_blocked_node: TileMapLayer = null
var _elements_loaded: bool = false
var _loading_terrain: bool = false


static func of(node: Node) -> Level:
	var current: Node = node
	while is_instance_valid(current):
		if current is Level:
			return current as Level
		current = current.get_parent()
	return null


func _ready() -> void:
	ensure_references()


func ensure_references() -> void:
	board = get_node_or_null("Board") as Board
	fog_of_war = get_node_or_null("FogOfWar") as FogOfWar
	if board:
		board_debug_overlay = board.get_node_or_null("BoardDebugOverlay") as Node2D
	decals_node = get_node_or_null("Decals") as Node2D
	volatiles_node = get_node_or_null("Volatiles") as Node2D
	goals_node = get_node_or_null("Goals") as Node2D
	items_node = get_node_or_null("Items") as Node2D
	projectiles_node = get_node_or_null("Projectiles") as Node2D
	crates_node = get_node_or_null("Crates") as Node2D
	entities_node = get_node_or_null("Entities") as Node2D
	walls_node = get_node_or_null("Walls") as TileMapLayer
	underfoot_node = get_node_or_null("Underfoot") as TileMapLayer
	unphasable_node = get_node_or_null("Unphasable") as TileMapLayer
	if unphasable_node and not Engine.is_editor_hint():
		unphasable_node.visible = false
	hard_blocked_node = get_node_or_null("HardBlocked") as TileMapLayer
	if hard_blocked_node and not Engine.is_editor_hint():
		hard_blocked_node.visible = false


## Lazily creates the node wand projectiles fly under. As a child of the
## level it is hidden and freed together with the level.
func get_projectiles_node() -> Node2D:
	if is_instance_valid(projectiles_node):
		return projectiles_node
	projectiles_node = get_node_or_null("Projectiles") as Node2D
	if not projectiles_node:
		projectiles_node = Node2D.new()
		projectiles_node.name = "Projectiles"
		projectiles_node.z_index = 1
		add_child(projectiles_node)
	return projectiles_node


## Lazily creates the node volatiles live under, mirroring
## [method get_projectiles_node]. A created node is inserted after the
## Decals/Goals nodes so ground volatiles draw above terrain and
## decals and below items without depending on draw order inside it.
func get_volatiles_node() -> Node2D:
	if is_instance_valid(volatiles_node):
		return volatiles_node
	volatiles_node = get_node_or_null("Volatiles") as Node2D
	if volatiles_node:
		return volatiles_node
	volatiles_node = Node2D.new()
	volatiles_node.name = "Volatiles"
	add_child(volatiles_node)
	var insert_after: Node = get_node_or_null("Goals") as Node
	if not insert_after:
		insert_after = get_node_or_null("Decals") as Node
	if insert_after:
		move_child(volatiles_node, insert_after.get_index() + 1)
	return volatiles_node


## Whether a teleporter may land on [param cell]: either the Ground layer
## or the purely visual AboveGround layer has a tile there.
func has_floor_tile(cell: Vector2i) -> bool:
	for layer_name: String in ["Ground", "AboveGround"]:
		var layer: TileMapLayer = get_node_or_null(layer_name) as TileMapLayer
		if layer and layer.get_cell_source_id(cell) != -1:
			return true
	return false


func get_actors() -> Array[Entity]:
	var result: Array[Entity] = []
	if not entities_node:
		entities_node = get_node_or_null("Entities") as Node2D
	if not entities_node:
		return result
	for child: Node in entities_node.get_children():
		if child is Entity and not (child as Entity).is_dead:
			result.append(child as Entity)
	return result


func setup(universe: Universe) -> void:
	ensure_references()
	if not board:
		push_warning("Level %s has no Board." % name)
		return
	if universe.environment_system:
		universe.environment_system.connect_board(board)
	if universe.volatile_system:
		universe.volatile_system.connect_board(board)
	if not board.element_registered.is_connected(universe._on_element_registered):
		board.element_registered.connect(universe._on_element_registered)
	if not board.element_moved.is_connected(universe._on_element_moved):
		board.element_moved.connect(universe._on_element_moved)
	if not board.terrain_changed.is_connected(_on_board_terrain_changed):
		board.terrain_changed.connect(_on_board_terrain_changed)
	if not board.terrain_destroyed.is_connected(_on_board_terrain_destroyed):
		board.terrain_destroyed.connect(_on_board_terrain_destroyed)
	if not _elements_loaded:
		load_elements()
	if fog_of_war:
		fog_of_war.setup(self)
		fog_of_war.visible = true
		fog_of_war.refresh()
	if universe.turn_manager and universe.turn_manager.actions:
		universe.turn_manager.register_level_actors(self)


func load_elements() -> void:
	if not board:
		board = get_node_or_null("Board") as Board
	if not board:
		push_warning("Level %s has no Board." % name)
		return
	load_terrain()
	for child: Node in find_children("*"):
		if child.is_queued_for_deletion():
			continue
		if child.is_in_group(&"Elements"):
			if child is Base:
				board.register(child as Base)
			if child is Goal and not (child as Goal).walkable:
				push_warning("%s isn't walkable!" % child.name)
			if child is TeleportPad and not (child as TeleportPad).destination:
				push_warning("%s has no destination!" % child.name)
			if child is Item:
				var item: Item = child as Item
				if not item.data:
					push_warning("%s has no data!" % child.name)
				else:
					if not (item.data as ItemData).material:
						push_warning("%s has no material!" % child.name)
					if (item.data is ArmorData or item.data is WeaponData):
						if not item.data.equipped_on and item.data.ranged == false:
							push_warning("%s has no equipped_on!" % child.name)
						if not item.data.equipped_on and item.data.ranged == true and item.data.requires_weapon == false:
							push_warning("%s has no equipped_on!" % child.name)
						if not item.data.category:
							push_warning("%s has no category!" % child.name)
					if item.data is WeaponData:
						if not (item.data as WeaponData).damage_type:
							push_warning("%s has no damage_type!" % child.name)
	_validate_stairs()
	for entity: Entity in board.get_entities():
		# Compatibility path: items authored directly into a scene's
		# inventory still equip, exactly as before loadouts existed. The
		# snapshot is the pre-loadout inventory, so freshly materialized
		# entries are never re-processed here (equipping an already
		# equipped item would unequip it).
		var legacy_items: Array[Item] = entity.inventory.duplicate()
		for item: Item in legacy_items:
			if is_instance_valid(item.get_parent()):
				item.get_parent().remove_child(item)
			board.unregister(item)
			entity.equip(item)
		entity.materialize_loadout()
	_elements_loaded = true


func load_terrain() -> void:
	if not board:
		return
	ensure_references()
	_loading_terrain = true
	var ground: TileMapLayer = get_node_or_null("Ground") as TileMapLayer
	# AboveGround stays purely cosmetic decoration with no board data.
	# Structures are read from the Walls layer (and the Underfoot layer
	# for walkable ones, which loads last-but-one so Walls wins a
	# doubly-painted cell), grounds from Ground; a structure keeps the
	# ground painted beneath it.
	var structure_cells: Dictionary[Vector2i, bool] = {}
	for layer: TileMapLayer in [ground, underfoot_node, walls_node]:
		if not layer or not layer.tile_set:
			continue
		if layer.tile_set.get_custom_data_layer_by_name("terrain_id") == -1:
			continue
		for cell: Vector2i in layer.get_used_cells():
			var tile_data: TileData = layer.get_cell_tile_data(cell)
			if not tile_data:
				push_warning("Terrain tile at %s has no TileData." % cell)
				continue
			var terrain_id: StringName = StringName(
					str(tile_data.get_custom_data("terrain_id")))
			if terrain_id == &"":
				push_warning(
						"Terrain tile at %s has no terrain_id custom data." % cell)
				continue
			var terrain: TerrainData = Terrains.get_by_id(terrain_id)
			if terrain:
				board.set_terrain(cell, terrain)
				if terrain.is_structure:
					structure_cells[cell] = true
	for cell: Vector2i in structure_cells.keys():
		if not board.get_ground(cell):
			push_warning(
					"Structure %s at %s in level %s has no ground under it."
					% [board.get_structure(cell).id, cell, name])
	# Unphasable marks are read separately from the marker layer, which
	# otherwise stays out of terrain loading, repainting and bounds.
	if unphasable_node:
		for cell: Vector2i in unphasable_node.get_used_cells():
			board.set_unphasable(cell, true)
	# Hard-block marks likewise, from their own marker layer. A cell
	# painted as both stays hard-blocked: the board checks that first.
	if hard_blocked_node:
		for cell: Vector2i in hard_blocked_node.get_used_cells():
			board.set_hard_blocked(cell, true)
	_seed_staged_structures(structure_cells)
	_loading_terrain = false
	sync_terrain_view()


## Repaints every painted terrain cell from the board, without clearing
## either layer: a cell whose painted tile already matches the board keeps
## its authored variant (see [_paint_terrain_cell]).
func sync_terrain_view() -> void:
	if not board:
		return
	ensure_references()
	var ground: TileMapLayer = get_node_or_null("Ground") as TileMapLayer
	var cells: Dictionary[Vector2i, bool] = {}
	if ground:
		for cell: Vector2i in ground.get_used_cells():
			cells[cell] = true
	if walls_node:
		for cell: Vector2i in walls_node.get_used_cells():
			cells[cell] = true
	if underfoot_node:
		for cell: Vector2i in underfoot_node.get_used_cells():
			cells[cell] = true
	for cell: Vector2i in cells:
		_sync_terrain_view_cell(cell)


## The layer a structure paints on: walkable structures (stumps) on
## the Underfoot layer, below entities/items/volatiles; everything
## else on Walls, above them. Falls back to whichever layer exists in
## fixtures that only build one of the two.
func _structure_layer_for(terrain: TerrainData) -> TileMapLayer:
	if terrain and terrain.walkable and underfoot_node:
		return underfoot_node
	if walls_node:
		return walls_node
	return underfoot_node


## The [source_id, atlas_coords] painted for [param cell]'s structure
## on its expected layer (the other structure layer as a fallback), or
## [-1, ZERO] when nothing is painted there.
func _painted_structure_tile(cell: Vector2i,
		terrain: TerrainData) -> Array:
	var preferred: TileMapLayer = _structure_layer_for(terrain)
	var fallback: TileMapLayer = (
			walls_node if preferred == underfoot_node else underfoot_node)
	for layer: TileMapLayer in [preferred, fallback]:
		if layer and layer.get_cell_source_id(cell) != -1:
			return [layer.get_cell_source_id(cell),
					layer.get_cell_atlas_coords(cell)]
	return [-1, Vector2i.ZERO]


## Records each structure cell's painted variant column on the board
## and pre-damages structures whose painted tile is a damage-stage
## tile, to that stage's threshold, so cracked walls and pre-damaged
## trees can be authored. A stage that takes its column from the
## painted tile matches by source and row only (any variant column,
## generic or kind tile), and a kind-tile match also seeds the kind.
func _seed_staged_structures(structure_cells: Dictionary) -> void:
	if not walls_node and not underfoot_node:
		return
	for cell_value: Variant in structure_cells.keys():
		var cell: Vector2i = cell_value as Vector2i
		var terrain: TerrainData = board.get_structure(cell)
		if not terrain:
			continue
		var painted: Array = _painted_structure_tile(cell, terrain)
		var painted_source: int = int(painted[0])
		var painted_coords: Vector2i = painted[1] as Vector2i
		if painted_source == -1:
			continue
		board.set_structure_variant_column(cell, painted_coords.x)
		if terrain.damage_stages.is_empty():
			continue
		for stage_index: int in range(terrain.damage_stages.size()):
			var stage: TerrainDamageStage = terrain.damage_stages[stage_index]
			var stage_source: int = stage.tile_source_id
			if stage_source < 0:
				stage_source = terrain.tile_source_id
			if painted_source != stage_source:
				continue
			var candidates: Array = [[&"", stage.tile_atlas_coords]]
			for kind_id: StringName in stage.kind_tiles.keys():
				candidates.append([kind_id, stage.kind_tiles[kind_id]])
			var matched_kind: StringName = &""
			var matched: bool = false
			for candidate: Array in candidates:
				var tile_coords: Vector2i = candidate[1] as Vector2i
				var matches: bool = (
						painted_coords.y == tile_coords.y
						if stage.column_from_painted_tile
						else painted_coords == tile_coords)
				if matches:
					matched = true
					matched_kind = candidate[0] as StringName
					break
			if matched:
				board.seed_terrain_damage(cell,
						board.stage_damage_threshold(terrain, stage_index + 1),
						matched_kind)
				break


## Repaints [param cell] on the terrain layers: grounds on Ground,
## structures on their layer (see [_structure_layer_for]) in their
## current damage-stage tile, erased from the other structure layer —
## a destroyed tree's tile leaves Walls as its stump appears on
## Underfoot, and vice versa.
func _sync_terrain_view_cell(cell: Vector2i) -> void:
	ensure_references()
	var ground: TileMapLayer = get_node_or_null("Ground") as TileMapLayer
	_paint_terrain_cell(ground, board.get_ground(cell), cell)
	var structure: TerrainData = board.get_structure(cell)
	var structure_layer: TileMapLayer = _structure_layer_for(structure)
	var other_layer: TileMapLayer = (
			walls_node if structure_layer == underfoot_node
			else underfoot_node)
	if structure:
		var resolved: Dictionary = board.resolve_structure_tile(cell)
		if bool(resolved.get("keep_variant", false)):
			_paint_terrain_cell(structure_layer, structure, cell)
		else:
			_paint_terrain_cell(structure_layer, structure, cell,
					int(resolved.get("source_id", -1)),
					resolved.get("atlas_coords", Vector2i.ZERO))
	else:
		_paint_terrain_cell(walls_node, null, cell)
	_paint_terrain_cell(other_layer, null, cell)


## Paints [param terrain] on [param layer] at [param cell] (the tile at
## [param paint_source_id]/[param paint_atlas_coords] when given, else
## the resource's own tile). A painted tile whose terrain_id already
## matches [param terrain] is left alone, keeping authored variants —
## unless an explicit paint tile is given and the painted tile is not
## already it (a damage stage repaint). Erases the cell when there is
## no terrain (or no tile to draw).
func _paint_terrain_cell(layer: TileMapLayer, terrain: TerrainData,
		cell: Vector2i, paint_source_id: int = -1,
		paint_atlas_coords: Vector2i = Vector2i.ZERO) -> void:
	if not layer or not layer.tile_set:
		return
	if terrain:
		var tile_data: TileData = layer.get_cell_tile_data(cell)
		if (tile_data and terrain.id != &""
				and StringName(str(tile_data.get_custom_data("terrain_id")))
						== terrain.id):
			if paint_source_id < 0:
				return
			if (layer.get_cell_source_id(cell) == paint_source_id
					and layer.get_cell_atlas_coords(cell) == paint_atlas_coords):
				return
		var source_id: int = terrain.tile_source_id
		var atlas_coords: Vector2i = terrain.tile_atlas_coords
		if paint_source_id >= 0:
			source_id = paint_source_id
			atlas_coords = paint_atlas_coords
		if source_id >= 0:
			layer.set_cell(cell, source_id, atlas_coords)
			return
		if terrain.id != &"":
			push_warning("Terrain %s has no tile to draw." % terrain.id)
	layer.erase_cell(cell)


func _on_board_terrain_changed(cell: Vector2i) -> void:
	if not board or _loading_terrain:
		return
	_sync_terrain_view_cell(cell)


## Turns a destroyed terrain's authored drops into ground items on its
## cell, merging stacks with matching ground items already there.
## Runs for every damage source, since [Board] emits it centrally.
func _on_board_terrain_destroyed(cell: Vector2i, terrain: TerrainData) -> void:
	if not terrain or terrain.drops.is_empty() or not board:
		return
	ensure_references()
	if not items_node:
		return
	for entry: LoadoutEntry in terrain.drops:
		if not entry:
			continue
		for item: Item in LoadoutItems.instantiate_entry(
				entry, Dice.rng, terrain.name):
			_place_drop(item, cell)


func _place_drop(item: Item, cell: Vector2i) -> void:
	for element: Base in board.get_elements_at(cell):
		if element is Item and (element as Item).is_same_stack_as(item):
			(element as Item).quantity += item.quantity
			item.free()
			return
	items_node.add_child(item)
	board.place(item, cell)


func find_stairs(stairs_id: StringName) -> Stairs:
	for child: Node in find_children("*"):
		if child is Stairs and (child as Stairs).stairs_id == stairs_id:
			return child as Stairs
	return null


func _validate_stairs() -> void:
	var stairs_ids: Dictionary[StringName, Stairs] = {}
	var stairs_nodes: Array[Stairs] = []
	for child: Node in find_children("*"):
		if not child is Stairs:
			continue
		var stairs: Stairs = child as Stairs
		stairs_nodes.append(stairs)
		if stairs.stairs_id == &"":
			push_warning("%s has no stairs id." % stairs.name)
		elif stairs_ids.has(stairs.stairs_id):
			push_warning(
					"Level %s has duplicate stairs_id '%s'." % [name, stairs.stairs_id])
		else:
			stairs_ids[stairs.stairs_id] = stairs
	for stairs: Stairs in stairs_nodes:
		if not stairs.target_level:
			push_warning("%s has no target level." % stairs.name)
			continue
		if stairs.target_stairs_id == &"":
			push_warning("%s has no target stairs id." % stairs.name)
			continue
		if not _scene_has_stairs(stairs.target_level, stairs.target_stairs_id):
			push_warning(
					"%s target level has no stairs with id '%s'."
					% [stairs.name, stairs.target_stairs_id])


func _scene_has_stairs(level_data: LevelData, stairs_id: StringName) -> bool:
	if level_data.scene_path.is_empty():
		return false
	var packed: PackedScene = load(level_data.scene_path) as PackedScene
	if not packed:
		push_warning("Could not load stairs target scene: %s" % level_data.scene_path)
		return false
	var instance: Node = packed.instantiate()
	if not instance:
		return false
	var found: bool = false
	for child: Node in instance.find_children("*"):
		if child is Stairs and (child as Stairs).stairs_id == stairs_id:
			found = true
			break
	instance.free()
	return found
