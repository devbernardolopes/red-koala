@tool
class_name Item
extends Base

signal mystic_changed
signal enchantment_changed

@export var mystic_modifier: Helper.MysticModifier = Helper.MysticModifier.NONE
## Whether the party has learned this item's [member mystic_modifier]. Once
## revealed it stays revealed for this item, even after it changes hands.
@export var mystic_known: bool = false
@export var properties: Array[PropertyData] = []
## Whether this item is currently equipped on an entity. Assigning it
## refreshes which visual set shows; safe to assign before entering the tree.
@export var is_equipped: bool = false:
	set(value):
		is_equipped = value
		_refresh_visual_mode()
@export var equipped_offset_override: Vector2 = Vector2.ZERO
## Enchantment level, clamped to 0 or more (also for scene-authored
## values). Emits [signal enchantment_changed] when it actually changes so
## a holder can refresh the bonuses and HUD rows that depend on it.
@export var enchantment_level: int = 0:
	set(value):
		var clamped_level: int = maxi(0, value)
		if clamped_level == enchantment_level:
			return
		enchantment_level = clamped_level
		enchantment_changed.emit()
@export var damage_element_override: ResistanceData = null

var _flight_hidden_nodes: Dictionary = {}
## Regular visual nodes offset by [method play_thrown_flight], mapped to the
## position each one returns to when the flight finishes.
var _thrown_flight_offsets: Dictionary = {}
var _equipped_visual: Node2D = null
## Whether the slot holding this item draws equipped visuals, as reported by
## [method Entity._sort_equipped_items] through
## [method set_equipped_visual_visible]. Only read while equipped.
var _slot_draws_equipped_visual: bool = true
var _visual_state_allows_regular: bool = true


func _ready() -> void:
	super._ready()
	_equipped_visual = get_node_or_null("EquippedVisual") as Node2D
	_refresh_visual_mode()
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


## Name shown in HUD panels. Subclasses may add detail such as a wand's
## remaining charges; [method get_display_name] stays unchanged for the
## journal, sorting and stack identity.
func get_panel_name() -> String:
	return get_display_name()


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


## Reports whether the slot holding this item draws equipped visuals (from
## [member AnatomyData.draw_equipped_item_visual]). [Entity] calls this for
## every equipped item; the regular/equipped set split is then derived in
## [method _refresh_visual_mode].
func set_equipped_visual_visible(slot_draws_visual: bool) -> void:
	_slot_draws_equipped_visual = slot_draws_visual
	_refresh_visual_mode()


## Combines the visual-state selection with the equipped mode: the regular
## polygons ([member Base.polygon] and its nested children) show unless the
## item is equipped, while an `EquippedVisual` child (when authored) shows
## only while equipped in a slot that draws visuals. Items without an
## `EquippedVisual` keep the regular polygons whenever the slot draws them.
## `EquippedVisual` visibility does not depend on visual states.
func _refresh_visual_mode() -> void:
	var equipped_visual: Node2D = _get_equipped_visual()
	var show_equipped_visual: bool = (
			equipped_visual != null
			and is_equipped
			and _slot_draws_equipped_visual)
	var show_regular_visual: bool = _visual_state_allows_regular and (
			not is_equipped
			or (equipped_visual == null and _slot_draws_equipped_visual))
	if polygon and polygon.visible != show_regular_visual:
		polygon.visible = show_regular_visual
	if equipped_visual and equipped_visual.visible != show_equipped_visual:
		equipped_visual.visible = show_equipped_visual


## The optional `EquippedVisual` direct child, resolved lazily so refreshes
## also work before [_ready] has cached it (or if it is added afterwards).
func _get_equipped_visual() -> Node2D:
	if not is_instance_valid(_equipped_visual):
		_equipped_visual = get_node_or_null("EquippedVisual") as Node2D
	return _equipped_visual


## [FogOfWar] owns board-item visibility, concealment included, so
## concealment never writes [member visible] here; it only keeps a
## concealed item's light dark. Equipped items are not fog-managed and
## stay as their holder's visuals draw them.
func _apply_concealment() -> void:
	if Engine.is_editor_hint():
		return
	_apply_concealment_light()


func _apply_default_polygon_visual_state(state_allows_default: bool) -> void:
	_visual_state_allows_regular = state_allows_default
	_refresh_visual_mode()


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


