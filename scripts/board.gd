class_name Board
extends Node

## Single source of truth for which elements occupy which tiles.
##
## Elements register themselves with their [member Base.tile_size] footprint.
## The index (not [member Node2D.position]) is authoritative for logical
## position; call [method sync_from_position] when something set the position
## directly (e.g. a teleport).

signal element_registered(element: Base)
signal element_unregistered(element: Base)
signal element_moved(element: Base, from_origin: Vector2i, to_origin: Vector2i)
## Occupancy, walkability or sight-blocking changed.
signal tile_changed(tile: Vector2i)
## Ground or structure terrain changed on a tile. Unlike [signal tile_changed]
## this does not fire for occupancy changes, so terrain views can repaint
## from it alone without disturbing painted tile variants.
signal terrain_changed(cell: Vector2i)
## A terrain was destroyed on [param cell] by damage. Emitted after the
## destroyed terrain has been removed/replaced, so handlers (drops) see
## the cell's new state.
signal terrain_destroyed(cell: Vector2i, terrain: TerrainData)
## A terrain was destroyed on [param cell] by damage of kind
## [param kind_id]. Emitted right after [signal terrain_destroyed];
## burning aftermath (what a destroyed flammable structure leaves
## burning) keys off the destroying kind.
signal terrain_destroyed_by_kind(cell: Vector2i, terrain: TerrainData,
		kind_id: StringName)
## Fire damage left the flammable breakable structure on [param cell]
## standing but damaged: it should catch fire (see VolatileSystem).
## Emitted from the central damage path, so every fire source —
## melee, ranged, thrown, magic and burning itself — ignites alike.
signal structure_ignited(cell: Vector2i)

