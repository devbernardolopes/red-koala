@tool
class_name PatrolPoint
extends Marker2D

## One authored stop on a patrol circuit. Place these in a level scene
## (position = the tile centre to walk to), group them by [member circuit_id],
## and order them with [member order]; the brain referencing the circuit id
## (see [member BrainComponent.circuit_id]) resolves them in order and
## pathfinds between consecutive points. Markers are inert at runtime —
## circuit tasks only read their positions.

## Circuit this point belongs to. Brains opt in per instance by id.
@export var circuit_id: StringName = &"patrol"
## Visit order within the circuit; ties break by node name.
@export var order: int = 0
