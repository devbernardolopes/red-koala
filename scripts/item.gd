@tool
class_name Item
extends Base

signal mystic_changed

@export var mystic_modifier: Helper.MysticModifier = Helper.MysticModifier.NONE
## Whether the party has learned this item's [member mystic_modifier]. Once
## revealed it stays revealed for this item, even after it changes hands.
@export var mystic_known: bool = false
@export var properties: Array[PropertyData] = []
@export var is_equipped: bool = false
@export var equipped_offset_override: Vector2 = Vector2.ZERO
@export var enchantment_level: int = 0
@export var damage_element_override: ResistanceData = null

var _flight_hidden_nodes: Dictionary = {}
var equipped_visual_visible: bool = true


func _ready() -> void:
	super._ready()
	if damage_element_override:
		var resistance_particles: ResistanceParticles = ResistanceParticles.new()
		resistance_particles.color = damage_element_override.label_color
		var marker: Marker2D = Helper.find_control(self, "Marker2D")
		if marker:
			resistance_particles.position = marker.position
		add_child(resistance_particles)


func get_display_name() -> String:
	var item_name: String = ""
	var item_data: ItemData = get_item_data()
	if item_data and not item_data.name.is_empty():
		item_name = item_data.name
	else:
		item_name = name
	if enchantment_level > 0:
		item_name = "+%d %s" % [enchantment_level, item_name]
	return item_name


## Item metadata can differ from [member Base.data] for containers whose data
## resource represents their contents.
func get_item_data() -> ItemData:
	return data as ItemData


func get_label_color() -> Color:
	var element: ResistanceData = damage_element_override
	if not element and data is WeaponData:
		element = (data as WeaponData).damage_element
	if element:
		return element.label_color
	return Color.WHITE


func set_equipped_visual_visible(should_be_visible: bool) -> void:
	equipped_visual_visible = should_be_visible
	if polygon:
		polygon.visible = should_be_visible


## Whether [param other] can share a stack with this item. Knowledge of the
## modifier is not part of item identity, but the modifier and enchantment
## level must match.
func is_same_stack_as(other: Item) -> bool:
	if (not is_instance_valid(other)
			or mystic_modifier != other.mystic_modifier
			or enchantment_level != other.enchantment_level):
		return false
	var item_data: ItemData = get_item_data()
	var other_item_data: ItemData = other.get_item_data()
	if item_data != null or other_item_data != null:
		if item_data != other_item_data:
			return false
	if data != null and other.data != null:
		return data == other.data
	return get_display_name() == other.get_display_name()


## Changes the true mystic modifier, for future bless and uncurse effects.
## Knowledge is unaffected: a known item keeps its known state and reports the
## new value, while an unknown item stays unknown. Emits [signal mystic_changed]
## so the holder can refresh the HUD.
func set_mystic_modifier(value: Helper.MysticModifier) -> void:
	if mystic_modifier == value:
		return
	mystic_modifier = value
	mystic_changed.emit()


## Plays a visual-only flight. Logic placement and board registration are owned
## by the action layer, so this method never changes board state.
func play_flight(from_world: Vector2, to_world: Vector2,
		direction: Vector2i) -> void:
	var projectile_visual: Node2D = find_child(
			"ProjectileVisual", true, false) as Node2D
	if not projectile_visual:
		return
	var _collision: Node = Helper.find_control(self, "CollisionShape2D")
	var marker: Node = Helper.find_control(self, "Marker2D")
	_flight_hidden_nodes.clear()
	for child: Node in get_children():
		if not child is CanvasItem:
			continue
		if child == projectile_visual or child == _collision or child == marker:
			continue
		var canvas_child: CanvasItem = child as CanvasItem
		var hide_node: bool = true
		if child is CPUParticles2D or child is GPUParticles2D:
			hide_node = false
		if hide_node:
			_flight_hidden_nodes[child] = canvas_child.visible
			canvas_child.visible = false
	for child: Node in projectile_visual.get_children():
		if child is CPUParticles2D or child is GPUParticles2D:
			continue
	projectile_visual.visible = true
	projectile_visual.rotation = Vector2(direction).angle()
	projectile_visual.position = to_local(from_world)
	var distance: float = from_world.distance_to(to_world) / Helper.LENGTH
	var duration: float = clampf(distance * 0.05, 0.08, 0.4)
	var tween: Tween = create_tween()
	tween.tween_property(
			projectile_visual, "position", Vector2.ZERO, duration)
	tween.finished.connect(_on_flight_finished.bind(projectile_visual))


func _on_flight_finished(projectile_visual: Node2D) -> void:
	projectile_visual.visible = false
	for node: Variant in _flight_hidden_nodes:
		if is_instance_valid(node):
			(node as CanvasItem).visible = _flight_hidden_nodes[node]
	_flight_hidden_nodes.clear()
	if data is WeaponData and (data as WeaponData).gets_destroyed:
		queue_free()
