@tool
extends EntityConditionTask

## Succeeds when the agent can see an entity of its own kind (same
## [member Entity.data] resource or same data id) standing next to a
## visible enemy of a different effective team — the snapshot picture of
## “kin being attacked”. On success the pair is stored under
## [constant BrainBlackboard.JOIN_VICTIM] / [constant BrainBlackboard.JOIN_ATTACKER]
## for [JoinFight] to consume. Kin the agent considers enemies, and
## attackers on the agent's own team, never trigger a rescue: a foe does
## not save its enemy from an ally. This reads only what the agent can
## see this tick; it cannot hear a fight around a corner.


func _generate_name() -> String:
	return "Sees kin under attack"


func _tick(_delta: float) -> Status:
	var entity: Entity = _entity()
	var board: Board = _board()
	if not entity or not board or entity.is_dead:
		return FAILURE
	var visible: Array = blackboard.get_var(
			BrainBlackboard.VISIBLE_ENTITIES, [], false)
	var best_victim: Entity = null
	var best_attacker: Entity = null
	var best_distance: int = 0
	for candidate: Variant in visible:
		if not candidate is Entity:
			continue
		var victim: Entity = candidate as Entity
		if (victim == entity or victim.is_dead
				or not _is_same_kind(entity, victim)
				or Helper.are_hostile(entity, victim)):
			continue
		var attacker: Entity = _find_attacker(entity, board, victim, visible)
		if not attacker:
			continue
		var distance: int = Board.footprint_distance(
				board.get_origin(entity), entity.tile_size,
				board.get_origin(victim), victim.tile_size)
		if not best_victim or distance < best_distance:
			best_victim = victim
			best_attacker = attacker
			best_distance = distance
	if not best_victim:
		return FAILURE
	blackboard.set_var(BrainBlackboard.JOIN_VICTIM, best_victim)
	blackboard.set_var(BrainBlackboard.JOIN_ATTACKER, best_attacker)
	return SUCCESS


## The nearest visible enemy of [param victim] standing adjacent to it,
## skipping the agent's own allies. Team difference is the attack
## heuristic: team rules only call FRIEND/FOE pairs hostile, so a neutral
## victim next to a foe (or the reverse) still counts as under attack.
func _find_attacker(entity: Entity, board: Board, victim: Entity,
		visible: Array) -> Entity:
	var best: Entity = null
	var best_distance: int = 0
	for candidate: Variant in visible:
		if not candidate is Entity:
			continue
		var attacker: Entity = candidate as Entity
		if (attacker == entity or attacker == victim or attacker.is_dead):
			continue
		var attacker_team: Helper.EntityTeam = attacker.get_effective_team()
		if (attacker_team == entity.get_effective_team()
				and attacker_team != Helper.EntityTeam.NEUTRAL):
			continue
		if attacker_team == victim.get_effective_team():
			continue
		if not board.can_reach_adjacent_attack(attacker, victim):
			continue
		var distance: int = Board.footprint_distance(
				board.get_origin(entity), entity.tile_size,
				board.get_origin(attacker), attacker.tile_size)
		if not best or distance < best_distance:
			best = attacker
			best_distance = distance
	return best


## Same kind means the same authored entity data: the very resource, or a
## different instance carrying the same id.
func _is_same_kind(a: Entity, b: Entity) -> bool:
	if not a.data or not b.data:
		return false
	if a.data == b.data:
		return true
	return a.data.id != &"" and a.data.id == b.data.id