## 8-way neighbours, cardinals first.
const NEIGHBOURS: Array[Vector2i] = [
	Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN,
	Vector2i(-1, -1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(1, 1),
]
## Extra tiles searched outside the registered bounds, for levels whose open
## floor extends past the last registered footprint.
const PATH_BOUNDS_MARGIN: int = 4

## Cell index. Values are `Array[Base]`; Godot does not support nested typed
## collections, so the value type itself has to stay untyped.
var _cells: Dictionary[Vector2i, Array] = {}
var _origins: Dictionary[Base, Vector2i] = {}
var _entities: Array[Entity] = []
var _empty_cell: Array = []
var _bounds: Rect2i = Rect2i()
var _has_bounds: bool = false
var _terrain_ground: Dictionary[Vector2i, TerrainData] = {}
var _terrain_structure: Dictionary[Vector2i, TerrainData] = {}
## Cells painted as unphasable in the level editor: a phasing mover is
## treated as walking there. Marks never grow the board bounds.
var _unphasable_cells: Dictionary[Vector2i, bool] = {}
## Cells painted as hard-blocked in the level editor (map borders and
## similar meta-level seals): no mover of any mode may enter, whatever
## terrain or element stands there. Marks never grow the board bounds.
var _hard_blocked_cells: Dictionary[Vector2i, bool] = {}
var _terrain_damage: Dictionary[Vector2i, int] = {}
## Latest damage kind applied per cell, for damage-stage tile choice.
var _terrain_last_kind: Dictionary[Vector2i, StringName] = {}
## Atlas column of the tile authored/painted on each structure cell,
## recorded at level load (see [method Level.load_terrain]). Damage
## stages and remains that take their column from the painted tile
## (see [member TerrainData.column_from_painted_tile]) read it here, so
## a cell keeps its variant across kind switches and destruction.
## Cells with none recorded fall back to the terrain's own column.
var _structure_variant_columns: Dictionary[Vector2i, int] = {}
var _default_path_options: PathOptions = null


## Converts an origin tile to the world position of the centre of the
## footprint.
static func tile_to_world(origin: Vector2i, size: int = 1) -> Vector2:
	var _size: int = maxi(size, 1)
	return (Vector2(origin) + (Vector2(_size, _size) * 0.5)) * Helper.LENGTH


## Converts a world position to the origin tile of a footprint. The result is
## rounded to tolerate float error.
static func world_to_origin(pos: Vector2, size: int = 1) -> Vector2i:
	var _size: int = maxi(size, 1)
	return Vector2i(((pos / Helper.LENGTH) - (Vector2(_size, _size) * 0.5)).round())


## Returns every tile covered by a footprint whose top-left cell is
## [param origin].
static func footprint_cells(origin: Vector2i, size: int) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	var _size: int = maxi(size, 1)
	for x: int in _size:
		for y: int in _size:
			cells.append(origin + Vector2i(x, y))
	return cells


## Centre cell of a footprint, used for line-of-sight checks. Single-tile
## footprints return their origin.
static func footprint_center(origin: Vector2i, size: int) -> Vector2i:
	var _size: int = maxi(size, 1)
	return origin + Vector2i((_size - 1) >> 1, (_size - 1) >> 1)


func register(element: Base) -> void:
	if not element:
		return
	if _origins.has(element):
		sync_from_position(element)
		return
	var origin: Vector2i = world_to_origin(element.position, element.tile_size)
	_origins[element] = origin
	_update_cells(element, origin)
	if element is Entity:
		var entity: Entity = element as Entity
		if not _entities.has(entity):
			_entities.append(entity)
	var state_changed: Callable = _on_element_state_changed.bind(element)
	if not element.walkability_changed.is_connected(state_changed):
		element.walkability_changed.connect(state_changed)
	if not element.blocks_sight_changed.is_connected(state_changed):
		element.blocks_sight_changed.connect(state_changed)
	for tile: Vector2i in footprint_cells(origin, element.tile_size):
		tile_changed.emit(tile)
	element_registered.emit(element)


func unregister(element: Base) -> void:
	if not element:
		return
	if not _origins.has(element):
		return
	var origin: Vector2i = _origins[element]
	_origins.erase(element)
	_remove_cells(element, origin)
	if element is Entity:
		_entities.erase(element as Entity)
	var state_changed: Callable = _on_element_state_changed.bind(element)
	if element.walkability_changed.is_connected(state_changed):
		element.walkability_changed.disconnect(state_changed)
	if element.blocks_sight_changed.is_connected(state_changed):
		element.blocks_sight_changed.disconnect(state_changed)
	for tile: Vector2i in footprint_cells(origin, element.tile_size):
		tile_changed.emit(tile)
	element_unregistered.emit(element)


## Re-derives the origin from [member Node2D.position]. Use after something
## moved the element without going through [method move_element].
func sync_from_position(element: Base) -> void:
	if not element:
		return
	if not _origins.has(element):
		register(element)
		return
	var origin: Vector2i = world_to_origin(element.position, element.tile_size)
	move_element(element, origin)


## Sets both the index and the position. Intended for initial placement.
func place(element: Base, origin: Vector2i) -> void:
	if not element:
		return
	if not _origins.has(element):
		element.position = tile_to_world(origin, element.tile_size)
		register(element)
		return
	move_element(element, origin)


func move_element(element: Base, to_origin: Vector2i) -> void:
	if not element:
		return
	if not _origins.has(element):
		place(element, to_origin)
		return
	var from_origin: Vector2i = _origins[element]
	if from_origin == to_origin:
		return
	_remove_cells(element, from_origin)
	_origins[element] = to_origin
	element.position = tile_to_world(to_origin, element.tile_size)
	_update_cells(element, to_origin)
	element_moved.emit(element, from_origin, to_origin)
	for tile: Vector2i in footprint_cells(from_origin, element.tile_size):
		tile_changed.emit(tile)
	for tile: Vector2i in footprint_cells(to_origin, element.tile_size):
		tile_changed.emit(tile)


func get_origin(element: Base) -> Vector2i:
	if not element:
		return Vector2i.ZERO
	if not _origins.has(element):
		return Vector2i.ZERO
	return _origins[element]


func get_elements_at(tile: Vector2i) -> Array[Base]:
	var result: Array[Base] = []
	result.assign(_prune_cell(tile))
	return result


## Every [Volatile] registered on [param tile], over
## [method get_elements_at]; there is no separate volatile index.
func get_volatiles_at(tile: Vector2i) -> Array[Volatile]:
	var result: Array[Volatile] = []
	for element: Base in get_elements_at(tile):
		if element is Volatile:
			result.append(element as Volatile)
	return result


## Sets the effective terrain on [param cell] to [param data]: a structure
## keeps any ground beneath it, a ground replaces the ground and removes
## any structure, and null removes both.
func set_terrain(cell: Vector2i, data: TerrainData) -> void:
	var changed: bool = false
	if data:
		_grow_bounds(cell)
		if data.is_structure:
			changed = _terrain_structure.get(cell) != data
			_terrain_structure[cell] = data
		else:
			changed = (_terrain_ground.get(cell) != data
					or _terrain_structure.has(cell))
			_terrain_ground[cell] = data
			_terrain_structure.erase(cell)
			_structure_variant_columns.erase(cell)
	else:
		changed = _terrain_ground.has(cell) or _terrain_structure.has(cell)
		_terrain_ground.erase(cell)
		_terrain_structure.erase(cell)
		_structure_variant_columns.erase(cell)
	_terrain_damage.erase(cell)
	_terrain_last_kind.erase(cell)
	if changed:
		terrain_changed.emit(cell)
	tile_changed.emit(cell)


## The effective terrain on [param cell]: the structure when one stands
## there, otherwise the ground.
func get_terrain(cell: Vector2i) -> TerrainData:
	var structure: TerrainData = get_structure(cell)
	if structure:
		return structure
	return get_ground(cell)


## The ground terrain on [param cell], beneath any structure.
func get_ground(cell: Vector2i) -> TerrainData:
	return _terrain_ground.get(cell) as TerrainData


## The structure terrain on [param cell], if one stands there.
func get_structure(cell: Vector2i) -> TerrainData:
	return _terrain_structure.get(cell) as TerrainData


## Records the atlas column of the tile painted on [param cell]'s
## structure, at level load. Kept across damage, kind switches and
## destruction (stages and remains that take their column from the
## painted tile read it via [method resolve_structure_tile]); erased
## when the structure itself is removed (see [method set_terrain]).
func set_structure_variant_column(cell: Vector2i, column: int) -> void:
	_structure_variant_columns[cell] = column


## The painted atlas column recorded for [param cell]'s structure, or
## [param fallback] (the terrain's own column, usually) when none was
## recorded — cells set up without a level paint, as in tests.
func get_structure_variant_column(cell: Vector2i, fallback: int = 0) -> int:
	return _structure_variant_columns.get(cell, fallback)


## Whether [param cell]'s effective terrain is a breakable structure
## (a wall, say): breakable with hit points to lose. This is the one
## predicate deliberate strikes, aiming and the terrain panel share,
## so an unbreakable wall is never a strike target.
func is_breakable_structure(cell: Vector2i) -> bool:
	var terrain: TerrainData = get_terrain(cell)
	return terrain != null and terrain.breakable and terrain.max_hp > 0


## The first breakable object with hit points left standing on [param cell]
## (a door, chest, crate, ...), or null. This is the object counterpart of
## [method is_breakable_structure]: deliberate strikes, projectile impacts
## and aiming all ask here so an object in front of a structure takes the
## hit first.
func get_damageable_object_at(cell: Vector2i) -> Base:
	for element: Base in get_elements_at(cell):
		if (is_instance_valid(element) and element.is_breakable()
				and not (element is Entity)):
			return element
	return null


## Whether [param terrain] itself is a breakable terrain of a
## flammable material (a tree): the structures that catch fire, burn
## and spread flame (phase 5b), driven by data alone. Static for the
## destroyed-terrain checks, where the cell already shows its remains.
static func terrain_is_flammable_breakable(terrain: TerrainData) -> bool:
	return (terrain != null and terrain.breakable and terrain.max_hp > 0
			and terrain.material != null and terrain.material.flammable)


## Whether [param cell]'s effective terrain is flammable breakable
## (see [method terrain_is_flammable_breakable]).
func is_flammable_breakable_structure(cell: Vector2i) -> bool:
	return terrain_is_flammable_breakable(get_terrain(cell))


## Marks or unmarks [param cell] as unphasable (see [Level] loading):
## whether a phasing mover may pass through it. Marks have no other
## effect and do not grow the board bounds.
func set_unphasable(cell: Vector2i, marked: bool = true) -> void:
	if marked:
		_unphasable_cells[cell] = true
	else:
		_unphasable_cells.erase(cell)


## Whether [param cell] is marked unphasable.
func is_unphasable(cell: Vector2i) -> bool:
	return _unphasable_cells.has(cell)


## Marks or unmarks [param cell] as hard-blocked (see [Level] loading):
## no mover may pass through or land on it, in any move mode, whatever
## terrain or element stands there. Hard blocks are a movement predicate
## in [method is_tile_blocked], not a move mode, so [method
## resolve_move_mode] is deliberately unchanged by them. Marks have no
## other effect (in particular they do not block sight or projectiles)
## and do not grow the board bounds.
func set_hard_blocked(cell: Vector2i, marked: bool = true) -> void:
	if marked:
		_hard_blocked_cells[cell] = true
	else:
		_hard_blocked_cells.erase(cell)


## Whether [param cell] is marked hard-blocked.
func is_hard_blocked(cell: Vector2i) -> bool:
	return _hard_blocked_cells.has(cell)


## The move mode that applies on [param cell]: phasing degrades to
## walking on a marked cell, so whatever blocks a walking entity there
## also blocks a phasing one. Every other mode is unchanged.
func resolve_move_mode(cell: Vector2i, mode: Helper.MoveMode) -> Helper.MoveMode:
	if mode == Helper.MoveMode.PHASE and _unphasable_cells.has(cell):
		return Helper.MoveMode.WALK
	return mode


func get_terrain_damage(cell: Vector2i) -> int:
	return _terrain_damage.get(cell, 0)


## Hit points left on [param cell]'s effective terrain, or 0 when it has
## none to lose (unbreakable, or no authored hit points).
func get_terrain_hp(cell: Vector2i) -> int:
	var terrain: TerrainData = get_terrain(cell)
	if not terrain or not terrain.breakable or terrain.max_hp <= 0:
		return 0
	return maxi(0, terrain.max_hp - get_terrain_damage(cell))


## The damage kind that last damaged [param cell], or an empty name.
func get_last_damage_kind(cell: Vector2i) -> StringName:
	return _terrain_last_kind.get(cell, &"")


## Damage at which stage [param stage] (1-based) of [param terrain]
## applies: the ceiling of [code]max_hp * stage / (stages + 1)[/code].
func stage_damage_threshold(terrain: TerrainData, stage: int) -> int:
	if not terrain or terrain.max_hp <= 0 or stage <= 0:
		return 0
	var stage_count: int = terrain.damage_stages.size()
	return ceili(float(terrain.max_hp * stage) / float(stage_count + 1))


## Damage stage of [param cell]'s effective terrain: 0 while undamaged,
## else the highest stage whose threshold the accumulated damage reaches.
func get_damage_stage(cell: Vector2i) -> int:
	var terrain: TerrainData = get_terrain(cell)
	if (not terrain or not terrain.breakable or terrain.max_hp <= 0
			or terrain.damage_stages.is_empty()):
		return 0
	var damage: int = get_terrain_damage(cell)
	var stage: int = 0
	for stage_index: int in range(terrain.damage_stages.size()):
		if damage >= stage_damage_threshold(terrain, stage_index + 1):
			stage = stage_index + 1
	return stage


## Sets [param cell]'s accumulated damage to at least [param amount],
## silently (no signals). Used while loading, for authored cells painted
## with a damage-stage tile; [param kind_id] records the kind such a
## painted tile was damaged by (a scorched stage tile), so the cell
## resolves to that kind's tile instead of the generic one.
func seed_terrain_damage(cell: Vector2i, amount: int,
		kind_id: StringName = &"") -> void:
	if amount > get_terrain_damage(cell):
		_terrain_damage[cell] = amount
		if kind_id != &"":
			_terrain_last_kind[cell] = kind_id
		else:
			_terrain_last_kind.erase(cell)


## The tile to draw for [param cell]'s structure: a dictionary with
## "source_id", "atlas_coords" and "keep_variant". At stage 0 the
## terrain's own tile applies and authored painted variants are kept;
## damaged, the current stage's tile for the latest damaging kind (or
## its generic tile) applies. Tiles that take their column from the
## painted tile (see [member TerrainData.column_from_painted_tile] and
## [member TerrainDamageStage.column_from_painted_tile]) resolve with
## the cell's recorded variant column and the resource's row, at every
## stage and after destruction, so the variant survives kind switches
## and the remains left behind.
func resolve_structure_tile(cell: Vector2i) -> Dictionary:
	var terrain: TerrainData = get_structure(cell)
	if not terrain:
		return {}
	var stage: int = get_damage_stage(cell)
	if stage <= 0 or stage > terrain.damage_stages.size():
		var own_coords: Vector2i = terrain.tile_atlas_coords
		if terrain.column_from_painted_tile:
			own_coords.x = get_structure_variant_column(
					cell, terrain.tile_atlas_coords.x)
			return {
				"source_id": terrain.tile_source_id,
				"atlas_coords": own_coords,
				"keep_variant": false,
			}
		return {
			"source_id": terrain.tile_source_id,
			"atlas_coords": terrain.tile_atlas_coords,
			"keep_variant": true,
		}
	var damage_stage: TerrainDamageStage = terrain.damage_stages[stage - 1]
	var coords: Vector2i = damage_stage.kind_tiles.get(
			get_last_damage_kind(cell), damage_stage.tile_atlas_coords)
	if damage_stage.column_from_painted_tile:
		coords.x = get_structure_variant_column(
				cell, terrain.tile_atlas_coords.x)
	var source_id: int = damage_stage.tile_source_id
	if source_id < 0:
		source_id = terrain.tile_source_id
	return {
		"source_id": source_id,
		"atlas_coords": coords,
		"keep_variant": false,
	}


## Applies [param amount] damage of kind [param kind_id] (a [DamageData]
## or [ResistanceData] id, empty for untyped) to [param cell]'s terrain,
## scaled by its material's modifiers (see [MaterialData]). Returns
## whether the terrain was destroyed.
func damage_terrain(cell: Vector2i, amount: int,
		kind_id: StringName = &"") -> bool:
	return bool(damage_terrain_typed(cell, amount, kind_id)["destroyed"])


## [method damage_terrain] with the outcome: how much damage was dealt
## after scaling ("dealt", 0 when immune or nothing took damage) and
## whether the terrain was destroyed ("destroyed").
func damage_terrain_typed(cell: Vector2i, amount: int,
		kind_id: StringName = &"") -> Dictionary:
	var result: Dictionary = {"dealt": 0, "destroyed": false}
	if amount <= 0:
		return result
	var terrain: TerrainData = get_terrain(cell)
	if not terrain or not terrain.breakable or terrain.max_hp <= 0:
		return result
	var scaled: int = amount
	if terrain.material:
		scaled = terrain.material.scale_damage(amount, kind_id)
		if scaled <= 0:
			return result
	var stage_before: int = get_damage_stage(cell)
	var kind_before: StringName = get_last_damage_kind(cell)
	_terrain_damage[cell] = get_terrain_damage(cell) + scaled
	if kind_id != &"":
		_terrain_last_kind[cell] = kind_id
	result["dealt"] = scaled
	if get_terrain_damage(cell) < terrain.max_hp:
		tile_changed.emit(cell)
		var stage_after: int = get_damage_stage(cell)
		if (stage_after != stage_before
				or (stage_after > 0 and kind_id != &"" and kind_id != kind_before)):
			terrain_changed.emit(cell)
		# Fire damage that leaves a flammable structure standing sets
		# it alight; handlers decide what that means (VolatileSystem).
		if kind_id == &"fire" and terrain_is_flammable_breakable(terrain):
			structure_ignited.emit(cell)
		return result
	# Destroyed: what remains is keyed by the destroying kind
	# ([member TerrainData.broken_into_by_kind] first, then
	# [member TerrainData.broken_into]); with neither, only the
	# destroyed part goes — a structure reveals its ground, a ground
	# leaves the cell bare. Drops follow either way. A structure
	# replacement keeps the cell's recorded variant column (set_terrain
	# only erases it when the structure itself goes).
	var remains: TerrainData = terrain.broken_into_by_kind.get(kind_id)
	if not remains:
		remains = terrain.broken_into
	if remains:
		set_terrain(cell, remains)
	else:
		var changed: bool = false
		if terrain.is_structure:
			changed = _terrain_structure.erase(cell)
		else:
			changed = _terrain_ground.erase(cell)
		_terrain_damage.erase(cell)
		_terrain_last_kind.erase(cell)
		_structure_variant_columns.erase(cell)
		if changed:
			terrain_changed.emit(cell)
		tile_changed.emit(cell)
	result["destroyed"] = true
	terrain_destroyed.emit(cell, terrain)
	terrain_destroyed_by_kind.emit(cell, terrain, kind_id)
	return result


## Non-copying cell lookup for internal hot paths. Callers must not mutate the
## returned array. Freed elements are pruned first (see [_prune_cell]), so
## typed iteration over the result can never meet an invalid instance.
func _get_cell(tile: Vector2i) -> Array:
	return _prune_cell(tile)


## The live elements of [param tile], dropping any freed instances a missed
## [method unregister] left behind. Pruning rebuilds the cell (and the
## origins/entities registries) instead of erasing by freed reference, and
## warns with the tile so the leaking free path can be found in playtests.
## Clean cells return their stored array unchanged, keeping hot paths cheap.
func _prune_cell(tile: Vector2i) -> Array:
	if not _cells.has(tile):
		return _empty_cell
	var elements: Array = _cells[tile]
	var found_invalid: bool = false
	for element: Variant in elements:
		if not is_instance_valid(element):
			found_invalid = true
			break
	if not found_invalid:
		return elements
	push_warning((
			"Board: pruned freed element(s) from cell %s; a free path "
			+ "skipped unregister().") % tile)
	var live: Array[Base] = []
	for element: Variant in elements:
		if is_instance_valid(element):
			live.append(element as Base)
	if live.is_empty():
		_cells.erase(tile)
	else:
		_cells[tile] = live
	_prune_origins_and_entities()
	if live.is_empty():
		return _empty_cell
	return live


## Drops freed instances from the origins and entities registries, returning
## how many entries were removed. Rebuilds both collections rather than
## erasing by an invalid reference.
func _prune_origins_and_entities() -> int:
	# Fast path first: callers ride this on every registry read (per brain
	# tick), and in clean play nothing is ever pruned — rebuilding both
	# collections only to compare sizes cost more than the check itself.
	var found_invalid: bool = false
	for key: Variant in _origins.keys():
		if not is_instance_valid(key):
			found_invalid = true
			break
	if not found_invalid:
		for entity_value: Variant in _entities:
			if not is_instance_valid(entity_value):
				found_invalid = true
				break
	if not found_invalid:
		return 0
	var pruned: int = 0
	var live_origins: Dictionary[Base, Vector2i] = {}
	for key: Variant in _origins.keys():
		if is_instance_valid(key):
			var typed_key: Base = key as Base
			live_origins[typed_key] = _origins[typed_key]
		else:
			pruned += 1
	if pruned > 0:
		_origins = live_origins
	var live_entities: Array[Entity] = []
	for entity_value: Variant in _entities:
		if is_instance_valid(entity_value):
			live_entities.append(entity_value as Entity)
		else:
			pruned += 1
	if live_entities.size() != _entities.size():
		_entities = live_entities
	return pruned


## Every entity currently registered with the board.
func get_entities() -> Array[Entity]:
	if _prune_origins_and_entities() > 0:
		push_warning(
				"Board: pruned freed element(s) from the entities registry; "
				+ "a free path skipped unregister().")
	var result: Array[Entity] = []
	result.assign(_entities)
	return result


## Grow-only bounds of all footprints ever registered.
func get_bounds() -> Rect2i:
	return _bounds


func is_tile_blocked(tile: Vector2i, mover: Base = null,
		mode: Helper.MoveMode = Helper.MoveMode.WALK,
		ignored_entity_ids: Dictionary[int, bool] = {}) -> bool:
	# Hard blocks seal the cell to every mover and mode, unconditionally.
	if _hard_blocked_cells.has(tile):
		return true
	var effective_mode: Helper.MoveMode = resolve_move_mode(tile, mode)
	var terrain: TerrainData = get_terrain(tile)
	if terrain and not terrain.walkable and effective_mode != Helper.MoveMode.PHASE:
		return true
	for element: Base in _get_cell(tile):
		if element == mover:
			continue
		if element is Entity and ignored_entity_ids.has(element.get_instance_id()):
			continue
		if element.walkable:
			continue
		# Phasing passes through terrain (walls, closed doors) but it cannot
		# share a tile with another entity, unless that entity is walkable.
		# It still has to deal with pushable elements (crates). On an
		# unphasable cell the mover walks instead (see [method resolve_move_mode]).
		if effective_mode == Helper.MoveMode.PHASE:
			if element is Entity:
				return true
			if not element.pushable:
				continue
		return true
	return false


## Shared projectile-solid predicate. Living entities are deliberately
## handled separately by [method trace_projectile] because they are targets,
## not walls.
func is_projectile_solid(tile: Vector2i) -> bool:
	return _is_trace_solid(tile, false)


## Whether [param tile] stops a teleport ray. Teleportable elements never
## count as solid, so a crate or ground item on the ray does not stop it.
func is_ray_solid(tile: Vector2i) -> bool:
	return _is_trace_solid(tile, true)


static func is_teleportable_element(element: Base) -> bool:
	return element is Item or element is Crate or element is Corpse


func _is_trace_solid(tile: Vector2i, pass_teleportable: bool) -> bool:
	var terrain: TerrainData = get_terrain(tile)
	if terrain and (not terrain.walkable or terrain.blocks_sight):
		return true
	for element: Base in _get_cell(tile):
		if not is_instance_valid(element) or element is Entity:
			continue
		if pass_teleportable and is_teleportable_element(element):
			continue
		if not element.walkable or element.blocks_sight:
			return true
	return false


## Whether [param cell] reflects a reflectable projectile that stops
## there: its effective terrain is reflective, or a non-entity element
## standing there is. Consulted only at a trace's stopping cell (a
## blocked cell, or the cell of a hit entity handled by the reflection
## property), never for cells a projectile merely passes through.
func is_reflective_at(cell: Vector2i) -> bool:
	var terrain: TerrainData = get_terrain(cell)
	if terrain and terrain.reflective:
		return true
	for element: Base in get_elements_at(cell):
		if (is_instance_valid(element) and not (element is Entity)
				and element.reflective):
			return true
	return false


## Traces a ranged projectile without mutating the board or items. When
## a solid cell within range stops the trace, the result also carries
## that cell as "blocked"; reaching max range, hitting an entity, or a
## diagonal corner block sets no "blocked" key.
func trace_projectile(origin: Vector2i, direction: Vector2i,
		max_distance: int, shooter: Entity) -> Dictionary:
	var excluded: Array = []
	if is_instance_valid(shooter):
		excluded.append(shooter)
	return _trace_leg(origin, direction, max_distance, excluded)


## Traces a reflectable projectile without mutating the board or items:
## like [method trace_projectile], except that whenever a leg stops at a
## reflective cell ([method is_reflective_at]) or on a living entity with
## the reflection property, the projectile reverses along its incoming
## line instead of ending there, and the trace continues from that
## stopping point. The whole flight shares the single rolled
## [param max_distance] budget: every entered tile consumes one step and
## bouncing off a blocked face consumes one further step, so each bounce
## strictly shrinks the remaining budget and the trace always terminates,
## even between adjacent reflectors. The shooter is excluded only on the
## first leg, so a reflected projectile can travel back and hit them; a
## reflector entity is excluded on the leg leaving it.
##
## The result carries the usual "landing", "hit", "path" and final
## "blocked" (only when the last leg stopped at a solid cell), with
## "path" holding every leg's cells in flight order, plus "bounces": one
## dictionary per reversal, in order, with "entity" (the reflecting
## entity, or null), "blocked_cell" (the reflective cell bounced off, or
## [constant Vector2i.ZERO] for an entity), "cell" (the tile the
## projectile turned at) and "reflector_name". A bounce that exhausts
## the budget ends the flight at the reflector with no final hit or
## blocked cell.
func trace_reflecting_projectile(origin: Vector2i, direction: Vector2i,
		max_distance: int, shooter: Entity) -> Dictionary:
	var full_path: Array = [origin]
	var bounces: Array = []
	var result: Dictionary = {
		"landing": origin,
		"hit": null,
		"path": full_path,
		"bounces": bounces,
	}
	var normalized: Vector2i = Vector2i(
			int(direction.x > 0) - int(direction.x < 0),
			int(direction.y > 0) - int(direction.y < 0))
	if normalized == Vector2i.ZERO:
		return result
	var remaining: int = maxi(max_distance, 0)
	var current_origin: Vector2i = origin
	var current_direction: Vector2i = normalized
	var excluded: Array = []
	if is_instance_valid(shooter):
		excluded.append(shooter)
	while remaining > 0:
		var leg: Dictionary = _trace_leg(
				current_origin, current_direction, remaining, excluded)
		var leg_path: Array = leg.get("path", [])
		for leg_cell: Variant in leg_path.slice(1):
			# A leg leaving a blocked face starts on that face's cell, so
			# its first entered tile repeats the previous leg's landing;
			# keep the flight path free of consecutive repeats.
			if full_path.back() == leg_cell:
				continue
			full_path.append(leg_cell)
		var consumed: int = maxi(0, leg_path.size() - 1)
		var hit_target: Entity = leg.get("hit") as Entity
		var blocked_cell: Vector2i = leg.get("blocked", Vector2i.ZERO)
		var has_blocked: bool = leg.has("blocked")
		var entity_bounces: bool = (hit_target != null
				and hit_target.has_property_id(&"reflection"))
		var blocked_bounces: bool = (hit_target == null and has_blocked
				and is_reflective_at(blocked_cell))
		if not entity_bounces and not blocked_bounces:
			result["landing"] = leg.get("landing", current_origin)
			result["hit"] = hit_target
			if has_blocked:
				result["blocked"] = blocked_cell
			return result
		if blocked_bounces:
			# Reaching the blocked face itself costs a step, so a flight
			# between adjacent reflectors still spends budget on every
			# bounce and cannot loop forever at zero travel.
			consumed += 1
		remaining -= consumed
		var bounce: Dictionary = {
			"entity": hit_target if entity_bounces else null,
			"blocked_cell": blocked_cell if blocked_bounces else Vector2i.ZERO,
			"cell": leg.get("landing", current_origin),
			"reflector_name": _reflector_name_at(
					blocked_cell if blocked_bounces else leg.get("landing", current_origin),
					hit_target if entity_bounces else null),
		}
		bounces.append(bounce)
		if remaining <= 0:
			result["landing"] = leg.get("landing", current_origin)
			return result
		# The return leg starts at the reflector itself: for a blocked
		# face that is the blocked cell (so a caster standing on the
		# previous landing tile is stepped onto and hit), for an entity
		# the tile the flight entered to reach it.
		current_origin = blocked_cell if blocked_bounces else leg.get(
				"landing", current_origin)
		current_direction = -current_direction
		excluded = [hit_target] if entity_bounces else []
	return result


## Display name of the reflector at [param cell]: [param entity] when it
## is the bouncing entity, else the reflective terrain there, else the
## first reflective element standing there.
func _reflector_name_at(cell: Vector2i, entity: Entity) -> String:
	if entity:
		var entity_name: String = entity.get_display_name()
		return entity_name if not entity_name.is_empty() else String(entity.name)
	var terrain: TerrainData = get_terrain(cell)
	if terrain and terrain.reflective:
		return _terrain_display_name(terrain)
	for element: Base in get_elements_at(cell):
		if (is_instance_valid(element) and not (element is Entity)
				and element.reflective):
			return element.get_display_name()
	return "something"


## Display name for a terrain resource, falling back to its id.
static func _terrain_display_name(terrain: TerrainData) -> String:
	if terrain.name.is_empty():
		return String(terrain.id).replace("_", " ").capitalize()
	return terrain.name


## One straight projectile leg: the stepping of [method trace_projectile]
## with [param excluded_entities] (instead of only the shooter) skipped
## as targets. Excluded entities still occupy their cells in the path.
func _trace_leg(origin: Vector2i, direction: Vector2i, max_distance: int,
		excluded_entities: Array) -> Dictionary:
	var normalized: Vector2i = Vector2i(
			int(direction.x > 0) - int(direction.x < 0),
			int(direction.y > 0) - int(direction.y < 0))
	var result: Dictionary = {
		"landing": origin,
		"hit": null,
		"path": [origin],
	}
	if normalized == Vector2i.ZERO:
		return result
	var resolved_max: int = maxi(max_distance, 0)
	var previous: Vector2i = origin
	for step: int in resolved_max:
		var next_tile: Vector2i = previous + normalized
		if normalized.x != 0 and normalized.y != 0:
			var orthogonal_x: Vector2i = previous + Vector2i(normalized.x, 0)
			var orthogonal_y: Vector2i = previous + Vector2i(0, normalized.y)
			if is_projectile_solid(orthogonal_x) or is_projectile_solid(orthogonal_y):
				break
		if is_projectile_solid(next_tile):
			result["blocked"] = next_tile
			break
		var living_target: Entity = null
		for element: Base in get_elements_at(next_tile):
			if element is Entity:
				var candidate: Entity = element as Entity
				if (is_instance_valid(candidate)
						and not excluded_entities.has(candidate)
						and not candidate.is_dead):
					living_target = candidate
					break
		result.path.append(next_tile)
		result.landing = next_tile
		previous = next_tile
		if living_target:
			result.hit = living_target
			break
	return result


## Traces a teleport ray without mutating the board. Same stepping and
## diagonal no-corner-cutting rules as [method trace_projectile], but the
## ray passes through entities and teleportable elements. The origin tile
## is never included in the result.
func trace_ray(origin: Vector2i, direction: Vector2i, length: int,
		caster: Entity) -> Dictionary:
	var path: Array[Vector2i] = []
	var entities: Array[Entity] = []
	var elements: Array[Base] = []
	var result: Dictionary = {
		"path": path,
		"entities": entities,
		"elements": elements,
	}
	var normalized: Vector2i = Vector2i(
			int(direction.x > 0) - int(direction.x < 0),
			int(direction.y > 0) - int(direction.y < 0))
	if normalized == Vector2i.ZERO:
		return result
	var resolved_length: int = maxi(length, 0)
	var previous: Vector2i = origin
	for step: int in resolved_length:
		var next_tile: Vector2i = previous + normalized
		if normalized.x != 0 and normalized.y != 0:
			var orthogonal_x: Vector2i = previous + Vector2i(normalized.x, 0)
			var orthogonal_y: Vector2i = previous + Vector2i(0, normalized.y)
			if is_ray_solid(orthogonal_x) or is_ray_solid(orthogonal_y):
				break
		if is_ray_solid(next_tile):
			break
		path.append(next_tile)
		for element: Base in get_elements_at(next_tile):
			if not is_instance_valid(element):
				continue
			if element is Entity:
				var candidate: Entity = element as Entity
				if (candidate != caster and not candidate.is_dead
						and not entities.has(candidate)):
					entities.append(candidate)
			elif is_teleportable_element(element) and not elements.has(element):
				elements.append(element)
		previous = next_tile
	return result


## Every footprint origin in the board bounds where [param mover] could
## teleport to in [param level]: floored, unoccupied, not hazardous for the
## mover, and neither a path-avoided element nor stairs. The mover's own
## current footprint never qualifies.
## TODO(reachability): destinations need not be reachable from the mover.
func collect_teleport_origins(mover: Base, level: Level) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	if not is_instance_valid(mover) or not level:
		return result
	var current_origin: Vector2i = get_origin(mover)
	var bounds: Rect2i = get_bounds()
	for x: int in range(bounds.position.x, bounds.end.x):
		for y: int in range(bounds.position.y, bounds.end.y):
			var origin: Vector2i = Vector2i(x, y)
			if origin == current_origin:
				continue
			var qualifies: bool = true
			for cell: Vector2i in footprint_cells(origin, mover.tile_size):
				if not level.has_floor_tile(cell):
					qualifies = false
					break
				if _is_hazardous_cell_for_mover(mover, cell):
					qualifies = false
					break
				if is_cell_avoided(mover, cell):
					qualifies = false
					break
				var on_stairs: bool = false
				var on_trap_hole: bool = false
				for element: Base in _get_cell(cell):
					if element is Stairs:
						on_stairs = true
						break
					if (mover is Entity and element is Hole
							and (element as Hole).would_trap(mover as Entity)):
						on_trap_hole = true
						break
				if on_stairs or on_trap_hole:
					qualifies = false
					break
			if not qualifies:
				continue
			if not can_occupy(mover, origin, Helper.MoveMode.WALK):
				continue
			result.append(origin)
	return result


## Whether any element on [param cell] asks movers to route around it for
## [param mover]. Public wrapper over the pathfinding rule so teleport
## destinations can reuse it; non-entity movers avoid such elements too.
func is_cell_avoided(mover: Base, cell: Vector2i) -> bool:
	if not is_instance_valid(mover):
		return false
	if mover is Entity:
		return _is_path_avoided(mover as Entity, cell)
	for element: Base in _get_cell(cell):
		if element == mover or not is_instance_valid(element):
			continue
		if element.is_avoided_by_pathing(null):
			return true
	return false


## Whether landing [param mover] on [param cell] puts it on harmful terrain.
## Entities use the existing [method TerrainEffect.is_harmful_to] rule (so
## flying or immune entities are safe on lava); anything else treats damage
## terrain as hazardous.
func _is_hazardous_cell_for_mover(mover: Base, cell: Vector2i) -> bool:
	var terrain: TerrainData = get_terrain(cell)
	if not terrain:
		return false
	for effect: TerrainEffect in terrain.effects:
		if not effect:
			continue
		if mover is Entity:
			if effect.is_harmful_to(mover as Entity):
				return true
		elif effect is DamageEffect and (effect as DamageEffect).damage_type != null:
			return true
	return false


func can_occupy(mover: Base, origin: Vector2i, mode: Helper.MoveMode = Helper.MoveMode.WALK) -> bool:
	if not mover:
		return false
	# Single-tile movers are by far the common case; skip the footprint array.
	if mover.tile_size <= 1:
		return not is_tile_blocked(origin, mover, mode)
	for tile: Vector2i in footprint_cells(origin, mover.tile_size):
		if is_tile_blocked(tile, mover, mode):
			return false
	return true


## 8-way movement without corner-cutting. Pushable elements are reported as
## blocking; pushing is the job of the action that performs the move.
func can_step(mover: Base, dir: Vector2i, mode: Helper.MoveMode = Helper.MoveMode.WALK) -> bool:
	if not mover or dir == Vector2i.ZERO:
		return false
	var origin: Vector2i = get_origin(mover)
	if dir.x != 0 and dir.y != 0:
		return (can_occupy(mover, origin + Vector2i(dir.x, 0), mode) 
				and can_occupy(mover, origin + Vector2i(0, dir.y), mode) 
				and can_occupy(mover, origin + dir, mode))
	return can_occupy(mover, origin + dir, mode)


## Whether [param a] can attack [param b] from where it stands: the footprints
## must be adjacent, and diagonal contact must not be cut by a blocked corner.
## This is the attack-side counterpart of [method can_step]'s no-corner-cutting
## rule.
func can_reach_adjacent_attack(a: Base, b: Base) -> bool:
	if not a or not b:
		return false
	return _is_reachable_adjacent(get_origin(a), a.tile_size, get_origin(b), b.tile_size)


## Whether [param a] can strike [param b] with a weapon of [param reach]:
## adjacent contact (see [method can_reach_adjacent_attack]), or some
## attacker footprint cell in a straight line with some target footprint
## cell at distance 2..reach with a clear line (see
## [method reach_line_clear]). AI and path logic keep using the adjacent
## check; this is the reach-aware API for deliberate strikes.
## [param allow_breakable_target] is an opt-in for deliberate strikes
## against a target standing on a breakable structure cell (phasing,
## say): it lets that target cell be projectile solid when it is a
## breakable structure or damageable object. It defaults off, so AI, pathing and ordinary
## entity attacks against solid cells stay strict.
func can_reach_attack(a: Base, b: Base, reach: int,
		allow_breakable_target: bool = false) -> bool:
	if not a or not b:
		return false
	if can_reach_adjacent_attack(a, b):
		return true
	if reach <= 1:
		return false
	for a_cell: Vector2i in footprint_cells(get_origin(a), a.tile_size):
		for b_cell: Vector2i in footprint_cells(get_origin(b), b.tile_size):
			if reach_line_clear(a_cell, b_cell, reach,
					allow_breakable_target):
				return true
	return false


## Whether the straight line from [param from_cell] to [param to_cell]
## (one of the 8 directions, distance 1..[param reach]) is clear for a
## reach strike: every tile strictly between must not be projectile
## solid, and each diagonal step obeys the no-corner-cutting rule from
## [method trace_projectile]. Creatures in between do not block. With
## [param allow_breakable_target], the target cell itself may be a
## breakable structure (see [method is_breakable_structure]) even though
## it is projectile solid; tiles in between and corner tiles still must
## not be solid, so the structure ends its line.
func reach_line_clear(from_cell: Vector2i, to_cell: Vector2i,
		reach: int, allow_breakable_target: bool = false) -> bool:
	var delta: Vector2i = to_cell - from_cell
	if delta == Vector2i.ZERO:
		return false
	if not (delta.x == 0 or delta.y == 0 or absi(delta.x) == absi(delta.y)):
		return false
	var distance: int = maxi(absi(delta.x), absi(delta.y))
	if distance > maxi(reach, 0):
		return false
	var step_dir: Vector2i = Vector2i(
			int(delta.x > 0) - int(delta.x < 0),
			int(delta.y > 0) - int(delta.y < 0))
	if (is_projectile_solid(to_cell)
			and not (allow_breakable_target
					and (is_breakable_structure(to_cell)
					or get_damageable_object_at(to_cell) != null))):
		return false
	var previous: Vector2i = from_cell
	for step_index: int in range(distance):
		var next_tile: Vector2i = previous + step_dir
		if step_dir.x != 0 and step_dir.y != 0:
			if (is_projectile_solid(previous + Vector2i(step_dir.x, 0))
					or is_projectile_solid(previous + Vector2i(0, step_dir.y))):
				return false
		if step_index < distance - 1 and is_projectile_solid(next_tile):
			return false
		previous = next_tile
	return true


const HAZARD_MOVE_COST_MULTIPLIER: float = 10.0


func get_step_cost(mover: Base, cell: Vector2i) -> float:
	var terrain: TerrainData = get_terrain(cell)
	if not terrain:
		return 1.0
	var cost: float = terrain.move_cost
	if mover is Entity and not terrain.effects.is_empty():
		var entity: Entity = mover as Entity
		for effect: TerrainEffect in terrain.effects:
			if effect and effect.is_harmful_to(entity):
				cost *= HAZARD_MOVE_COST_MULTIPLIER
				break
	return cost


func blocks_sight(tile: Vector2i) -> bool:
	var terrain: TerrainData = get_terrain(tile)
	if terrain and terrain.blocks_sight:
		return true
	# Untyped iteration + validity guard as a second line of defence behind
	# _prune_cell: assigning a freed instance to a typed loop variable is
	# itself an error, so the check must happen on the Variant first.
	for element: Variant in _get_cell(tile):
		if not is_instance_valid(element):
			continue
		if (element as Base).blocks_sight:
			return true
	return false


## Whether [param cell] lies inside the blast [param shape] of the given
## [param radius] around [param centre]: Chebyshev distance for
## [constant Helper.AreaShape.SQUARE], centre-to-centre Euclidean distance
## for [constant Helper.AreaShape.CIRCLE]. Pure metric, no propagation.
static func is_in_area_shape(centre: Vector2i, cell: Vector2i, radius: int,
		shape: Helper.AreaShape) -> bool:
	var delta: Vector2i = cell - centre
	var resolved_radius: int = maxi(radius, 0)
	match shape:
		Helper.AreaShape.CIRCLE:
			return (delta.x * delta.x + delta.y * delta.y
					<= resolved_radius * resolved_radius)
		_:
			return maxi(absi(delta.x), absi(delta.y)) <= resolved_radius


## Every cell a blast centred on [param centre] affects: the cells inside
## the [param shape] metric that the blast can reach through open space.
## Breadth-first from the centre in [constant NEIGHBOURS] order: the centre
## always expands (even when sight-blocking, so a blast against a wall
## face affects its reachable neighbours), expansion continues only
## through cells that do not block sight, solid cells inside the shape are
## included (they take the damage) but do not propagate further, and
## diagonal steps obey the no-corner-cutting rule. Radius 0 affects only
## the centre. Aim previews and blast resolution both call this, so what
## is previewed is exactly what is resolved.
func area_cells(centre: Vector2i, radius: int,
		shape: Helper.AreaShape) -> Array[Vector2i]:
	var result: Array[Vector2i] = [centre]
	var visited: Dictionary[Vector2i, bool] = {centre: true}
	var queue: Array[Vector2i] = [centre]
	var queue_index: int = 0
	while queue_index < queue.size():
		var current: Vector2i = queue[queue_index]
		queue_index += 1
		for direction: Vector2i in NEIGHBOURS:
			var next_cell: Vector2i = current + direction
			if visited.has(next_cell):
				continue
			if not is_in_area_shape(centre, next_cell, radius, shape):
				continue
			if direction.x != 0 and direction.y != 0:
				if (blocks_sight(current + Vector2i(direction.x, 0))
						or blocks_sight(current + Vector2i(0, direction.y))):
					continue
			visited[next_cell] = true
			result.append(next_cell)
			if not blocks_sight(next_cell):
				queue.append(next_cell)
	return result


## Every element currently registered with the board.
func get_all_elements() -> Array[Base]:
	if _prune_origins_and_entities() > 0:
		push_warning(
				"Board: pruned freed element(s) from the origins registry; "
				+ "a free path skipped unregister().")
	var result: Array[Base] = []
	result.assign(_origins.keys())
	return result


## Returns the gap between two footprints in tiles. A gap of zero on both axes
## means the footprints touch (or overlap).
static func footprint_gap(a_origin: Vector2i, a_size: int, b_origin: Vector2i,
		b_size: int) -> Vector2i:
	var _a_size: int = maxi(a_size, 1)
	var _b_size: int = maxi(b_size, 1)
	return Vector2i(
			maxi(maxi(b_origin.x - a_origin.x - _a_size, a_origin.x - b_origin.x - _b_size), 0),
			maxi(maxi(b_origin.y - a_origin.y - _a_size, a_origin.y - b_origin.y - _b_size), 0))


static func footprints_overlap(a_origin: Vector2i, a_size: int, b_origin: Vector2i,
		b_size: int) -> bool:
	var _a_size: int = maxi(a_size, 1)
	var _b_size: int = maxi(b_size, 1)
	return (a_origin.x < b_origin.x + _b_size 
			and b_origin.x < a_origin.x + _a_size 
			and a_origin.y < b_origin.y + _b_size 
			and b_origin.y < a_origin.y + _a_size)


## Whether the two elements touch, including diagonally, without overlapping.
func is_footprints_adjacent(a: Base, b: Base) -> bool:
	if not a or not b:
		return false
	var a_origin: Vector2i = get_origin(a)
	var b_origin: Vector2i = get_origin(b)
	if footprints_overlap(a_origin, a.tile_size, b_origin, b.tile_size):
		return false
	return footprint_gap(a_origin, a.tile_size, b_origin, b.tile_size) == Vector2i.ZERO


## Distance in tiles between the closest cells of two footprints. Overlapping
## footprints have a distance of zero.
static func footprint_distance(a_origin: Vector2i, a_size: int, b_origin: Vector2i,
		b_size: int) -> int:
	var gap: Vector2i = footprint_gap(a_origin, a_size, b_origin, b_size)
	if footprints_overlap(a_origin, a_size, b_origin, b_size):
		return 0
	return maxi(gap.x, gap.y)


## Whether the straight line between two tile centres crosses a sight-blocking
## element. Tiles are unit squares around their centres, and the segment is
## checked against every tile it enters, including a tile it only clips the
## corner of. When the line passes exactly through a corner shared by four
## tiles, the two side tiles count too: either one blocking blocks the
## diagonal, the same no-corner-cutting rule as [method can_step]. The
## endpoints themselves are ignored, so a wall the observer is standing on
## does not hide everything and a wall looked at is still seen.
func has_line_of_sight(from_tile: Vector2i, to_tile: Vector2i) -> bool:
	if from_tile == to_tile:
		return true
	var step_x: int = 1 if to_tile.x > from_tile.x else -1
	var step_y: int = 1 if to_tile.y > from_tile.y else -1
	var remaining_x: int = absi(to_tile.x - from_tile.x)
	var remaining_y: int = absi(to_tile.y - from_tile.y)
	var current_tile: Vector2i = from_tile
	# Indices of the next vertical and horizontal grid boundaries the segment
	# crosses. Their crossing parameters are (2k - 1) / (2 * remaining) along
	# the segment, compared below with integer cross-multiplication so exact
	# corner crossings (ties) are detected reliably.
	var next_x_boundary: int = 1
	var next_y_boundary: int = 1
	while current_tile != to_tile:
		var crosses_x: bool = next_x_boundary <= remaining_x
		var crosses_y: bool = next_y_boundary <= remaining_y
		if crosses_x and crosses_y:
			var x_cross: int = (2 * next_x_boundary - 1) * remaining_y
			var y_cross: int = (2 * next_y_boundary - 1) * remaining_x
			if x_cross < y_cross:
				current_tile.x += step_x
				next_x_boundary += 1
				if current_tile != to_tile and blocks_sight(current_tile):
					return false
			elif y_cross < x_cross:
				current_tile.y += step_y
				next_y_boundary += 1
				if current_tile != to_tile and blocks_sight(current_tile):
					return false
			else:
				# The segment passes through the corner between the current
				# tile and the diagonal one, touching both side tiles.
				var side_x_tile: Vector2i = Vector2i(
						current_tile.x + step_x, current_tile.y)
				var side_y_tile: Vector2i = Vector2i(
						current_tile.x, current_tile.y + step_y)
				if blocks_sight(side_x_tile) or blocks_sight(side_y_tile):
					return false
				current_tile += Vector2i(step_x, step_y)
				next_x_boundary += 1
				next_y_boundary += 1
				if current_tile != to_tile and blocks_sight(current_tile):
					return false
		elif crosses_x:
			current_tile.x += step_x
			next_x_boundary += 1
			if current_tile != to_tile and blocks_sight(current_tile):
				return false
		elif crosses_y:
			current_tile.y += step_y
			next_y_boundary += 1
			if current_tile != to_tile and blocks_sight(current_tile):
				return false
		else:
			break
	return true


## A* path between footprint origins. Returns the tiles to walk through,
## excluding the start and including the destination. [param options] bundles
## the knowledge, harmful-terrain and partial-route settings; a null value uses
## the board's shared default options.
func find_path(mover: Base, destination: Vector2i,
		mode: Helper.MoveMode = Helper.MoveMode.WALK,
		options: PathOptions = null) -> Array[Vector2i]:
	if not mover:
		return []
	var start: Vector2i = get_origin(mover)
	if start == destination:
		return []
	return _find_path(
			mover, start, destination, mode, false, 1,
			_options_or_default(options))


## A* path to any tile from which [param mover] is adjacent to [param target].
## Options match [method find_path].
func find_path_to_adjacent(mover: Base, target: Base,
		mode: Helper.MoveMode = Helper.MoveMode.WALK,
		options: PathOptions = null) -> Array[Vector2i]:
	if not mover or not target:
		return []
	var start: Vector2i = get_origin(mover)
	if can_reach_adjacent_attack(mover, target):
		return []
	return _find_path(
			mover, start, get_origin(target), mode, true, target.tile_size,
			_options_or_default(options))


## Shared options for callers that pass none. Lazily created so the AI's
## per-tick path calls do not allocate, and never mutated.
func _options_or_default(options: PathOptions) -> PathOptions:
	if options:
		return options
	if not _default_path_options:
		_default_path_options = PathOptions.new()
	return _default_path_options


func _find_path(mover: Base, start: Vector2i, target: Vector2i, mode: Helper.MoveMode,
		stop_adjacent: bool, target_size: int,
		options: PathOptions) -> Array[Vector2i]:
	var open_tiles: Array[Vector2i] = []
	var open_scores: Array[float] = []
	var closed: Dictionary[Vector2i, bool] = {}
	var came_from: Dictionary[Vector2i, Vector2i] = {}
	var g_score: Dictionary[Vector2i, float] = {start: 0.0}
	var min_tile: Vector2i = Vector2i.ZERO
	var max_tile: Vector2i = Vector2i.ZERO
	var best: Vector2i = start
	var best_distance: float = _heuristic(start, target)
	if _has_bounds:
		var bounds: Rect2i = get_bounds()
		var margin: Vector2i = Vector2i(PATH_BOUNDS_MARGIN, PATH_BOUNDS_MARGIN)
		min_tile = bounds.position - margin
		max_tile = bounds.end - Vector2i.ONE + margin
	_heap_push(open_tiles, open_scores, start, _heuristic(start, target))
	var found: Vector2i = start
	var has_found: bool = false
	var search_limit: int = 4096
	# Adjacent-stop searches have no destination tile to exempt.
	var exempt_destination: bool = options.exempt_destination and not stop_adjacent
	# Per-search memoization: expansions re-check the same tiles from many
	# parents, and the board cannot change during one search, so occupancy
	# verdicts (keyed by origin + harmful-flag, the only varying input)
	# and terrain step costs are computed once per tile per search.
	var occupy_cache: Dictionary[Vector3i, bool] = {}
	var step_cost_cache: Dictionary[Vector2i, float] = {}
	while not open_tiles.is_empty() and search_limit > 0:
		search_limit -= 1
		var current: Vector2i = _heap_pop(open_tiles, open_scores)
		if closed.has(current):
			continue
		closed[current] = true
		var current_distance: float = _heuristic(current, target)
		if (current_distance < best_distance
				or (is_equal_approx(current_distance, best_distance)
						and g_score.get(current, INF) < g_score.get(best, INF))):
			best = current
			best_distance = current_distance
		if stop_adjacent:
			if current != start and _is_adjacent_to(current, mover.tile_size, target,
					target_size):
				found = current
				has_found = true
				break
		elif current == target:
			found = current
			has_found = true
			break
		for dir: Vector2i in NEIGHBOURS:
			var next: Vector2i = current + dir
			if _has_bounds and (next.x < min_tile.x or next.x > max_tile.x
					or next.y < min_tile.y or next.y > max_tile.y):
				continue
			if not _can_step_from(
					mover, current, dir, mode, options,
					target, exempt_destination, occupy_cache):
				continue
			var base_step_cost: float = (
					1.4142135 if dir.x != 0 and dir.y != 0 else 1.0)
			var terrain_cost: float = 1.0
			if not (options.memory_only and not options.visible_tiles.has(next)):
				if step_cost_cache.has(next):
					terrain_cost = step_cost_cache[next]
				else:
					terrain_cost = get_step_cost(mover, next)
					step_cost_cache[next] = terrain_cost
			var step_cost: float = terrain_cost * base_step_cost
			var tentative: float = g_score.get(current, INF) + step_cost
			if tentative >= g_score.get(next, INF):
				continue
			came_from[next] = current
			g_score[next] = tentative
			_heap_push(open_tiles, open_scores, next,
					tentative + _heuristic(next, target))
	if not has_found:
		if not options.allow_partial or best == start:
			return []
		found = best
	var path: Array[Vector2i] = []
	var node: Vector2i = found
	while node != start:
		path.push_front(node)
		if not came_from.has(node):
			return []
		node = came_from[node]
	return path


## Binary min-heap helpers. Entries can be duplicated; the A* closed set filters
## the stale ones. Scores are kept in a parallel array so the heap never has to
## compare composite objects.
func _heap_push(tiles: Array[Vector2i], scores: Array[float], tile: Vector2i,
		score: float) -> void:
	tiles.append(tile)
	scores.append(score)
	var index: int = tiles.size() - 1
	while index > 0:
		var parent: int = (index - 1) >> 1
		if scores[parent] <= scores[index]:
			break
		_heap_swap(tiles, scores, parent, index)
		index = parent


func _heap_pop(tiles: Array[Vector2i], scores: Array[float]) -> Vector2i:
	var top: Vector2i = tiles[0]
	var last_tile: Vector2i = tiles.pop_back()
	var last_score: float = scores.pop_back()
	if tiles.is_empty():
		return top
	tiles[0] = last_tile
	scores[0] = last_score
	var index: int = 0
	var count: int = tiles.size()
	while true:
		var left: int = (index << 1) + 1
		if left >= count:
			break
		var right: int = left + 1
		var smallest: int = left
		if right < count and scores[right] < scores[left]:
			smallest = right
		if scores[index] <= scores[smallest]:
			break
		_heap_swap(tiles, scores, index, smallest)
		index = smallest
	return top


func _heap_swap(tiles: Array[Vector2i], scores: Array[float], a: int, b: int) -> void:
	var tile: Vector2i = tiles[a]
	tiles[a] = tiles[b]
	tiles[b] = tile
	var score: float = scores[a]
	scores[a] = scores[b]
	scores[b] = score


func _can_step_from(mover: Base, from: Vector2i, dir: Vector2i,
		mode: Helper.MoveMode, options: PathOptions,
		exempt_origin: Vector2i, exempt_destination: bool,
		occupy_cache: Dictionary[Vector3i, bool] = {}) -> bool:
	if dir == Vector2i.ZERO:
		return false
	if dir.x != 0 and dir.y != 0:
		return (_can_occupy_for_path(
						mover, from + Vector2i(dir.x, 0), mode, options, false,
						exempt_origin, exempt_destination, occupy_cache)
				and _can_occupy_for_path(
						mover, from + Vector2i(0, dir.y), mode, options, false,
						exempt_origin, exempt_destination, occupy_cache)
				and _can_occupy_for_path(
						mover, from + dir, mode, options, true,
						exempt_origin, exempt_destination, occupy_cache))
	return _can_occupy_for_path(
			mover, from + dir, mode, options, true,
			exempt_origin, exempt_destination, occupy_cache)


func _can_occupy_for_path(mover: Base, origin: Vector2i,
		mode: Helper.MoveMode, options: PathOptions, check_harmful: bool,
		exempt_origin: Vector2i, exempt_destination: bool,
		occupy_cache: Dictionary[Vector3i, bool] = {}) -> bool:
	# The cache is per search (see [_find_path]): mover, mode, options and
	# the exemption are constant within it, so origin + harmful flag is a
	# complete key. An empty cache (direct calls) simply never stores.
	var cache_key: Vector3i = Vector3i(
			origin.x, origin.y, 1 if check_harmful else 0)
	if occupy_cache.has(cache_key):
		return occupy_cache[cache_key]
	var result: bool = _can_occupy_for_path_uncached(
			mover, origin, mode, options, check_harmful,
			exempt_origin, exempt_destination)
	occupy_cache[cache_key] = result
	return result


func _can_occupy_for_path_uncached(mover: Base, origin: Vector2i,
		mode: Helper.MoveMode, options: PathOptions, check_harmful: bool,
		exempt_origin: Vector2i, exempt_destination: bool) -> bool:
	# Footprint cells are generated inline rather than via
	# [method footprint_cells]: this runs per neighbour per A* expansion, so
	# per-call array allocation dominated chase pathfinding.
	var _size: int = maxi(mover.tile_size, 1)
	for _offset_x: int in _size:
		for _offset_y: int in _size:
			var cell: Vector2i = origin + Vector2i(_offset_x, _offset_y)
			if (not options.known_tiles.is_empty()
					and not options.known_tiles.has(cell)):
				return false
			if _is_tile_blocked_for_path(cell, mover, mode, options):
				return false
			# Memory-only planning assumes unseen cells open, so the real
			# board's avoided elements and harmful terrain must not leak
			# into the route.
			var memory_planned: bool = (
					options.memory_only and not options.visible_tiles.has(cell))
			# check_harmful marks the cell being entered rather than a
			# corner-cutting neighbour, so it also guards path avoidance.
			if (options.avoid_path_elements and mover is Entity and check_harmful
					and not memory_planned
					and not (exempt_destination and origin == exempt_origin)
					and _is_path_avoided(mover as Entity, cell)):
				return false
			if (options.avoid_harmful and check_harmful
					and mover is Entity and not memory_planned):
				var terrain: TerrainData = get_terrain(cell)
				if terrain:
					for effect: TerrainEffect in terrain.effects:
						if effect and effect.is_harmful_to(mover as Entity):
							return false
	return true


func _is_tile_blocked_for_path(tile: Vector2i, mover: Base,
		mode: Helper.MoveMode, options: PathOptions) -> bool:
	if ((options.memory_only or not options.known_blocked_modes.is_empty())
			and not options.visible_tiles.has(tile)):
		var blocked_modes: int = options.known_blocked_modes.get(tile, 0)
		return (blocked_modes & (1 << int(mode))) != 0
	return is_tile_blocked(tile, mover, mode, options.unseen_invisible_blockers)


## Whether any element on [param cell] asks pathfinding to route around it for
## [param mover]. Concealed elements are ignored for playable movers, so path
## planning cannot reveal them.
func _is_path_avoided(mover: Entity, cell: Vector2i) -> bool:
	for element: Base in _get_cell(cell):
		if element == mover or not is_instance_valid(element):
			continue
		if mover.is_playable and element.concealed:
			continue
		if element.is_avoided_by_pathing(mover):
			return true
	return false


func _is_adjacent_to(origin: Vector2i, size: int, target_origin: Vector2i,
		target_size: int) -> bool:
	return _is_reachable_adjacent(origin, size, target_origin, target_size)


## Adjacency that respects the no-corner-cutting rule: a diagonal touch is only
## reachable when both orthogonal tiles between the footprints are free.
func _is_reachable_adjacent(a_origin: Vector2i, a_size: int, b_origin: Vector2i,
		b_size: int) -> bool:
	if footprints_overlap(a_origin, a_size, b_origin, b_size):
		return false
	if footprint_gap(a_origin, a_size, b_origin, b_size) != Vector2i.ZERO:
		return false
	for cell: Vector2i in footprint_cells(a_origin, a_size):
		for other: Vector2i in footprint_cells(b_origin, b_size):
			var delta: Vector2i = other - cell
			if delta == Vector2i.ZERO or absi(delta.x) > 1 or absi(delta.y) > 1:
				continue
			if delta.x != 0 and delta.y != 0:
				if (is_tile_blocked(cell + Vector2i(delta.x, 0)) 
						or is_tile_blocked(cell + Vector2i(0, delta.y))):
					continue
			return true
	return false


func _heuristic(from: Vector2i, to: Vector2i) -> float:
	var dx: int = absi(from.x - to.x)
	var dy: int = absi(from.y - to.y)
	return maxi(dx, dy) + (1.4142135 - 1.0) * mini(dx, dy)


func _update_cells(element: Base, origin: Vector2i) -> void:
	for tile: Vector2i in footprint_cells(origin, element.tile_size):
		var elements: Array[Base]
		if _cells.has(tile):
			elements = _cells[tile]
		else:
			elements = []
			_cells[tile] = elements
		if not elements.has(element):
			elements.append(element)
		_grow_bounds(tile)


func _remove_cells(element: Base, origin: Vector2i) -> void:
	for tile: Vector2i in footprint_cells(origin, element.tile_size):
		if not _cells.has(tile):
			continue
		var elements: Array[Base] = _cells[tile]
		elements.erase(element)
		if elements.is_empty():
			_cells.erase(tile)
		else:
			_cells[tile] = elements


func _grow_bounds(tile: Vector2i) -> void:
	if not _has_bounds:
		_bounds = Rect2i(tile, Vector2i.ONE)
		_has_bounds = true
		return
	# expand() treats its point as the exclusive end, so grow to both
	# corners of the tile or the maximum row and column are lost.
	_bounds = _bounds.expand(tile).expand(tile + Vector2i.ONE)


func _on_element_state_changed(element: Base) -> void:
	if not _origins.has(element):
		return
	for tile: Vector2i in footprint_cells(_origins[element], element.tile_size):
		tile_changed.emit(tile)
