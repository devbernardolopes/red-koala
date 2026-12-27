@tool
extends EntityConditionTask

## Succeeds while the agent is NOT beyond the routine door (see
## [AgentBeyondDoor]). Evaluating this from the start of a door routine
## also captures the entry side while the agent is still outside.


func _generate_name() -> String:
	return "Agent not beyond door"


func _tick(_delta: float) -> Status:
	var entity: Entity = _entity()
	var board: Board = _board()
	if not entity or not board:
		return FAILURE
	var door: Door = DoorResolver.resolve(entity)
	if not door:
		return FAILURE
	return FAILURE if DoorResolver.is_beyond(entity, board, door) else SUCCESS
