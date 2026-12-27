@tool
extends EntityActionTask

## Spends one wait action per tick for [member turns] ticks, then switches
## the routine phase to [member next_phase] and fails so the following
## phase branch runs in the same tick. The counter (re)arms when the wait
## phase is first entered. A wait-looking phase that must also move
## (gather-for-a-while) belongs to [AdvanceRoutineAfter], not this task.


@export_range(0, 10000, 1) var turns: int = 100
@export var next_phase: StringName = &"patrol"


func _generate_name() -> String:
	return "Routine wait %d" % turns


func _tick(_delta: float) -> Status:
	var entity: Entity = _entity()
	var actions: EntityActions = _actions()
	if not entity or not actions:
		return FAILURE
	var tracked: StringName = blackboard.get_var(
			BrainBlackboard.ROUTINE_PHASE_TICKS_PHASE, &"", false)
	var current: StringName = blackboard.get_var(
			BrainBlackboard.ROUTINE_PHASE, &"", false)
	if tracked != current:
		blackboard.set_var(BrainBlackboard.ROUTINE_PHASE_TICKS_PHASE, current)
		blackboard.set_var(BrainBlackboard.ROUTINE_WAIT_LEFT, turns)
	var left: int = blackboard.get_var(
			BrainBlackboard.ROUTINE_WAIT_LEFT, turns, false)
	if left > 0:
		blackboard.set_var(BrainBlackboard.ROUTINE_WAIT_LEFT, left - 1)
		return SUCCESS if actions.wait(entity) else FAILURE
	blackboard.set_var(BrainBlackboard.ROUTINE_WAIT_LEFT, 0)
	if not next_phase.is_empty():
		blackboard.set_var(BrainBlackboard.ROUTINE_PHASE, next_phase)
	return FAILURE
