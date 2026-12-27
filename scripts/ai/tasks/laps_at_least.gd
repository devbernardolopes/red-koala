@tool
extends EntityConditionTask

## Succeeds once the patrol circuit has awarded at least [member laps]
## completed laps (see [PickCircuitDestination]). Guards the
## advance-to-next-phase branch of a patrol routine phase.


@export_range(1, 100, 1) var laps: int = 2


func _generate_name() -> String:
	return "Laps at least %d" % laps


func _tick(_delta: float) -> Status:
	var entity: Entity = _entity()
	var brain: BrainComponent = entity.brain as BrainComponent if entity else null
	var completed: int = brain.circuit_laps if brain else 0
	return SUCCESS if completed >= laps else FAILURE
