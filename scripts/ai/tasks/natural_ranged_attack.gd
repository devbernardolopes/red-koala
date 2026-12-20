@tool
extends EntityActionTask

## Fires a natural ranged attack at the current target along the direction
## the ranged-line condition stored on the blackboard, through the action
## layer (which picks the attack, rolls reach and any stun, and spends
## the action).


func _generate_name() -> String:
	return "Natural ranged attack"


func _tick(_delta: float) -> Status:
	var entity: Entity = _entity()
	var actions: EntityActions = _actions()
	if not entity or not actions:
		return FAILURE
	if entity.is_paralyzed():
		return FAILURE
	var dir: Vector2i = blackboard.get_var(
			BrainBlackboard.NATURAL_RANGED_DIRECTION, Vector2i.ZERO, false)
	return SUCCESS if actions.fire_natural_ranged(entity, dir) else FAILURE
