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
const ACTION_BLINK: StringName = &"blink"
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


## Whether the door currently stands open (never while broken or locked).
func is_open() -> bool:
	return _is_open and not _is_broken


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


## Whether [param actor] may blink through this door at all: it has the
## blinking property, this door allows blinking and is closed or locked
## (never open, broken or wall-concealed), and the door is no larger than
## the actor (bigger creatures blink farther). Landing space and direction
## are resolved when the blink is used.
func can_blink_through(actor: Entity) -> bool:
	if (not is_instance_valid(actor) or _is_open or _is_broken
			or is_concealed_by_wall() or not allows_blinking):
		return false
	if not actor.has_property_id(&"blinking"):
		return false
	return tile_size <= actor.tile_size


## The orthogonal direction from [param actor]'s footprint toward this door
## when the footprints touch along one axis, or [constant Vector2i.ZERO]
## when they do not (including diagonal corner touches).
func get_blink_direction(actor: Entity) -> Vector2i:
	if not is_instance_valid(actor):
		return Vector2i.ZERO
	var origins: Array = _blink_origins(actor)
	if origins.is_empty():
		return Vector2i.ZERO
	var actor_origin: Vector2i = origins[0]
	var door_origin: Vector2i = origins[1]
	if (actor_origin.x + actor.tile_size == door_origin.x
			and _footprint_ranges_overlap(
					actor_origin.y, actor.tile_size, door_origin.y, tile_size)):
		return Vector2i.RIGHT
	if (door_origin.x + tile_size == actor_origin.x
			and _footprint_ranges_overlap(
					actor_origin.y, actor.tile_size, door_origin.y, tile_size)):
		return Vector2i.LEFT
	if (actor_origin.y + actor.tile_size == door_origin.y
			and _footprint_ranges_overlap(
					actor_origin.x, actor.tile_size, door_origin.x, tile_size)):
		return Vector2i.DOWN
	if (door_origin.y + tile_size == actor_origin.y
			and _footprint_ranges_overlap(
					actor_origin.x, actor.tile_size, door_origin.x, tile_size)):
		return Vector2i.UP
	return Vector2i.ZERO


## Board-index origins for [method get_blink_direction] when both elements
## are registered on a resolvable board, else origins derived from their
## positions (which placement keeps in agreement with the index).
func _blink_origins(actor: Entity) -> Array:
	var resolved_board: Board = null
	var door_level: Level = Level.of(self)
	if door_level:
		resolved_board = door_level.board
	if not resolved_board:
		var actor_level: Level = Level.of(actor)
		resolved_board = actor_level.board if actor_level else null
	if (resolved_board and resolved_board.get_all_elements().has(actor)
			and resolved_board.get_all_elements().has(self)):
		return [resolved_board.get_origin(actor), resolved_board.get_origin(self)]
	return [
		Board.world_to_origin(actor.position, actor.tile_size),
		Board.world_to_origin(position, tile_size),
	]


func _footprint_ranges_overlap(a_start: int, a_size: int,
		b_start: int, b_size: int) -> bool:
	return a_start < b_start + b_size and b_start < a_start + a_size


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
	if can_blink_through(actor) and get_blink_direction(actor) != Vector2i.ZERO:
		choices.append({"text": "Blink through", "meta": ACTION_BLINK})
	if is_breakable():
		choices.append({"text": "Break", "meta": ACTION_BREAK})
	choices.append({"text": "Info", "meta": &"info"})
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
		ACTION_BLINK:
			if not can_blink_through(actor):
				return false
			var actions = _entity_actions()
			if not actions:
				return false
			# Blink sets the acted flag itself (a blocked blink still
			# spends the action); interact_with_object also marks it.
			return actions.blink(actor, self)
		ACTION_BREAK:
			if not is_breakable():
				return false
			var actions = _entity_actions()
			if not actions:
				return false
			return actions.break_object(actor, self)
	return false


## The [EntityActions] instance owned by the universe above this door, so
## [method perform_interaction] can route blinking through the action layer
## without a hard reference cycle. Null when no universe is wired up.
func _entity_actions():
	var resolved_universe: Universe = Universe.of(self)
	if (resolved_universe
			and is_instance_valid(resolved_universe.turn_manager)):
		return resolved_universe.turn_manager.actions
	return null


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


func _on_object_destroyed(source: Entity = null) -> void:
	Journal.object_broken(self, source)
	_set_broken()
	if lock_data and lock_data.trap:
		detonate_trap(source)


func destroy_object() -> void:
	_set_broken()


func _set_broken() -> void:
	_is_broken = true
	_is_open = false
	_set_wall_visible(false)
	_sync_walkability()
