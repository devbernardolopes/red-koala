@tool
class_name TeleportPad
extends Base

@export var active: bool = true:
	set(v):
		active = v
		toggle_light(v)
@export var destination: TeleportPad = null
@export var dispels: TileMapLayer = null


func _ready() -> void:
	super._ready()


## Whether stepping on this pad would teleport an element: it is active and has
## a destination. An inactive or dangling pad does nothing when stepped on.
func would_teleport() -> bool:
	return active and is_instance_valid(destination)


func is_avoided_by_pathing(_mover: Entity) -> bool:
	return would_teleport()


func teleport(element: Node2D) -> void:
	if not element:
		return
	if not would_teleport():
		return
	element.position = destination.position
	if element == Journal.speaker:
		Journal.teleported()
	if destination.dispels:
		destination.dispels.visible = false
	AudioManager.play(Helper.LASER_LARGE_004)
