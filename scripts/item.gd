@tool
class_name Item
extends Base

signal mystic_changed
signal enchantment_changed
signal quantity_changed
## Emitted when a flight started by [method play_flight] or
## [method play_thrown_flight] lands, before any destroyed item frees
## itself. Callers defer hit resolution to this signal.
signal arrived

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
## How many identical copies this node represents, clamped to 1 or more.
## Only meaningful for stackable items ([member ItemData.stackable]): other
## items always report 1 through the getter, whatever value was assigned, so
## assigning before [member Base.data] is set cannot lose the amount.
## Assigning refreshes the quantity-tier visual and emits
## [signal quantity_changed] when the effective amount actually changes;
## safe to assign before entering the tree.
@export var quantity: int = 1:
	get:
		return _quantity if is_stackable() else 1
	set(value):
		var clamped_quantity: int = maxi(1, value)
		if clamped_quantity == _quantity:
			return
		var previous_quantity: int = quantity
		_quantity = clamped_quantity
		_refresh_quantity_visual()
		if is_stackable() and clamped_quantity != previous_quantity:
			quantity_changed.emit()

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
## Backing field for [member quantity]; see its getter for the masking rule.
var _quantity: int = 1
## Cached [code]QuantityVisuals[/code] root whose tier children were parsed
## into [member _quantity_tiers]; null until the first successful resolve.
var _quantity_root: Node2D = null
var _quantity_tiers_ready: bool = false
## Minimum quantity -> tier node under [code]QuantityVisuals[/code].
var _quantity_tiers: Dictionary[int, Node2D] = {}
var _quantity_thresholds: Array[int] = []


func _ready() -> void:
	super._ready()
	_equipped_visual = get_node_or_null("EquippedVisual") as Node2D
	_refresh_quantity_visual()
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
## `EquippedVisual` visibility does not depend on visual states. When the
## item authors quantity tiers, the `QuantityVisuals` root follows the same
## regular decision (its active tier is picked by [method
## _refresh_quantity_visual]), so tiers never compete with the equipped set.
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
	var quantity_root: Node2D = _get_quantity_root()
	if quantity_root and quantity_root.visible != show_regular_visual:
		quantity_root.visible = show_regular_visual
	if equipped_visual and equipped_visual.visible != show_equipped_visual:
		equipped_visual.visible = show_equipped_visual


## The optional `EquippedVisual` direct child, resolved lazily so refreshes
## also work before [_ready] has cached it (or if it is added afterwards).
func _get_equipped_visual() -> Node2D:
	if not is_instance_valid(_equipped_visual):
		_equipped_visual = get_node_or_null("EquippedVisual") as Node2D
	return _equipped_visual


## Whether copies of this item can stack into one node; see
## [member quantity].
func is_stackable() -> bool:
	var item_data: ItemData = get_item_data()
	return item_data != null and item_data.stackable


## Total weight of every copy this node represents.
func get_total_weight() -> float:
	var item_data: ItemData = get_item_data()
	if item_data == null:
		return 0.0
	return item_data.weight * float(quantity)


func _on_data_changed() -> void:
	# Stackability follows the data, so the effective quantity and its tier
	# can change when the data does.
	_refresh_quantity_visual()


## The optional `QuantityVisuals` direct child holding one Node2D per
## quantity tier, named by its minimum quantity ("1", "2", "10", ...).
func _get_quantity_root() -> Node2D:
	return get_node_or_null("QuantityVisuals") as Node2D


## Parses the tier children once per `QuantityVisuals` root, warning (once)
## on names that are not positive integers or thresholds already claimed.
func _ensure_quantity_tiers() -> void:
	var root: Node2D = _get_quantity_root()
	if _quantity_tiers_ready and root == _quantity_root:
		return
	_quantity_root = root
	_quantity_tiers_ready = true
	_quantity_tiers.clear()
	_quantity_thresholds.clear()
	if root == null:
		return
	for child: Node in root.get_children():
		if not child is Node2D:
			continue
		var tier_name: String = String(child.name)
		if not tier_name.is_valid_int():
			push_warning(
					"%s QuantityVisuals child %s is not a minimum quantity; "
					+ "skipping." % [name, tier_name])
			continue
		var threshold: int = tier_name.to_int()
		if threshold < 1 or _quantity_tiers.has(threshold):
			push_warning(
					"%s QuantityVisuals threshold %d is invalid or "
					+ "duplicated; skipping." % [name, threshold])
			continue
		_quantity_tiers[threshold] = child as Node2D
		_quantity_thresholds.append(threshold)
	_quantity_thresholds.sort()


## The tier for the current [member quantity]: the highest authored
## threshold not above it, or null when the item authors no tiers (or none
## low enough, in which case the default polygon shows as before).
func _get_quantity_tier() -> Node2D:
	_ensure_quantity_tiers()
	var selected: Node2D = null
	for threshold: int in _quantity_thresholds:
		if threshold > quantity:
			break
		selected = _quantity_tiers[threshold]
	return selected


## Shows the tier matching [member quantity] (hiding the rest) and points
## [member Base.polygon] at that tier's first polygon, so [VisualAnimator],
## colour and flight code keep acting on the visible art. No-op on the
## polygon side for items without tiers. Safe before entering the tree.
func _refresh_quantity_visual() -> void:
	_ensure_quantity_tiers()
	var tier: Node2D = _get_quantity_tier()
	for threshold: int in _quantity_thresholds:
		var tier_node: Node2D = _quantity_tiers[threshold]
		var tier_visible: bool = tier_node == tier
		if tier_node.visible != tier_visible:
			tier_node.visible = tier_visible
	if tier:
		var tier_polygon: Polygon2D = _find_first_polygon(tier)
		if tier_polygon and tier_polygon != polygon:
			polygon = tier_polygon
	_refresh_visual_mode()


