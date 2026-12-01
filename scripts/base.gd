@tool
class_name Base
extends Area2D

signal walkability_changed
signal blocks_sight_changed

@export var data: BaseData:
	set(v):
		data = v
@export var tile_size: int = 1
@export var walkable: bool = true:
	set(v):
		if v == walkable:
			return
		walkable = v
		walkability_changed.emit()
@export var blocks_sight: bool = false:
	set(v):
		if v == blocks_sight:
			return
		blocks_sight = v
		blocks_sight_changed.emit()
@export var lock_data: LockData = null
@export var break_dc: int = 0
@export var flammable: bool = false
@export var pushable: bool = false
@export var drops: Array[Item] = []
## Whether this node is concealed (not visible for an entity even if no fog of
## war tile obscures it).
@export var concealed: bool = false
## Whether this node takes part in the board logic (the "Elements" group).
## Purely visual children of other elements should opt out.
@export var in_board: bool = true
@export var color: Color = Color.DARK_KHAKI:
	set(v):
		color = v
		if polygon:
			polygon.color = color

var collision: CollisionShape2D = null
var polygon: Polygon2D = null
var light: PointLight2D = null
var occluder: LightOccluder2D = null
var create_polygon: bool = true
var create_occluder: bool = false
## Lazily created visual-only animator. Null in the editor.
var visual: VisualAnimator = null
## Authored light position, so visual offsets can be added without drifting.
var light_base_position: Vector2 = Vector2.ZERO
var lock_state: LockState = null


func _ready() -> void:
	if in_board:
		add_to_group(&"Elements")
	if lock_data and not lock_state:
		lock_state = LockState.new()
		lock_state.locked = true
	collision = Helper.find_control(self, "CollisionShape2D")
	polygon = Helper.find_control(self, "Polygon2D")
	if not polygon:
		if create_polygon:
			if not Engine.is_editor_hint():
				polygon = Polygon2D.new()
				polygon.polygon = [(Vector2.UP + Vector2.LEFT) * Helper.HALF_LENGTH, 
						(Vector2.UP + Vector2.RIGHT) * Helper.HALF_LENGTH, 
						(Vector2.DOWN + Vector2.RIGHT) * Helper.HALF_LENGTH, 
						(Vector2.DOWN + Vector2.LEFT) * Helper.HALF_LENGTH] 
				polygon.color = color
				add_child(polygon)
	occluder = Helper.find_control(self, "LightOccluder2D")
	if not occluder:
		if create_occluder:
			if not Engine.is_editor_hint():
				occluder = LightOccluder2D.new()
				occluder.occluder = OccluderPolygon2D.new()
				occluder.occluder.polygon = polygon.polygon
				add_child(occluder)
	light = Helper.find_control(self, "PointLight2D")
	if light:
		light_base_position = light.position
		light.enabled = false


## The visual-only animator, created on first use. Returns null in the editor
## and for elements without a polygon.
func get_visual() -> VisualAnimator:
	if Engine.is_editor_hint():
		return null
	if not polygon:
		return null
	if not is_instance_valid(visual):
		visual = VisualAnimator.new()
		visual.base = self
		add_child(visual)
	return visual


## World position the camera should follow: the logical position plus the slide
## offset only, so idle wobble and attacks never shake the camera.
func get_camera_anchor() -> Vector2:
	if is_instance_valid(visual):
		return global_position + visual.slide_offset
	return global_position


func is_locked() -> bool:
	return lock_state != null and lock_state.locked


func is_breakable() -> bool:
	return break_dc > 0


func has_key_for_lock(actor: Entity) -> bool:
	if not lock_data or lock_data.key_id == &"":
		return false
	for item: Item in actor.inventory:
		if item and item.data is ItemData:
			if (item.data as ItemData).id == lock_data.key_id:
				return true
	for item: Item in actor.get_equipped_items():
		if item and item.data is ItemData:
			if (item.data as ItemData).id == lock_data.key_id:
				return true
	return false


func attempt_unlock(actor: Entity) -> bool:
	if not lock_data or not lock_state or not lock_state.locked:
		return false
	if not has_key_for_lock(actor):
		return false
	#if has_key_for_lock(actor):
	elif has_key_for_lock(actor):
		lock_state.locked = false
		lock_state.attempts = 0
		walkable = true
		Journal.lock_unlocked(self, actor)
		return true
	# TODO: The following will never run because I just changed the above
	# condition to only work if the entity has the correct key. I may revert 
	# this in the future. I am not sure yet.
	var modifier: int = actor.get_ability_modifier(lock_data.ability)
	if lock_data.skill:
		modifier += actor.get_skill_bonus(lock_data.skill)
	var roll: Dictionary = Dice.roll_d20(modifier)
	if roll["total"] >= lock_data.dc:
		lock_state.locked = false
		lock_state.attempts = 0
		walkable = true
		Journal.lock_unlocked(self, actor)
		return true
	lock_state.attempts += 1
	Journal.lock_failed(self, actor, roll["natural"], lock_data.dc)
	if (lock_state.trapped_armed
			and lock_state.attempts >= lock_data.max_unlock_attempts):
		lock_state.trapped_armed = false
		detonate_trap(actor)
	return false


func attempt_break(actor: Entity) -> bool:
	if break_dc <= 0:
		return false
	var modifier: int = actor.get_ability_modifier(&"STR")
	var roll: Dictionary = Dice.roll_d20(modifier)
	if roll["total"] >= break_dc:
		Journal.object_broken(self, actor)
		if lock_data and lock_data.trap:
			detonate_trap(actor)
		else:
			destroy_object()
		return true
	Journal.object_break_failed(self, actor, roll["natural"], break_dc)
	if (lock_state and lock_state.trapped_armed
			and lock_data and lock_data.trap):
		lock_state.trapped_armed = false
		detonate_trap(actor)
	return false


func detonate_trap(_source: Entity = null) -> void:
	if not lock_data or not lock_data.trap or not lock_data.trap.effect:
		return
	var level: Level = Level.of(self)
	if not level or not level.board:
		return
	var trap: TrapData = lock_data.trap
	var origin: Vector2i = level.board.get_origin(self)
	Journal.trap_triggered(self)
	for entity: Entity in level.board.get_entities():
		if not is_instance_valid(entity) or entity.is_dead:
			continue
		var distance: int = Board.footprint_distance(
				origin,
				1,
				level.board.get_origin(entity),
				entity.tile_size)
		if distance <= trap.radius:
			trap.effect.apply(entity, level.board, level.board.get_origin(entity))
	if trap.destroys_owner:
		destroy_object()


func destroy_object() -> void:
	var level: Level = Level.of(self)
	if level and level.board:
		var origin: Vector2i = level.board.get_origin(self)
		for item: Item in drops:
			if not is_instance_valid(item):
				continue
			if item.get_parent():
				item.get_parent().remove_child(item)
			item.position = Board.tile_to_world(origin)
			if level.items_node:
				level.items_node.add_child(item)
			else:
				level.add_child(item)
			level.board.register(item)
		level.board.unregister(self)
	queue_free()


func toggle_light(toggle: bool) -> void:
	if toggle and not light:
		light = PointLight2D.new()
		light.texture = Helper.RADIAL_LIGHT
		add_child(light)
		light_base_position = light.position
	if not light:
		return
	light.enabled = toggle


func toggle_concealment(toggle: bool) -> void:
	concealed = toggle


## Name shown in the journal and other UI. Subclasses may override it.
func get_display_name() -> String:
	return name
