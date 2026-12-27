@tool
extends EntityConditionTask

## Succeeds while the blackboard holds a living [constant BrainBlackboard.TARGET]
## other than the agent itself. Lets a combat branch fail (and its parent
## fall through to patrol/wander) when nothing is currently worth fighting,
## instead of ending in an unconditional wait.


func _generate_name() -> String:
	return "Has target"


func _tick(_delta: float) -> Status:
	var entity: Entity = _entity()
	var target: Entity = blackboard.get_var(BrainBlackboard.TARGET, null, false) as Entity
	if (entity and is_instance_valid(target) and target != entity
			and not target.is_dead):
		return SUCCESS
	return FAILURE
