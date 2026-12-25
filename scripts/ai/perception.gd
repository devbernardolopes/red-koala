class_name Perception
extends RefCounted

## Answers "what can this entity see?" using the board index.
##
## Sight uses the same square field of view as the fog of war. Walls and closed
## doors block line of sight; items, goals and entities do not. Invisible
## targets are only visible to observers with Property see_invisible, or to
## observers that have touch-sensed them. Blindness reduces sight to the
## observer's own footprint and overrides see_invisible.

var board: Board = null


func _init(_board: Board = null) -> void:
	board = _board


func _board_for(actor: Entity) -> Board:
	if is_instance_valid(actor):
		var actor_level: Level = Level.of(actor)
		if actor_level and actor_level.board:
			return actor_level.board
	return board


## Every other entity the observer can currently see.
func visible_entities(observer: Entity) -> Array[Entity]:
	var result: Array[Entity] = []
	var resolved_board: Board = _board_for(observer)
	if not resolved_board or not is_instance_valid(observer):
		return result
	for target: Entity in resolved_board.get_entities():
		if not target or target == observer or target.is_dead:
			continue
		if can_see(observer, target):
			result.append(target)
	return result


## Visible entities that belong to an opposing team.
func visible_hostiles(observer: Entity) -> Array[Entity]:
	var result: Array[Entity] = []
	for target: Entity in visible_entities(observer):
		if Helper.are_hostile(observer, target):
			result.append(target)
	return result


## Closest visible hostile, or null when there is none.
func nearest_hostile(observer: Entity) -> Entity:
	var nearest: Entity = null
	var nearest_distance: int = 0
	for target: Entity in visible_hostiles(observer):
		var distance: int = _distance(observer, target)
		if not nearest or distance < nearest_distance:
			nearest = target
			nearest_distance = distance
	return nearest


## The square FOV radius [param observer] actually sights with. Blindness
## collapses it to zero, meaning only the observer's own footprint is seen.
func effective_fov_radius(observer: Entity) -> int:
	if not is_instance_valid(observer):
		return 0
	if _is_blind(observer):
		return 0
	return maxi(observer.fov, 1)


func _is_blind(observer: Entity) -> bool:
	return is_instance_valid(observer) and observer.has_property_id(&"blindness")


func _footprint_tiles(observer: Entity, resolved_board: Board) -> Array[Vector2i]:
	return Board.footprint_cells(
			resolved_board.get_origin(observer), observer.tile_size)


## Whether [param observer] knows [param target] is present by touch: it has
## bumped into the target before and the target is still within touch reach.
## Touch knowledge is independent of sight, so it also works while blind.
func can_touch_sense(observer: Entity, target: Entity) -> bool:
	var resolved_board: Board = _board_for(observer)
	if (not resolved_board or not is_instance_valid(observer)
			or not is_instance_valid(target)):
		return false
	if target == observer or target.is_dead:
		return false
	if not target.is_touch_sensed_by(observer):
		return false
	return resolved_board.can_reach_adjacent_attack(observer, target)


func can_see(observer: Entity, target: Entity) -> bool:
	var resolved_board: Board = _board_for(observer)
	if (not resolved_board or not is_instance_valid(observer)
			or not is_instance_valid(target)):
		return false
	if target == observer:
		return false
	var target_origin: Vector2i = resolved_board.get_origin(target)
	if _is_blind(observer):
		var target_cells: Array[Vector2i] = Board.footprint_cells(
				target_origin, target.tile_size)
		# Blindness overrides see_invisible: only entities sharing the
		# observer's own footprint can be seen.
		var observer_cells: Array[Vector2i] = _footprint_tiles(
				observer, resolved_board)
		for cell: Vector2i in target_cells:
			if observer_cells.has(cell):
				return true
		return false
	if (target.is_invisible
			and not observer.has_property_id(&"see_invisible")
			and not target.is_touch_sensed_by(observer)):
		return false
	# Sight starts at the observer's centre tile and succeeds when any cell of
	# the target's footprint is visible. Single-tile entities behave as before.
	var observer_center: Vector2i = Board.footprint_center(
			resolved_board.get_origin(observer), observer.tile_size)
	var fov_size: int = effective_fov_radius(observer)
	# Single-tile pairs (the overwhelming common case, and the hot one:
	# every brain tick tests every other entity) skip the footprint
	# allocation entirely; the far reject below is the same square test
	# the general loop performs per cell.
	if observer.tile_size <= 1 and target.tile_size <= 1:
		var single_delta: Vector2i = target_origin - observer_center
		return (absi(single_delta.x) <= fov_size
				and absi(single_delta.y) <= fov_size
				and resolved_board.has_line_of_sight(
						observer_center, target_origin))
	for cell: Vector2i in Board.footprint_cells(target_origin, target.tile_size):
		var delta: Vector2i = cell - observer_center
		if ((absi(delta.x) <= fov_size and absi(delta.y) <= fov_size)
				and resolved_board.has_line_of_sight(observer_center, cell)):
			return true
	return false