func _find_first_polygon(node: Node) -> Polygon2D:
	if node is Polygon2D:
		return node as Polygon2D
	for child: Node in node.get_children():
		var found: Polygon2D = _find_first_polygon(child)
		if found:
			return found
	return null


func _collect_polygons(node: Node, result: Array[Polygon2D]) -> void:
	# The equipped, projectile, visual-state and quantity-tier roots are
	# alternative visual sets, never part of the regular set (mirroring
	# [method Base._find_default_polygon]); a quantity tier is collected by
	# calling this on the tier node itself, never on its root.
	if (node.name == &"EquippedVisual"
			or node.name == &"ProjectileVisual"
			or node.name == &"VisualStates"
			or node.name == &"QuantityVisuals"):
		return
	if node is Polygon2D:
		result.append(node as Polygon2D)
	for child: Node in node.get_children():
		_collect_polygons(child, result)


## The regular polygons representing this item right now, for panel
## previews: the quantity tier's polygons when tiers are authored, else
## every polygon nested under the regular roots, so art authored below a
## top-level polygon (such as a flask's glass body and liquid under its
## cork) previews at its true bounds. The `EquippedVisual` set is never
## included, mirroring the HUD's rule that previews always use the regular
## visuals, equipped or not.
func get_active_polygons() -> Array[Polygon2D]:
	var result: Array[Polygon2D] = []
	var tier: Node2D = _get_quantity_tier()
	if tier:
		_collect_polygons(tier, result)
		return result
	for child: Node in get_children():
		if child.name == &"EquippedVisual":
			continue
		var container: Node2D = child as Node2D
		if container != null and not child is Polygon2D and not container.visible:
			# A hidden plain container is a backup or alternate set, not
			# regular art. A hidden Polygon2D root still previews (an
			# equipped item hides it), and nested polygons are collected
			# regardless of their own visibility.
			continue
		_collect_polygons(child, result)
	return result


## Splits [param amount] copies into a new, unequipped [Item] (not yet in
## the tree) sharing this stack's identity, reducing this stack by the same
## amount. Only partial splits are valid: moving the whole stack is the
## caller's job with the node itself. Returns null, changing nothing, when
## the split is invalid.
func split(amount: int) -> Item:
	if not is_stackable() or amount < 1 or amount >= quantity:
		return null
	var copy_item: Item = _make_split_copy(amount)
	if copy_item == null:
		return null
	quantity -= amount
	return copy_item


func _make_split_copy(amount: int) -> Item:
	var copy_item: Item = null
	var scene_path: String = scene_file_path
	if not scene_path.is_empty():
		var packed_scene: PackedScene = load(scene_path) as PackedScene
		if packed_scene:
			var instance_node: Node = packed_scene.instantiate()
			if instance_node is Item:
				copy_item = instance_node as Item
			else:
				instance_node.free()
	if copy_item == null:
		copy_item = duplicate() as Item
		if copy_item:
			# Duplicated script caches still point at the original's
			# children; reset the lazy resolves so they rebind to the copy.
			copy_item._equipped_visual = null
			copy_item._quantity_root = null
			copy_item._quantity_tiers_ready = false
			copy_item._quantity_tiers.clear()
			copy_item._quantity_thresholds.clear()
			copy_item._flight_hidden_nodes.clear()
			copy_item._thrown_flight_offsets.clear()
			copy_item.polygon = copy_item._find_first_polygon(copy_item)
	if copy_item == null:
		return null
	copy_item.data = data
	copy_item.mystic_modifier = mystic_modifier
	copy_item.mystic_known = mystic_known
	copy_item.enchantment_level = enchantment_level
	copy_item.damage_element_override = damage_element_override
	copy_item.properties = properties.duplicate()
	copy_item.is_equipped = false
	copy_item.position = position
	copy_item.quantity = amount
	return copy_item


## Adds [param other]'s quantity to this stack and returns how many copies
## were added. [param other] is left unchanged; the caller disposes of it.
## Returns 0 unless both items can share a stack ([method
## is_same_stack_as]), so mystic modifier and enchantment level must match.
func merge_from(other: Item) -> int:
	if (not is_instance_valid(other) or other == self or not is_stackable()
			or not is_same_stack_as(other)):
		return 0
	var amount: int = other.quantity
	quantity += amount
	return amount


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
## by the action layer, so this method never changes board state. Returns
## whether a flight actually started (the item authors a
## `ProjectileVisual` set); on arrival [signal arrived] fires. Callers
## resolve the hit on arrival when a flight started, immediately otherwise.
func play_flight(from_world: Vector2, to_world: Vector2,
		direction: Vector2i) -> bool:
	var projectile_visual: Node2D = find_child(
			"ProjectileVisual", true, false) as Node2D
	if not projectile_visual:
		return false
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
	return true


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
## as flask breakage) when the flight ends; [signal arrived] fires then too.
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
	arrived.emit()


func _on_flight_finished(projectile_visual: Node2D) -> void:
	projectile_visual.visible = false
	for node: Variant in _flight_hidden_nodes:
		if is_instance_valid(node):
			(node as CanvasItem).visible = _flight_hidden_nodes[node]
	_flight_hidden_nodes.clear()
	_refresh_visual_mode()
	arrived.emit()
	if data is WeaponData and (data as WeaponData).gets_destroyed:
		queue_free()
