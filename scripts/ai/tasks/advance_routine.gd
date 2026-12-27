@tool
extends EntityActionTask

## Free routine phase change: switches the phase to [member to_phase]
## (optionally resetting circuit laps and clearing any destination), then
## ALWAYS fails. The failure is the point: placed as the first branch of a
## phase selector behind its completion guards, it hands the same tick to
## the next phase's branch instead of ending the tick actionless. Never
## spends the turn. Do not place it where its success would be expected.


@export var to_phase: StringName = &""
@export var reset_laps: bool = false
@export var clear_destination: bool = false


func _generate_name() -> String:
	return "Advance routine to %s" % String(to_phase)


func _tick(_delta: float) -> Status:
	if to_phase.is_empty():
		return FAILURE
	blackboard.set_var(BrainBlackboard.ROUTINE_PHASE, to_phase)
	if reset_laps:
		var agent: Entity = _entity()
		var brain: BrainComponent = (agent.brain as BrainComponent
				if agent else null)
		if brain:
			brain.circuit_laps = 0
	if clear_destination:
		blackboard.set_var(BrainBlackboard.HAS_DESTINATION, false)
		blackboard.set_var(BrainBlackboard.DESTINATION_PATH, [])
	return FAILURE
