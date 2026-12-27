@tool
extends EntityActionTask

## Attacks the current target through the action layer. A killing blow
## clears the target (and its last-known tile) immediately: the corpse is
## about to leave the board, and a stale target is what the safe-retrieval
## helpers exist to survive — clearing here keeps the next tick's hunt
## from searching a death spot.


func _generate_name() -> String:
	return "Attack target"


func _tick(_delta: float) -> Status:
	var entity: Entity = _entity()
	var actions: EntityActions = _actions()
	var target: Entity = BrainBlackboard.entity_var(blackboard, BrainBlackboard.TARGET)
	if not entity or not actions or not is_instance_valid(target):
		return FAILURE
	if entity.is_paralyzed():
		return FAILURE
	if not actions.attack(entity, target):
		return FAILURE
	if actions.last_attack_killed:
		blackboard.set_var(BrainBlackboard.TARGET, null)
		blackboard.set_var(BrainBlackboard.HAS_LAST_KNOWN_TARGET_POS, false)
	return SUCCESS
