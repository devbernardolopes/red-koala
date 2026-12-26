class_name FogOfWar
extends Node2D

@export_range(0.0, 1.0) var memory_opacity: float = 0.5:
	set(value):
		memory_opacity = clampf(value, 0.0, 1.0)
		_apply_memory_opacity()
@export var hide_unseen_entities: bool = true:
	set(value):
		hide_unseen_entities = value
		mark_dirty()
@export var hide_unseen_items: bool = true:
	set(value):
		hide_unseen_items = value
		mark_dirty()
## Extra tiles of fog beyond what the widest camera view needs.
@export var extra_margin_tiles: int = 0

var _level: Level = null
var _universe: Universe = null
var _board: Board = null
var _perception: Perception = null
var _fog_full: TileMapLayer = null
var _fog_memory: TileMapLayer = null
var _explored: Dictionary[Vector2i, bool] = {}
var _visible: Dictionary[Vector2i, bool] = {}
## Tile blocker modes last observed by the party; mode values are bit flags.
var _known_blocked_modes: Dictionary[Vector2i, int] = {}
## Tiles covered by a [method Base.hides_items_beneath] block, rebuilt once
## per item-visibility sweep instead of rescanning every element per item.
var _blocked_under_tiles: Dictionary[Vector2i, bool] = {}
var _fog_source_id: int = -1
var _fog_atlas_coords: Vector2i = Vector2i.ZERO
var _fog_alternative: int = 0
var _dirty: bool = false
var _reveal_all: bool = false


func _process(_delta: float) -> void:
	if _dirty:
		refresh()


func setup(the_level: Level) -> void:
	_level = the_level
	_universe = _level.get_parent() as Universe if _level else null
	_board = _level.board if _level else null
	_fog_full = get_node_or_null("FogFull") as TileMapLayer
	if not _fog_full:
		push_warning("FogOfWar requires a FogFull TileMapLayer.")
		return
	_capture_fog_tile()
	_fill_fog_bounds()
	_build_memory_layer()
	_perception = Perception.new(_board)
	_connect_dirty_signals()
	mark_dirty()


func mark_dirty() -> void:
	_dirty = true


func refresh() -> void:
	_dirty = false
	if not _level or not _board or not _fog_full or not _fog_memory or not _perception:
		return
	var new_visible: Dictionary[Vector2i, bool] = {}
	var newly_explored: Dictionary[Vector2i, bool] = {}
	var observers: Array[Entity] = []
	if _universe:
		for observer: Entity in _universe.party:
			if (not is_instance_valid(observer) or observer.is_dead
					or Level.of(observer) != _level):
				continue
			observers.append(observer)
			for tile: Vector2i in _perception.lit_tiles(observer):
				new_visible[tile] = true
				_fog_full.erase_cell(tile)
				if not _explored.has(tile):
					_explored[tile] = true
					newly_explored[tile] = true
	var changed_tiles: Dictionary[Vector2i, bool] = newly_explored.duplicate()
	for tile: Vector2i in _visible:
		if not new_visible.has(tile):
			changed_tiles[tile] = true
	for tile: Vector2i in new_visible:
		if not _visible.has(tile):
			changed_tiles[tile] = true
		_remember_blockers(tile)
	for tile: Vector2i in changed_tiles:
		_update_memory_tile(tile, new_visible)
	_visible = new_visible
	_update_entity_visibility(observers)
	_update_item_visibility()


func is_tile_visible(tile: Vector2i) -> bool:
	return _visible.has(tile)


func is_tile_explored(tile: Vector2i) -> bool:
	return _explored.has(tile)


func get_explored_tiles() -> Array[Vector2i]:
	var tiles: Array[Vector2i] = []
	for tile: Vector2i in _explored:
		tiles.append(tile)
	return tiles


func get_visible_tiles() -> Array[Vector2i]:
	var tiles: Array[Vector2i] = []
	for tile: Vector2i in _visible:
		tiles.append(tile)
	return tiles


func get_known_blocked_modes() -> Dictionary[Vector2i, int]:
	var result: Dictionary[Vector2i, int] = {}
	for tile: Vector2i in _known_blocked_modes:
		result[tile] = _known_blocked_modes[tile]
	return result


## Records [param tile]'s current blocked modes as known by touch, without
## marking the tile explored or drawing it in memory. Called when a blind
## party member bumps into a tile it cannot see, so later planning can route
## around the blocker it felt.
func remember_touched_blocker(tile: Vector2i) -> void:
	if not _board:
		return
	_remember_blockers(tile)


func set_explored_tiles(tiles: Array[Vector2i]) -> void:
	var changed_tiles: Dictionary[Vector2i, bool] = _explored.duplicate()
	_explored.clear()
	for tile: Vector2i in tiles:
		_explored[tile] = true
		changed_tiles[tile] = true
	for tile: Vector2i in changed_tiles:
		_update_memory_tile(tile, _visible)


