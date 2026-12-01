@tool
class_name Door
extends Base

@export var requires: Array[Goal] = []
@export var dispels: TileMapLayer = null
## When the requirements are met, how much time until showing the door.
@export var delay: float = 0.75

var has_been_revealed: bool = false
var delay_timer: Timer = null

@onready var wall: Wall = $Wall


func _ready() -> void:
	super._ready()
	if Engine.is_editor_hint():
		return
	delay_timer = Timer.new()
	delay_timer.one_shot = true
	delay_timer.wait_time = delay
	delay_timer.timeout.connect(_reveal_door)
	add_child(delay_timer)
	for goal in requires:
		if is_instance_valid(goal):
			goal.crated.connect(_on_crated)
	_refresh()


func _all_requirements_met() -> bool:
	if requires.is_empty():
		return true
	for goal in requires:
		if not is_instance_valid(goal) or not goal.is_crated():
			return false
	return true


func is_concealed_by_wall() -> bool:
	return is_instance_valid(wall) and wall.visible


func _sync_walkability() -> void:
	walkable = not is_locked() and not is_concealed_by_wall()


func _on_crated(_has_crate: bool) -> void:
	_refresh()


func attempt_unlock(actor: Entity) -> bool:
	if not super.attempt_unlock(actor):
		return false
	_refresh()
	return true


## Applies the current requirement state. The door closes as soon as a crate is
## removed, and opens again after [member delay] once every goal is crated.
func _refresh() -> void:
	if _all_requirements_met():
		if wall.visible and delay_timer.is_stopped():
			delay_timer.start()
		return
	delay_timer.stop()
	_set_wall_visible(true)


func _reveal_door() -> void:
	if Engine.is_editor_hint():
		return
	if not _all_requirements_met():
		return
	_set_wall_visible(false)
	# This guards so it won't play the sound again nor dispel the already
	# dispelled fog.
	if has_been_revealed:
		return
	has_been_revealed = true
	Journal.door_revealed(self)
	AudioManager.play(Helper.IMPACT_BELL_HEAVY_001)
	if dispels:
		dispels.visible = false


func _set_wall_visible(_visible: bool) -> void:
	wall.visible = _visible
	wall.set_deferred("monitorable", _visible)
	wall.set_deferred("monitoring", _visible)
	_sync_walkability()
	blocks_sight = _visible


func destroy_object() -> void:
	wall.visible = false
	wall.set_deferred("monitorable", false)
	wall.set_deferred("monitoring", false)
	walkable = true
	blocks_sight = false
	super.destroy_object()
