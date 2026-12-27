@tool
extends EntityConditionTask

## Succeeds while the agent is on the far side of the routine door from
## its recorded entry side (see [DoorResolver]). Standing on the door
## tile itself is neither side. The first evaluation also captures the
## entry side from wherever the agent currently stands, so evaluate it
## (via [AgentNotBeyondDoor] in the approach branch) from the start of a
## door routine, before crossing.


func _generate_name() -> String:
	return "Agent beyond door"


func _tick(_delta: float) -> Status:
	var entity: Entity = _entity()
	var board: Board = _board()
	if not entity or not board:
		return FAILURE
	var door: Door = DoorResolver.resolve(entity)
	if not door:
		return FAILURE
	return SUCCESS if DoorResolver.is_beyond(entity, board, door) else FAILURE