func set_reveal_all(enabled: bool) -> void:
	_reveal_all = enabled
	_update_entity_visibility([])
	_update_item_visibility()
	mark_dirty()


func _capture_fog_tile() -> void:
	var used_cells: Array[Vector2i] = _fog_full.get_used_cells()
	if used_cells.is_empty():
		push_warning("FogFull has no tiles from which to copy its fog tile.")
		return
	var tile: Vector2i = used_cells.front()
	_fog_source_id = _fog_full.get_cell_source_id(tile)
	_fog_atlas_coords = _fog_full.get_cell_atlas_coords(tile)
	_fog_alternative = _fog_full.get_cell_alternative_tile(tile)


## Covers every tile the camera could show at the widest zoom, so zooming out
## never reveals unfogged map outside the painted area.
func _fill_fog_bounds() -> void:
	if _fog_source_id == -1:
		return
	var ground: TileMapLayer = null
	var walls: TileMapLayer = null
	var underfoot: TileMapLayer = null
	if _level:
		ground = _level.get_node_or_null("Ground") as TileMapLayer
		walls = _level.walls_node
		underfoot = _level.underfoot_node
	var rect: Rect2i = Rect2i()
	var has_rect: bool = false
	if ground:
		var ground_rect: Rect2i = ground.get_used_rect()
		if ground_rect.size != Vector2i.ZERO:
			rect = ground_rect
			has_rect = true
	for layer: TileMapLayer in [walls, underfoot]:
		if layer:
			var layer_rect: Rect2i = layer.get_used_rect()
			if layer_rect.size != Vector2i.ZERO:
				rect = layer_rect if not has_rect else rect.merge(layer_rect)
				has_rect = true
	if not has_rect:
		push_warning("FogOfWar found no Ground or Walls from which to size its fog.")
		return
	var viewport_size: Vector2 = _get_viewport_size()
	var margin: int = ceili(maxf(viewport_size.x, viewport_size.y)
			/ (Helper.LENGTH * _get_max_zoom_out())) + 2 + extra_margin_tiles
	rect = rect.grow(margin)
	for x: int in range(rect.position.x, rect.end.x):
		for y: int in range(rect.position.y, rect.end.y):
			var tile: Vector2i = Vector2i(x, y)
			if _explored.has(tile):
				continue
			if _fog_full.get_cell_source_id(tile) != -1:
				continue
			_fog_full.set_cell(tile, _fog_source_id, _fog_atlas_coords,
					_fog_alternative)


func _get_viewport_size() -> Vector2:
	var viewport_size: Vector2 = Vector2.ZERO
	if is_inside_tree():
		viewport_size = get_viewport_rect().size
	if viewport_size.x > 0.0 and viewport_size.y > 0.0:
		return viewport_size
	return Vector2(
			ProjectSettings.get_setting("display/window/size/viewport_width", 1152),
			ProjectSettings.get_setting("display/window/size/viewport_height", 648))


func _get_max_zoom_out() -> float:
	if _universe and _universe.follow_camera:
		return maxf(_universe.follow_camera.max_zoom_out, 0.01)
	return 0.5


func _build_memory_layer() -> void:
	_fog_memory = get_node_or_null("FogMemory") as TileMapLayer
	if not _fog_memory:
		_fog_memory = TileMapLayer.new()
		_fog_memory.name = &"FogMemory"
		add_child(_fog_memory)
		move_child(_fog_memory, _fog_full.get_index() + 1)
	_fog_memory.tile_set = _fog_full.tile_set
	_fog_memory.z_index = 1
	_fog_memory.collision_enabled = false
	_fog_memory.navigation_enabled = false
	_fog_memory.occlusion_enabled = false
	_apply_memory_opacity()


func _connect_dirty_signals() -> void:
	if not _board.element_moved.is_connected(_on_board_element_moved):
		_board.element_moved.connect(_on_board_element_moved)
	if not _board.tile_changed.is_connected(_on_board_tile_changed):
		_board.tile_changed.connect(_on_board_tile_changed)
	if not _board.element_registered.is_connected(_on_board_element_registered):
		_board.element_registered.connect(_on_board_element_registered)
	if not _board.element_unregistered.is_connected(_on_board_element_unregistered):
		_board.element_unregistered.connect(_on_board_element_unregistered)
	if _universe and not _universe.player_entity_changed.is_connected(mark_dirty):
		_universe.player_entity_changed.connect(mark_dirty)
	for entity: Entity in _board.get_entities():
		_connect_entity_property_signals(entity)
	for element: Base in _board.get_all_elements():
		_connect_concealment_signals(element)


