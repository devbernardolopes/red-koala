@tool
extends EntityConditionTask

## Succeeds while a destination is set and the agent's origin is exactly
## that tile. Checked before the destination step task in a phase branch,
## so arrival is noticed on the tick after the move that landed there
## (the step task only clears the destination when ticked again) —
## letting the phase advance the same tick instead of overshooting.


func _generate_name() -> String:
	return "Agent at destination"


func _tick(_delta: float) -> Status:
	var entity: Entity = _entity()
	var board: Board = _board()
	if not entity or not board:
		return FAILURE
	if not blackboard.get_var(BrainBlackboard.HAS_DESTINATION, false, false):
		return FAILURE
	var destination: Vector2i = blackboard.get_var(
			BrainBlackboard.DESTINATION_ORIGIN, Vector2i.ZERO, false)
	return SUCCESS if board.get_origin(entity) == destination else FAILURE
