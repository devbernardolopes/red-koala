class_name FollowCamera
extends Camera2D

signal detached_changed(is_detached: bool)

enum FollowType {
	CENTERED = 1,
	STATIC = 2,
}

@export var target: Entity = null:
	set(v):
		target = v
		if not target:
			return
		_is_panning = false
		if detached:
			detached = false
			detached_changed.emit(false)
		_snap_to_target()
@export var follow_type: FollowType = FollowType.CENTERED
@export var max_zoom_in: float = 1.5
@export var max_zoom_out: float = 0.5
@export var zoom_factor: float = 0.25

var detached: bool = false
var _is_panning: bool = false


func _ready() -> void:
	if not target:
		return
	_snap_to_target()
	#target.visible_notifier.connect("screen_exited", _snap_to_target)


func _process(_delta: float) -> void:
	if not target:
		return
	if follow_type == FollowType.CENTERED:
		# Follow the visual slide, not the instant logical position.
		global_position = target.get_camera_anchor()


func _snap_to_target() -> void:
	if not target:
		return
	global_position = target.get_camera_anchor()


## Stops an in-progress middle-button pan, for when a modal opens.
func cancel_pan() -> void:
	_is_panning = false


func _unhandled_input(event: InputEvent) -> void:
	var universe: Universe = Universe.of(self)
	if universe and universe.hud and universe.hud.has_info_panel():
		_is_panning = false
		return
	if event is InputEventMouseButton:
		var mouse_event: InputEventMouseButton = event as InputEventMouseButton
		if mouse_event.button_index == MOUSE_BUTTON_MIDDLE:
			_is_panning = mouse_event.pressed
			get_viewport().set_input_as_handled()
			return
	if _is_panning and event is InputEventMouseMotion:
		var mouse_motion: InputEventMouseMotion = event as InputEventMouseMotion
		if not mouse_motion.relative.is_zero_approx():
			if not detached:
				detached = true
				target = null
				detached_changed.emit(true)
			global_position -= mouse_motion.relative / zoom
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("zoom_in"):
		_step_zoom(zoom.x + zoom_factor)
	elif event.is_action_pressed("zoom_out"):
		_step_zoom(zoom.x - zoom_factor)


func _step_zoom(value: float) -> void:
	var _value: float = clampf(value, max_zoom_out, max_zoom_in)
	zoom = Vector2(_value, _value)