func _connect_entity_property_signals(entity: Entity) -> void:
	if (not is_instance_valid(entity)
			or entity.effective_properties_changed.is_connected(
					_on_entity_effective_properties_changed)):
		return
	entity.effective_properties_changed.connect(
			_on_entity_effective_properties_changed)
	if not entity.concealed_changed.is_connected(_on_element_concealed_changed):
		entity.concealed_changed.connect(_on_element_concealed_changed)


func _disconnect_entity_property_signals(entity: Entity) -> void:
	if not is_instance_valid(entity):
		return
	if entity.effective_properties_changed.is_connected(
			_on_entity_effective_properties_changed):
		entity.effective_properties_changed.disconnect(
				_on_entity_effective_properties_changed)
	if entity.concealed_changed.is_connected(_on_element_concealed_changed):
		entity.concealed_changed.disconnect(_on_element_concealed_changed)


## Concealment changes re-evaluate fog visibility on the next refresh.
func _on_element_concealed_changed(_is_concealed: bool) -> void:
	mark_dirty()


## Items, corpses and volatiles are fog-managed like entities, so their
## concealment changes also re-evaluate visibility. Other elements apply
## concealment to themselves and need no fog wiring.
func _connect_concealment_signals(element: Base) -> void:
	if (not is_instance_valid(element)
			or not (element is Item or element is Corpse or element is Volatile)
			or element.concealed_changed.is_connected(
					_on_element_concealed_changed)):
		return
	element.concealed_changed.connect(_on_element_concealed_changed)


func _disconnect_concealment_signals(element: Base) -> void:
	if (is_instance_valid(element)
			and element.concealed_changed.is_connected(
					_on_element_concealed_changed)):
		element.concealed_changed.disconnect(_on_element_concealed_changed)


func _on_entity_effective_properties_changed(
		_previous_property_ids: Array[StringName],
		_current_property_ids: Array[StringName]) -> void:
	mark_dirty()


func _on_board_element_moved(_element: Base, _from_origin: Vector2i,
		_to_origin: Vector2i) -> void:
	mark_dirty()


func _on_board_tile_changed(_tile: Vector2i) -> void:
	mark_dirty()


func _on_board_element_registered(element: Base) -> void:
	if element is Entity:
		var entity: Entity = element as Entity
		_connect_entity_property_signals(entity)
		var is_level_party_member: bool = (
				_universe
				and _universe.party.has(entity)
				and Level.of(entity) == _level)
		if (not entity.is_playable and not is_level_party_member
				and (entity.concealed
						or (hide_unseen_entities and not _reveal_all
								and entity.visible))):
			entity.visible = false
	elif element is Item or element is Corpse or element is Volatile:
		_connect_concealment_signals(element)
		_refresh_blocked_under_tiles()
		_update_board_element_visibility(element)
	mark_dirty()


func _on_board_element_unregistered(element: Base) -> void:
	# A carried item leaves the board while it may still be hidden by fog; it
	# must be visible again when equipped.
	if is_instance_valid(element) and element is Item:
		element.visible = true
	if element is Item or element is Corpse or element is Volatile:
		_disconnect_concealment_signals(element)
	if element is Entity:
		_disconnect_entity_property_signals(element as Entity)
	mark_dirty()


func _update_entity_visibility(observers: Array[Entity]) -> void:
	if not _board or not _level or not _perception:
		return
	var largest_fov: int = 0
	for observer: Entity in observers:
		largest_fov = maxi(largest_fov, _perception.effective_fov_radius(observer))
	for entity: Entity in _board.get_entities():
		if (not is_instance_valid(entity) or entity.is_queued_for_deletion()
				or entity.is_dead):
			continue
		var is_party_entity: bool = entity.is_playable or (
				_universe and _universe.party.has(entity)
				and Level.of(entity) == _level)
		var should_show: bool = (
				_reveal_all
				or not hide_unseen_entities
				or is_party_entity)
		if not should_show and _is_within_party_fov(entity, observers, largest_fov):
			for observer: Entity in observers:
				if _perception.can_see(observer, entity):
					should_show = true
					break
		# Concealment hides non-party entities even on lit tiles; the party
		# always sees its own members.
		if entity.concealed and not is_party_entity:
			should_show = false
		if entity.visible != should_show:
			entity.visible = should_show


func _is_within_party_fov(entity: Entity, observers: Array[Entity], largest_fov: int) -> bool:
	if observers.is_empty():
		return false
	var entity_origin: Vector2i = _board.get_origin(entity)
	for observer: Entity in observers:
		if Board.footprint_distance(
				_board.get_origin(observer), observer.tile_size,
				entity_origin, entity.tile_size) <= largest_fov:
			return true
	return false


