@tool
extends EntityActionTask

## Picks the next [PatrolPoint] of the brain's circuit
## ([member BrainComponent.circuit_id]) as the blackboard destination,
## advancing the circuit index and awarding a lap when it wraps past the
## last point. Points resolve once (cached on the blackboard; starting at
## the point nearest the agent) from every marker in the level sharing
## the circuit id, ordered by their authored order. Unreachable points
## are skipped within the same call — the picker tries each remaining
## point once and seeds the destination path cache with the survivor.
## Free: spends no action. Fails when the brain names no circuit, the
## level holds no matching points, or none is reachable.


func _generate_name() -> String:
	return "Pick circuit destination"


func _tick(_delta: float) -> Status:
	var entity: Entity = _entity()
	var board: Board = _board()
	if not entity or not board or entity.is_dead:
		return FAILURE
	var brain: BrainComponent = entity.brain as BrainComponent
	if not brain or brain.circuit_id.is_empty():
		return FAILURE
	var points: Array = _resolve_points(entity, board, brain.circuit_id)
	if points.is_empty():
		return FAILURE
	var index: int = blackboard.get_var(
			BrainBlackboard.CIRCUIT_INDEX, 0, false)
	var laps: int = brain.circuit_laps
	var origin: Vector2i = board.get_origin(entity)
	var mode: Helper.MoveMode = entity.get_move_mode()
	for _attempt: int in points.size():
		var candidate: Vector2i = points[index]
		index = (index + 1) % points.size()
		if index == 0 and points.size() > 1:
			laps += 1
		if candidate == origin:
			continue
		var path: Array[Vector2i] = board.find_path(entity, candidate, mode)
		if path.is_empty():
			continue
		blackboard.set_var(BrainBlackboard.CIRCUIT_INDEX, index)
		brain.circuit_laps = laps
		blackboard.set_var(BrainBlackboard.DESTINATION_ORIGIN, candidate)
		blackboard.set_var(BrainBlackboard.HAS_DESTINATION, true)
		blackboard.set_var(BrainBlackboard.DESTINATION_PATH, path)
		blackboard.set_var(BrainBlackboard.DESTINATION_PATH_ORIGIN, candidate)
		blackboard.set_var(BrainBlackboard.DESTINATION_PATH_FAIL_TICKS, 0)
		return SUCCESS
	blackboard.set_var(BrainBlackboard.CIRCUIT_INDEX, index)
	brain.circuit_laps = laps
	return FAILURE


## The circuit's tiles in visit order, cached per circuit id. Resolves on
## first use (starting index = nearest point to the agent), then reuses
## the cache until the brain's circuit id changes.
func _resolve_points(entity: Entity, board: Board,
		circuit_id: StringName) -> Array:
	var cached_id: StringName = blackboard.get_var(
			BrainBlackboard.CIRCUIT_ID, &"", false)
	var cached: Array = blackboard.get_var(
			BrainBlackboard.CIRCUIT_POINTS, [], false)
	if cached_id == circuit_id and not cached.is_empty():
		return cached
	var level: Level = Level.of(entity)
	if not level:
		return []
	var markers: Array[PatrolPoint] = []
	for child: Node in level.find_children("*", "Marker2D", true, false):
		if (child is PatrolPoint
				and (child as PatrolPoint).circuit_id == circuit_id):
			markers.append(child as PatrolPoint)
	if markers.is_empty():
		return []
	markers.sort_custom(
			func(a: PatrolPoint, b: PatrolPoint) -> bool:
				if a.order != b.order:
					return a.order < b.order
				return a.name < b.name)
	var points: Array[Vector2i] = []
	for marker: PatrolPoint in markers:
		points.append(Board.world_to_origin(marker.global_position, 1))
	blackboard.set_var(BrainBlackboard.CIRCUIT_POINTS, points)
	blackboard.set_var(BrainBlackboard.CIRCUIT_ID, circuit_id)
	blackboard.set_var(BrainBlackboard.CIRCUIT_INDEX,
			_nearest_index(board.get_origin(entity), points))
	return points


## Index of the point nearest [param origin] (Chebyshev), first wins ties.
func _nearest_index(origin: Vector2i, points: Array) -> int:
	var best_index: int = 0
	var best_distance: int = 0
	for index: int in points.size():
		var point: Vector2i = points[index]
		var delta: Vector2i = point - origin
		var distance: int = maxi(absi(delta.x), absi(delta.y))
		if index == 0 or distance < best_distance:
			best_index = index
			best_distance = distance
	return best_index