## Marks the modifier as learned by use (drinking or reading), so holders
## refreshing on [signal mystic_changed] can show it. Knowledge is sticky:
## an already known item emits nothing.
func reveal_mystic_modifier() -> void:
	if mystic_known:
		return
	mystic_known = true
	mystic_changed.emit()


## Whether this item can hold charges (wands do). Non-chargeable items
## report no charges and refuse additions.
func is_chargeable() -> bool:
	return false


## Current charge count; see [method is_chargeable].
func get_charges() -> int:
	return 0


## Maximum charges this item can hold; see [method is_chargeable].
func get_max_charges() -> int:
	return 0


## Adds charges up to the maximum and returns how many were actually added.
func add_charges(_amount: int) -> int:
	return 0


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
	var equipped_visual: Node2D = _get_equipped_visual()
	_flight_hidden_nodes.clear()
	for child: Node in get_children():
		if not child is CanvasItem:
			continue
		if (child == projectile_visual or child == _collision
				or child == marker or child == equipped_visual):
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
	# The equipped set is never shown in flight, and is not part of the
	# hide/restore bookkeeping above, so finishing cannot reveal it.
	if equipped_visual:
		equipped_visual.visible = false
	projectile_visual.visible = true
	projectile_visual.rotation = Vector2(direction).angle()
	projectile_visual.position = to_local(from_world)
	var distance: float = from_world.distance_to(to_world) / Helper.LENGTH
	var duration: float = clampf(distance * 0.05, 0.08, 0.4)
	var tween: Tween = create_tween()
	tween.tween_property(
			projectile_visual, "position", Vector2.ZERO, duration)
	tween.finished.connect(_on_flight_finished.bind(projectile_visual))


## Plays a visual-only thrown flight from [param from_world] to
## [param to_world]. Unlike [method play_flight], the item's regular visuals
## travel (not the projectile set), and nothing is freed on arrival, so a
## thrown item survives landing intact. The item itself is already
## registered at the landing tile, so its own [member Node2D.position] is
## never tweened: only the regular visual children are offset, starting at
## [method Node2D.to_local] of [param from_world] and returning to their
## authored positions. Collision, marker, particles and the projectile and
## equipped visual sets are left alone. Returns the flight tween, or null
## when there was nothing to animate, so callers can run landing logic (such
## as flask breakage) when the flight ends.
func play_thrown_flight(from_world: Vector2, to_world: Vector2) -> Tween:
	var _collision: Node = Helper.find_control(self, "CollisionShape2D")
	var marker: Node = Helper.find_control(self, "Marker2D")
	var equipped_visual: Node2D = _get_equipped_visual()
	var projectile_visual: Node2D = find_child(
			"ProjectileVisual", true, false) as Node2D
	_thrown_flight_offsets.clear()
	for child: Node in get_children():
		if not child is CanvasItem:
			continue
		if (child == _collision or child == marker
				or child == equipped_visual or child == projectile_visual
				or child is CPUParticles2D or child is GPUParticles2D):
			continue
		var canvas_child: CanvasItem = child as CanvasItem
		if not canvas_child.visible:
			continue
		var _visual: Node2D = canvas_child as Node2D
		if not _visual:
			continue
		_thrown_flight_offsets[_visual] = _visual.position
		_visual.position = to_local(from_world)
	if _thrown_flight_offsets.is_empty():
		return null
	var distance: float = from_world.distance_to(to_world) / Helper.LENGTH
	var duration: float = clampf(distance * 0.05, 0.08, 0.4)
	var tween: Tween = create_tween()
	tween.set_parallel(true)
	for visual_node: Variant in _thrown_flight_offsets.keys():
		var _visual: Node2D = visual_node as Node2D
		tween.tween_property(
				_visual, "position", _thrown_flight_offsets[visual_node], duration)
	tween.finished.connect(_on_thrown_flight_finished)
	return tween


func _on_thrown_flight_finished() -> void:
	for visual_node: Variant in _thrown_flight_offsets.keys():
		if is_instance_valid(visual_node):
			(visual_node as Node2D).position = _thrown_flight_offsets[visual_node]
	_thrown_flight_offsets.clear()


func _on_flight_finished(projectile_visual: Node2D) -> void:
	projectile_visual.visible = false
	for node: Variant in _flight_hidden_nodes:
		if is_instance_valid(node):
			(node as CanvasItem).visible = _flight_hidden_nodes[node]
	_flight_hidden_nodes.clear()
	_refresh_visual_mode()
	if data is WeaponData and (data as WeaponData).gets_destroyed:
		queue_free()
