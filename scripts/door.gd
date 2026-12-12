@tool
class_name Door
extends Base

const STATE_CLOSED: StringName = &"Closed"
const STATE_OPEN: StringName = &"Open"
const STATE_LOCKED: StringName = &"Locked"
const STATE_BROKEN: StringName = &"Broken"

const ACTION_OPEN: StringName = &"open"
const ACTION_CLOSE: StringName = &"close"
const ACTION_LOCK: StringName = &"lock"
const ACTION_UNLOCK: StringName = &"unlock"
const ACTION_BREAK: StringName = &"break"

@export var requires: Array[Goal] = []
@export var dispels: TileMapLayer = null
## When the requirements are met, how much time until showing the door.
@export var delay: float = 0.75
@export var allows_blinking: bool = true

var has_been_revealed: bool = false
var delay_timer: Timer = null
var _is_open: bool = false
var _is_broken: bool = false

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
	_sync_walkability()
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


func is_broken() -> bool:
	return _is_broken


func _sync_walkability() -> void:
	var concealed_by_wall: bool = is_concealed_by_wall()
	walkable = (_is_open or _is_broken) and not concealed_by_wall
	blocks_sight = concealed_by_wall or (not _is_open and not _is_broken)
	_sync_visual_state()


func _sync_visual_state() -> void:
	if _is_broken:
		set_visual_state(STATE_BROKEN)
	elif is_locked():
		set_visual_state(STATE_LOCKED)
	elif _is_open:
		set_visual_state(STATE_OPEN)
	else:
		set_visual_state(STATE_CLOSED)


func _on_crated(_has_crate: bool) -> void:
	_refresh()


func attempt_unlock(actor: Entity) -> bool:
	if not super.attempt_unlock(actor):
		return false
	_refresh()
	_sync_walkability()
	return true


func get_interaction_choices(actor: Entity) -> Array[Dictionary]:
	var choices: Array[Dictionary] = []
	if _is_broken or is_concealed_by_wall():
		return choices
	if is_locked():
		if has_equipped_key_for_lock(actor):
			choices.append({"text": "Unlock", "meta": ACTION_UNLOCK})
	else:
		if _is_open:
			choices.append({"text": "Close", "meta": ACTION_CLOSE})
		else:
			choices.append({"text": "Open", "meta": ACTION_OPEN})
			if lock_data and has_equipped_key_for_lock(actor):
				choices.append({"text": "Lock", "meta": ACTION_LOCK})
	if is_breakable():
		choices.append({"text": "Break", "meta": ACTION_BREAK})
	return choices


func perform_interaction(actor: Entity, action_id: StringName) -> bool:
	if _is_broken or is_concealed_by_wall():
		return false
	match action_id:
		ACTION_OPEN:
			if _is_open or is_locked():
				return false
			AudioManager.play(Helper.DOOR_OPEN_1)
			_is_open = true
			_sync_walkability()
			return true
		ACTION_CLOSE:
			if not _is_open or is_locked():
				return false
			AudioManager.play(Helper.DOOR_CLOSE_4)
			_is_open = false
			_sync_walkability()
			return true
		ACTION_LOCK:
			if (not lock_state or not lock_data or is_locked() or _is_open
					or not has_equipped_key_for_lock(actor)):
				return false
			AudioManager.play(Helper.DOOR_CLOSE_2)
			lock_state.locked = true
			Journal.lock_locked(self, actor)
			return true
		ACTION_UNLOCK:
			if not is_locked() or not has_equipped_key_for_lock(actor):
				return false
			if attempt_unlock(actor):
				AudioManager.play(Helper.BELT_HANDLE_2)
				return true
			else:
				return false
		ACTION_BREAK:
			if not is_breakable():
				return false
			attempt_break(actor)
			return true
	return false


## Updates the concealed wall after requirements change; the Door itself remains
## closed until an entity chooses to open it.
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
	if not is_instance_valid(wall):
		return
	wall.visible = _visible
	wall.set_deferred("monitorable", _visible)
	wall.set_deferred("monitoring", _visible)
	_sync_walkability()


func _on_break_success(actor: Entity) -> void:
	_set_broken()
	if lock_data and lock_data.trap:
		detonate_trap(actor)


func destroy_object() -> void:
	_set_broken()


func _set_broken() -> void:
	_is_broken = true
	_is_open = false
	_set_wall_visible(false)
	_sync_walkability()
