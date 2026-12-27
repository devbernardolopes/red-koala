@tool
extends EntityActionTask

## Joins the fight a [SeesKinUnderAttack] condition found: remembers the
## attacker as the current target and, when that makes the agent hostile
## to it, flips the agent's authored team to FOE. The flip is permanent
## (there is no calm-down rule yet) and guarded: never for playable
## entities, never while a team override (e.g. charm) decides the
## effective team, and never to FRIEND — a FRIEND CPU entity would be
## adopted into the party by the universe, not merely allied. When the
## flip cannot apply (e.g. a neutral rescuer of neutral kin attacked by
## a foe), the remembered target alone drives the combat branch that
## follows in the same parent sequence. Free: spends no action, so the
## following combat task still acts this tick.


func _generate_name() -> String:
	return "Join fight"


func _tick(_delta: float) -> Status:
	var entity: Entity = _entity()
	var board: Board = _board()
	var perception: Perception = _perception()
	if not entity or not board or not perception or entity.is_dead:
		return FAILURE
	var victim: Entity = blackboard.get_var(
			BrainBlackboard.JOIN_VICTIM, null, false) as Entity
	var attacker: Entity = blackboard.get_var(
			BrainBlackboard.JOIN_ATTACKER, null, false) as Entity
	if (not is_instance_valid(victim) or victim.is_dead
			or not is_instance_valid(attacker) or attacker.is_dead
			or attacker == entity or attacker == victim):
		return FAILURE
	if (not perception.can_see(entity, victim)
			or not perception.can_see(entity, attacker)):
		return FAILURE
	_maybe_flip_team(entity, victim, attacker)
	blackboard.set_var(BrainBlackboard.TARGET, attacker)
	blackboard.set_var(BrainBlackboard.LAST_KNOWN_TARGET_POS,
			board.get_origin(attacker))
	blackboard.set_var(BrainBlackboard.HAS_LAST_KNOWN_TARGET_POS, true)
	return SUCCESS


## Flips a CPU agent to FOE when its kin is FOE, or its neutral kin is
## being attacked by the party/friendly side. See the class doc for the
## guards. Staying neutral is the outcome in every other case.
func _maybe_flip_team(entity: Entity, victim: Entity,
		attacker: Entity) -> void:
	var candidate: Helper.EntityTeam = entity.team
	if victim.get_effective_team() == Helper.EntityTeam.FOE:
		candidate = Helper.EntityTeam.FOE
	elif (victim.get_effective_team() == Helper.EntityTeam.NEUTRAL
			and attacker.get_effective_team() == Helper.EntityTeam.FRIEND):
		candidate = Helper.EntityTeam.FOE
	if candidate != Helper.EntityTeam.FOE or entity.team == candidate:
		return
	if entity.is_playable or entity.is_dead:
		return
	# A charm-like override owns the effective team; flipping the authored
	# team underneath it would misrepresent allegiance and could stick
	# after the override ends for the wrong reason.
	if entity.get_effective_team() != entity.team:
		return
	entity.team = candidate