## Tiles the observer can currently see, in field of view and line of sight.
func visible_tiles(observer: Entity) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var resolved_board: Board = _board_for(observer)
	if not resolved_board or not is_instance_valid(observer):
		return result
	if _is_blind(observer):
		return _footprint_tiles(observer, resolved_board)
	var center: Vector2i = resolved_board.get_origin(observer)
	var size: int = effective_fov_radius(observer)
	var footprint_center: Vector2i = Board.footprint_center(
			center, observer.tile_size)
	# The loop bounds already walk the square around the origin; the
	# in-FOV delta is checked inline (blindness was settled above) so no
	# per-tile helper call re-resolves the board or the observer's
	# properties.
	for x: int in range(center.x - size, center.x + size + 1):
		for y: int in range(center.y - size, center.y + size + 1):
			var tile: Vector2i = Vector2i(x, y)
			var delta: Vector2i = tile - footprint_center
			if ((absi(delta.x) <= size and absi(delta.y) <= size)
					and resolved_board.has_line_of_sight(center, tile)
					and not resolved_board.blocks_sight(tile)):
				result.append(tile)
	return result


## Whether [param target]'s origin tile is among the tiles [param observer]
## can currently see. Both entities must share a board (and a level when
## both are placed in one); this is the check the turn manager uses to pace
## CPU turns and the first half of party visibility for floating labels.
func is_origin_in_visible_tiles(observer: Entity, target: Entity) -> bool:
	var resolved_board: Board = _board_for(observer)
	if (not resolved_board or not is_instance_valid(observer)
			or not is_instance_valid(target)):
		return false
	if _board_for(target) != resolved_board:
		return false
	var observer_level: Level = Level.of(observer)
	var target_level: Level = Level.of(target)
	if observer_level and target_level and observer_level != target_level:
		return false
	return visible_tiles(observer).has(resolved_board.get_origin(target))


## Tiles lit by [param observer], including the first sight-blocking tile.
func lit_tiles(observer: Entity) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var resolved_board: Board = _board_for(observer)
	if not resolved_board or not is_instance_valid(observer):
		return result
	if _is_blind(observer):
		return _footprint_tiles(observer, resolved_board)
	var origin: Vector2i = resolved_board.get_origin(observer)
	var center: Vector2i = Board.footprint_center(origin, observer.tile_size)
	var size: int = effective_fov_radius(observer)
	# Loop bounds are exactly the FOV square around the centre and
	# blindness returned above, so the per-tile in-FOV check is inlined
	# away: only line of sight decides each tile.
	for x: int in range(center.x - size, center.x + size + 1):
		for y: int in range(center.y - size, center.y + size + 1):
			var tile: Vector2i = Vector2i(x, y)
			if resolved_board.has_line_of_sight(center, tile):
				result.append(tile)
	return result


## Current FOV remains square. Directional shapes will replace only this
## predicate, keeping entity sight, lighting and fog in agreement.
func is_tile_in_fov(observer: Entity, tile: Vector2i) -> bool:
	var resolved_board: Board = _board_for(observer)
	if not resolved_board or not is_instance_valid(observer):
		return false
	if _is_blind(observer):
		return _footprint_tiles(observer, resolved_board).has(tile)
	var center: Vector2i = Board.footprint_center(
			resolved_board.get_origin(observer), observer.tile_size)
	var delta: Vector2i = tile - center
	var size: int = effective_fov_radius(observer)
	return absi(delta.x) <= size and absi(delta.y) <= size


func _distance(observer: Entity, target: Entity) -> int:
	var resolved_board: Board = _board_for(observer)
	if not resolved_board:
		return 0
	return Board.footprint_distance(resolved_board.get_origin(observer),
			observer.tile_size, resolved_board.get_origin(target),
			target.tile_size)
