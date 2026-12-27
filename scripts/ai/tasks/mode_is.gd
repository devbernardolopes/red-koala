@tool
extends EntityConditionTask

## Succeeds while the routine phase ([constant BrainBlackboard.ROUTINE_PHASE])
## equals [member phase]. Guards one phase branch of a routine selector.


@export var phase: StringName = &"patrol"


func _generate_name() -> String:
	return "Mode is %s" % String(phase)


func _tick(_delta: float) -> Status:
	var current: StringName = blackboard.get_var(
			BrainBlackboard.ROUTINE_PHASE, &"", false)
	return SUCCESS if current == phase else FAILURE
