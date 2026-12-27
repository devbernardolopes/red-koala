@tool
extends EntityActionTask

## Finds the nearest desired item the agent can currently see and makes
## its tile the blackboard destination. “Desired” is exactly
## [member Entity.auto_take]: stepping onto the tile collects it for free
## through the action layer, so gathering needs no extra take action.
## Only visible tiles are scanned — the agent never routes to items it
## cannot see. Candidates are path-checked nearest-first (at most
## [member max_path_checks] searches) and the found path is cached for
## [StepTowardDestination]. Free: spends no action. Fails when nothing
## desired is visible and reachable, so the parent falls through to
## patrol or wandering (which is also how search broadens).


@export_range(1, 8, 1) var max_path_checks: int = 3


func _generate_name() -> String:
	return "Select desired item"


func _tick(_delta: float) -> Status:
	var entity: Entity = _entity()
	var board: Board = _board()
	var perception: Perception = _perception()
	if not entity or not board or not perception or entity.is_dead:
		return FAILURE
	if (entity.auto_take.is_empty() or not entity.can_take()
			or not entity.can_reach_ground()):
		return FAILURE
	var origin: Vector2i = board.get_origin(entity)
	var mode: Helper.MoveMode = entity.get_move_mode()
	var candidates: Array[Item] = []
	for tile: Vector2i in perception.visible_tiles(entity):
		for element: Base in board.get_elements_at(tile):
			if not element is Item:
				continue
			var item: Item = element as Item
			var item_data: ItemData = item.get_item_data()
			if item.is_equipped or not item_data:
				continue
			if not entity.auto_take.has(item_data):
				continue
			candidates.append(item)
	var by_distance: Callable = func(a: Item, b: Item) -> bool:
		return _tile_distance(board, origin, a) < _tile_distance(board, origin, b)
	candidates.sort_custom(by_distance)
	var checks: int = 0
	for item: Item in candidates:
		var item_origin: Vector2i = board.get_origin(item)
		if item_origin == origin:
			_set_destination(item_origin, [])
			return SUCCESS
		if checks >= max_path_checks:
			break
		checks += 1
		var path: Array[Vector2i] = board.find_path(entity, item_origin, mode)
		if path.is_empty():
			continue
		_set_destination(item_origin, path)
		return SUCCESS
	return FAILURE


func _tile_distance(board: Board, origin: Vector2i, item: Item) -> int:
	var item_origin: Vector2i = board.get_origin(item)
	var delta: Vector2i = item_origin - origin
	return maxi(absi(delta.x), absi(delta.y))


## Stores [param destination] as the current goal. A pre-found [param path]
## (possibly empty when already standing on the item) seeds the step
## task's cache so it does not replan.
func _set_destination(destination: Vector2i, path: Array) -> void:
	blackboard.set_var(BrainBlackboard.DESTINATION_ORIGIN, destination)
	blackboard.set_var(BrainBlackboard.HAS_DESTINATION, true)
	blackboard.set_var(BrainBlackboard.DESTINATION_PATH, path)
	blackboard.set_var(BrainBlackboard.DESTINATION_PATH_ORIGIN, destination)
	blackboard.set_var(BrainBlackboard.DESTINATION_PATH_FAIL_TICKS, 0)
