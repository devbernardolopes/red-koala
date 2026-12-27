@tool
extends EntityConditionTask

## Succeeds when a visible entity of the agent's own kind (same
## [member Entity.data] resource or same data id) has recently been
## attacked by an entity the agent can also see. Evidence is the victim's
## own attacker memory (see [method BrainComponent.get_recent_attacker]):
## the victim was actually hit by that attacker within the last
## [member recent_turns] of the victim's own turns. Mere adjacency never
## qualifies — a friendly playable character merely standing beside kin
## must not read as an attack in progress. On success the pair is stored
## under [constant BrainBlackboard.JOIN_VICTIM] /
## [constant BrainBlackboard.JOIN_ATTACKER] for [JoinFight] to consume.
##
## Kin the agent considers enemies, and attackers on the agent's own
## team, never trigger a rescue: a foe does not save its enemy from an
## ally. Victims without a brain carry no attacker memory and never
## trigger a rescue (a known limitation; the playable character as
## victim is the common case). This reads only what the agent can see
## this tick; it cannot hear a fight around a corner.


## How many of the victim's own turns ago its last hit may have landed.
@export_range(0, 100, 1) var recent_turns: int = 4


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
		var victim: Entity = BrainBlackboard.as_entity(candidate)
		if (not victim or victim == entity or victim.is_dead
				or not _is_same_kind(entity, victim)
				or Helper.are_hostile(entity, victim)):
			continue
		var attacker: Entity = _recent_attacker_of(entity, victim, visible)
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


## The attacker [param victim]'s brain remembers hitting it recently,
## when the agent can see that attacker and it is not the agent's ally.
## Null when the victim has no brain/memory, the hit is stale, the agent
## itself landed it, or the attacker is no longer visible.
func _recent_attacker_of(entity: Entity, victim: Entity,
		visible: Array) -> Entity:
	var victim_brain: BrainComponent = victim.brain as BrainComponent
	if not victim_brain:
		return null
	var turns_since_hit: int = (victim_brain.get_turn()
			- victim_brain.get_recent_attacker_turn())
	if turns_since_hit < 0 or turns_since_hit > recent_turns:
		return null
	var attacker: Entity = victim_brain.get_recent_attacker()
	if (not attacker or attacker == entity or attacker == victim
			or attacker.is_dead):
		return null
	# The attacker must be in the agent's current visible set (same tick
	# snapshot the victim scan came from).
	var attacker_visible: bool = false
	for candidate: Variant in visible:
		if BrainBlackboard.as_entity(candidate) == attacker:
			attacker_visible = true
			break
	if not attacker_visible:
		return null
	var attacker_team: Helper.EntityTeam = attacker.get_effective_team()
	if (attacker_team == entity.get_effective_team()
			and attacker_team != Helper.EntityTeam.NEUTRAL):
		return null
	return attacker


## Same kind means the same authored entity data: the very resource, or a
## different instance carrying the same id.
func _is_same_kind(a: Entity, b: Entity) -> bool:
	if not a.data or not b.data:
		return false
	if a.data == b.data:
		return true
	return a.data.id != &"" and a.data.id == b.data.id
