@tool
extends EntityConditionTask

## Succeeds while a non-combat destination is set on the blackboard
## (see [constant BrainBlackboard.HAS_DESTINATION]).


func _generate_name() -> String:
	return "Has destination"


func _tick(_delta: float) -> Status:
	return SUCCESS if blackboard.get_var(
			BrainBlackboard.HAS_DESTINATION, false, false) else FAILURE