## Items, corpses and volatiles only show while a party member can
## see their footprint.
func _update_item_visibility() -> void:
	if not _board:
		return
	_refresh_blocked_under_tiles()
	for element: Base in _board.get_all_elements():
		if not is_instance_valid(element) or element.is_queued_for_deletion():
			continue
		if element is Item or element is Corpse or element is Volatile:
			_update_board_element_visibility(element)


func _update_board_element_visibility(element: Base) -> void:
	if not is_instance_valid(element) or element.is_queued_for_deletion():
		return
	if element is Item and (element as Item).is_equipped:
		return
	var should_show: bool = _reveal_all or not hide_unseen_items
	if not should_show:
		should_show = _is_element_in_sight(element)
	if element.concealed:
		should_show = false
	# A block sitting on an item's tile hides the drawing even under
	# reveal-all; corpses are unaffected. Rendering only: the item stays
	# registered and listed exactly as before.
	if element is Item and _is_beneath_block(element):
		should_show = false
	if element.visible != should_show:
		element.visible = should_show
	if element is Corpse:
		var corpse: Corpse = element as Corpse
		if is_instance_valid(corpse.corpse_visual):
			corpse.corpse_visual.visible = should_show


func _is_element_in_sight(element: Base) -> bool:
	if not _board:
		return false
	var origin: Vector2i = _board.get_origin(element)
	for cell: Vector2i in Board.footprint_cells(origin, element.tile_size):
		if _visible.has(cell):
			return true
	return false


## Whether any block ([method Base.hides_items_beneath]) covers any cell of
## [param element]'s footprint. Answered from [_blocked_under_tiles],
## rebuilt once per sweep by [_refresh_blocked_under_tiles]; the hiding
## blocks (crates, holes) are never items themselves, so a tile in the
## set always means another element covers this one.
func _is_beneath_block(element: Base) -> bool:
	if not _board or not is_instance_valid(element):
		return false
	for cell: Vector2i in Board.footprint_cells(
			_board.get_origin(element), element.tile_size):
		if _blocked_under_tiles.has(cell):
			return true
	return false


## Rebuilds [_blocked_under_tiles] from the board's current elements.
func _refresh_blocked_under_tiles() -> void:
	_blocked_under_tiles.clear()
	if not _board:
		return
	for element: Base in _board.get_all_elements():
		if (not is_instance_valid(element)
				or element.is_queued_for_deletion()
				or not element.hides_items_beneath()):
			continue
		for cell: Vector2i in Board.footprint_cells(
				_board.get_origin(element), element.tile_size):
			_blocked_under_tiles[cell] = true


func _update_memory_tile(tile: Vector2i, visible_tiles: Dictionary[Vector2i, bool]) -> void:
	if _explored.has(tile) and not visible_tiles.has(tile):
		if _fog_source_id != -1:
			_fog_memory.set_cell(tile, _fog_source_id, _fog_atlas_coords, _fog_alternative)
	else:
		_fog_memory.erase_cell(tile)


func _remember_blockers(tile: Vector2i) -> void:
	var blocked_modes: int = 0
	for mode: Helper.MoveMode in [
			Helper.MoveMode.WALK, Helper.MoveMode.FLY, Helper.MoveMode.PHASE]:
		if _is_tile_blocked_for_memory(tile, mode):
			blocked_modes |= 1 << int(mode)
	_known_blocked_modes[tile] = blocked_modes


func _is_tile_blocked_for_memory(tile: Vector2i, mode: Helper.MoveMode) -> bool:
	# Hard-blocked cells block every mode, so they are remembered blocked
	# for walking, flying and phasing alike.
	if _board.is_hard_blocked(tile):
		return true
	# The board owns the unphasable rule, so remembered tiles route a
	# phasing mover around marked walls exactly like visible ones.
	var effective_mode: Helper.MoveMode = _board.resolve_move_mode(tile, mode)
	var terrain: TerrainData = _board.get_terrain(tile)
	if terrain and not terrain.walkable and effective_mode != Helper.MoveMode.PHASE:
		return true
	for element: Base in _board.get_elements_at(tile):
		if element.walkable:
			continue
		# Entities are dynamic and are never remembered as blockers: visible
		# tiles use the real board, and a bump into a hidden one is learned
		# by touch-sense instead. Remembering them would leave the tile a
		# party member (or a monster) stood on blocked after it left,
		# permanently for a blind mover that never re-lights the tile.
		if element is Entity:
			continue
		if effective_mode == Helper.MoveMode.PHASE and not element.pushable:
			continue
		return true
	return false


func _apply_memory_opacity() -> void:
	if _fog_memory:
		_fog_memory.modulate = Color(1.0, 1.0, 1.0, memory_opacity)
