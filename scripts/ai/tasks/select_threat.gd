@tool
extends EntityActionTask

## Stores the agent's current threat on the blackboard: the last attacker
## when it can still be seen (team rules may not call it hostile — a neutral
## victim's visible-hostiles list is empty), otherwise the nearest visible
## hostile. Also refreshes the last-known position when the threat is seen.
## When nothing qualifies the target is cleared but the last-known position
## is kept. Selecting spends nothing, mirroring [SelectNearestHostile].
##
## A target already on the blackboard and still visible is kept: callers
## such as [JoinFight] lock onto a specific attacker moments before combat
## runs in the same tick, and reselection would clear that lock whenever
## team rules do not call the attacker hostile (a neutral rescuer).


func _generate_name() -> String:
	return "Select threat"


func _tick(_delta: float) -> Status:
	var entity: Entity = _entity()
	var board: Board = _board()
	var perception: Perception = _perception()
	if not entity or not board or not perception:
		return FAILURE
	var threat: Entity = null
	var current: Entity = blackboard.get_var(
			BrainBlackboard.TARGET, null, false) as Entity
	if (is_instance_valid(current) and not current.is_dead
			and perception.can_see(entity, current)):
		blackboard.set_var(BrainBlackboard.LAST_KNOWN_TARGET_POS,
				board.get_origin(current))
		blackboard.set_var(BrainBlackboard.HAS_LAST_KNOWN_TARGET_POS, true)
		return SUCCESS
	var last_attacker: Entity = blackboard.get_var(
			BrainBlackboard.LAST_ATTACKER, null, false) as Entity
	if (is_instance_valid(last_attacker) and not last_attacker.is_dead
			and perception.can_see(entity, last_attacker)):
		threat = last_attacker
	else:
		var hostiles: Array = blackboard.get_var(
				BrainBlackboard.VISIBLE_HOSTILES, [], false)
		var nearest_distance: int = 0
		for candidate: Variant in hostiles:
			if not candidate is Entity:
				continue
			var hostile: Entity = candidate as Entity
			if hostile.is_dead:
				continue
			var distance: int = Board.footprint_distance(
					board.get_origin(entity), entity.tile_size,
					board.get_origin(hostile), hostile.tile_size)
			if not threat or distance < nearest_distance:
				threat = hostile
				nearest_distance = distance
	if threat and not threat.is_dead:
		blackboard.set_var(BrainBlackboard.TARGET, threat)
		blackboard.set_var(BrainBlackboard.LAST_KNOWN_TARGET_POS,
				board.get_origin(threat))
		blackboard.set_var(BrainBlackboard.HAS_LAST_KNOWN_TARGET_POS, true)
	else:
		blackboard.set_var(BrainBlackboard.TARGET, null)
	return SUCCESS
