class_name Level
extends Node2D

@export var party_members: Array[Entity] = []
@export var starting_player: Entity = null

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
	if not board.tile_changed.is_connected(_on_board_tile_changed):
		board.tile_changed.connect(_on_board_tile_changed)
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
	#var above_ground: TileMapLayer = get_node_or_null("AboveGround") as TileMapLayer
	#var above_above_ground: TileMapLayer = get_node_or_null("AboveAboveGround") as TileMapLayer
	#for layer: TileMapLayer in [ground, above_ground, above_above_ground, walls_node]:
	for layer: TileMapLayer in [ground, walls_node]:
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
	_loading_terrain = false
	sync_terrain_view()


func sync_terrain_view() -> void:
	if not board:
		return
	ensure_references()
	var ground: TileMapLayer = get_node_or_null("Ground") as TileMapLayer
	#var above_ground: TileMapLayer = get_node_or_null("AboveGround") as TileMapLayer
	var above_above_ground: TileMapLayer = get_node_or_null("AboveAboveGround") as TileMapLayer
	var wall: TileMapLayer = walls_node
	var cells: Dictionary[Vector2i, bool] = {}
	if ground:
		for cell: Vector2i in ground.get_used_cells():
			cells[cell] = true
	if above_above_ground:
		for cell: Vector2i in above_above_ground.get_used_cells():
			cells[cell] = true
	if wall:
		for cell: Vector2i in wall.get_used_cells():
			cells[cell] = true
	if ground:
		ground.clear()
	if above_above_ground:
		above_above_ground.clear()
	if wall:
		wall.clear()
	for cell: Vector2i in cells:
		_sync_terrain_view_cell(cell)


func _sync_terrain_view_cell(cell: Vector2i) -> void:
	var ground: TileMapLayer = get_node_or_null("Ground") as TileMapLayer
	#var above_ground: TileMapLayer = get_node_or_null("AboveGround") as TileMapLayer
	var above_above_ground: TileMapLayer = get_node_or_null("AboveAboveGround") as TileMapLayer
	var wall: TileMapLayer = walls_node
	var terrain: TerrainData = board.get_terrain(cell)
	if not terrain:
		return
	match terrain.id:
		&"wall":
			if wall:
				wall.set_cell(cell, 0, Vector2i(0, 0))
		&"dungeon_floor":
			if ground:
				ground.set_cell(cell, 0, Vector2i(1, 0))
		&"cobblestone_floor":
			if ground:
				ground.set_cell(cell, 1, Vector2i(39, 0))
		&"water":
			if ground:
				ground.set_cell(cell, 1, Vector2i(23, 2))
		&"grass":
			if ground:
				ground.set_cell(cell, 0, Vector2i(2, 0))
		&"lava":
			if ground:
				ground.set_cell(cell, 0, Vector2i(3, 0))
		&"rubble":
			if ground:
				ground.set_cell(cell, 0, Vector2i(4, 0))
		&"tree":
			if above_above_ground:
				above_above_ground.set_cell(cell, 2, Vector2i(1, 0))
		_:
			push_warning("Terrain %s has no atlas mapping." % terrain.id)


func _on_board_tile_changed(cell: Vector2i) -> void:
	if not board or _loading_terrain:
		return
	ensure_references()
	var ground: TileMapLayer = get_node_or_null("Ground") as TileMapLayer
	var wall: TileMapLayer = walls_node
	if ground:
		ground.erase_cell(cell)
	if wall:
		wall.erase_cell(cell)
	_sync_terrain_view_cell(cell)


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
