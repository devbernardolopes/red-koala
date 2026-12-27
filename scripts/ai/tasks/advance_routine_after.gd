@tool
extends EntityActionTask

## Free timed phase change: counts ticks spent in the current phase and,
## once [member ticks] have elapsed, switches to [member to_phase],
## resetting laps/destination per the toggles. ALWAYS fails (see
## [AdvanceRoutine] for why) — place it as a guarded first branch of the
## phase's selector: while the count runs it falls through to the phase
## behaviour below it; when it fires, the selector continues into the next
## phase's branch in the same tick. Never spends the turn.


@export var to_phase: StringName = &""
@export_range(1, 10000, 1) var ticks: int = 30
@export var reset_laps: bool = false
@export var clear_destination: bool = false


func _generate_name() -> String:
	return "Advance routine after %d ticks" % ticks


func _tick(_delta: float) -> Status:
	var current: StringName = blackboard.get_var(
			BrainBlackboard.ROUTINE_PHASE, &"", false)
	var tracked: StringName = blackboard.get_var(
			BrainBlackboard.ROUTINE_PHASE_TICKS_PHASE, &"", false)
	var elapsed: int = blackboard.get_var(
			BrainBlackboard.ROUTINE_PHASE_TICKS, 0, false)
	if tracked != current:
		tracked = current
		elapsed = 0
	elapsed += 1
	blackboard.set_var(BrainBlackboard.ROUTINE_PHASE_TICKS_PHASE, tracked)
	blackboard.set_var(BrainBlackboard.ROUTINE_PHASE_TICKS, elapsed)
	if elapsed >= ticks and not to_phase.is_empty():
		blackboard.set_var(BrainBlackboard.ROUTINE_PHASE, to_phase)
		blackboard.set_var(BrainBlackboard.ROUTINE_PHASE_TICKS, 0)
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
