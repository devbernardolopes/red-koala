@tool
extends EntityActionTask

## Picks a random reachable tile within [member radius] Chebyshev tiles of
## home ([constant BrainBlackboard.HOME_ORIGIN]) as the blackboard
## destination, for use with [StepTowardDestination]. Candidates must be
## occupiable and path-reachable (up to [member tries] samples, so the A*
## cost stays bounded); the destination path cache is reset so the step
## task replans cleanly. Free: spends no action. Fails when no sampled
## tile works, letting the parent fall through to bounded wandering.


@export_range(0, 64, 1) var radius: int = 4
@export_range(1, 16, 1) var tries: int = 4


func _generate_name() -> String:
	return "Pick patrol destination"


func _tick(_delta: float) -> Status:
	var entity: Entity = _entity()
	var board: Board = _board()
	if not entity or not board or entity.is_dead:
		return FAILURE
	var home: Vector2i = blackboard.get_var(
			BrainBlackboard.HOME_ORIGIN, board.get_origin(entity), false)
	var origin: Vector2i = board.get_origin(entity)
	var mode: Helper.MoveMode = entity.get_move_mode()
	for _attempt: int in tries:
		var _offset: Vector2i = Vector2i(
				randi_range(-radius, radius), randi_range(-radius, radius))
		var candidate: Vector2i = home + _offset
		if candidate == origin:
			continue
		if not board.can_occupy(entity, candidate, mode):
			continue
		var path: Array[Vector2i] = board.find_path(entity, candidate, mode)
		if path.is_empty():
			continue
		blackboard.set_var(BrainBlackboard.DESTINATION_ORIGIN, candidate)
		blackboard.set_var(BrainBlackboard.HAS_DESTINATION, true)
		blackboard.set_var(BrainBlackboard.DESTINATION_PATH, path)
		blackboard.set_var(BrainBlackboard.DESTINATION_PATH_ORIGIN, candidate)
		blackboard.set_var(BrainBlackboard.DESTINATION_PATH_FAIL_TICKS, 0)
		return SUCCESS
	return FAILURE
