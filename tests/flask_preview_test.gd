extends Node

## Flask panel previews (new-features-04 phase 1): the glass body and
## liquid nested under the cork are flattened into the preview at their
## true relative transforms, so the whole flask fits the HUD cell instead
## of drawing at the cork's scale. Nested polygons keep their source
## visibility (liquid only while full), root polygons always show, and
## other items preview exactly as authored. Expectations are derived
## from the authored scenes, never from retunable content values.

var failures: PackedStringArray = []
var _potion_data: ConsumableData = null
var _flask_scene: PackedScene = null
var _ax_scene: PackedScene = null
var _arrow_scene: PackedScene = null
var _created_flasks: Array[GlassFlask] = []
var _created_items: Array[Item] = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_potion_data = load(
			"res://resources/items/potions/potion_of_speed.tres") as ConsumableData
	_flask_scene = load(
			"res://scenes/items/tools/glass_flask.tscn") as PackedScene
	_ax_scene = load("res://scenes/items/weapons/ax.tscn") as PackedScene
	_arrow_scene = load(
			"res://scenes/items/weapons/arrow.tscn") as PackedScene
	_expect(_potion_data != null and _flask_scene != null
			and _ax_scene != null and _arrow_scene != null,
			"Flask preview test content should load.")
	if _potion_data and _flask_scene and _ax_scene and _arrow_scene:
		await _test_flask_preview(false)
		await _test_flask_preview(true)
		await _test_other_items_unchanged()

	for flask: GlassFlask in _created_flasks:
		if is_instance_valid(flask):
			flask.free()
	for item: Item in _created_items:
		if is_instance_valid(item):
			item.free()
	await get_tree().process_frame
	if failures.is_empty():
		print("Flask preview tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _test_flask_preview(full: bool) -> void:
	var state_label: String = "full" if full else "empty"
	var flask: GlassFlask = _make_flask(full)
	add_child(flask)
	await get_tree().process_frame
	_expect((flask.liquid_amount > 0) == full,
			"The %s flask fixture should %s hold liquid."
			% [state_label, "still" if full else "not"])
	var source_liquid: Polygon2D = flask.liquid
	_expect(source_liquid != null
			and source_liquid.visible == (flask.liquid_amount > 0),
			"The %s flask's source liquid should show only while full."
			% state_label)
	var expected_count: int = _regular_polygon_count(flask)
	_expect(flask.get_active_polygons().size() == expected_count,
			"The %s flask should expose every nested regular polygon."
			% state_label)

	var visual: HudItemVisual = _make_preview(flask)
	_expect(visual._preview != null
			and visual._preview.get_child_count() == expected_count,
			("The %s flask preview should draw every regular polygon "
			+ "flattened.") % state_label)
	var flattened: bool = true
	var glass_visible: bool = true
	for child: Node in visual._preview.get_children():
		var preview_polygon: Polygon2D = child as Polygon2D
		if preview_polygon == null or preview_polygon.get_child_count() > 0:
			flattened = false
		elif preview_polygon.name != source_liquid.name:
			glass_visible = glass_visible and preview_polygon.visible
	_expect(flattened,
			("Preview polygons of the %s flask should carry no cloned "
			+ "children.") % state_label)
	_expect(glass_visible,
			"The cork and glass of the %s flask should show in preview."
			% state_label)
	var preview_liquid: Polygon2D = _preview_polygon_named(
			visual, source_liquid.name)
	_expect(preview_liquid != null
			and preview_liquid.visible == source_liquid.visible,
			("The preview liquid should keep the source visibility of the "
			+ "%s flask.") % state_label)
	_expect(preview_liquid != null
			and preview_liquid.material is ShaderMaterial,
			"The preview liquid should keep its shader material.")
	_expect_preview_fits(visual, "the %s flask" % state_label)
	visual.free()


func _test_other_items_unchanged() -> void:
	# Ax: one regular textured quad plus an equipped set that never
	# previews, so the preview is that single polygon, fitted and centred.
	var ax: Item = _ax_scene.instantiate() as Item
	_created_items.append(ax)
	add_child(ax)
	await get_tree().process_frame
	_expect(ax.get_active_polygons().size()
			== _regular_polygon_count(ax),
			"The ax should expose only its regular polygon.")
	var ax_visual: HudItemVisual = _make_preview(ax)
	_expect(ax_visual._preview != null
			and ax_visual._preview.get_child_count() == 1
			and (ax_visual._preview.get_child(0) as Polygon2D).visible
			and ax_visual._preview.get_child(0).get_child_count() == 0,
			"The ax preview should draw its single regular polygon.")
	if ax_visual._preview != null and ax_visual._preview.get_child_count() == 1:
		var ax_preview: Polygon2D = (
				ax_visual._preview.get_child(0) as Polygon2D)
		_expect(ax_preview.texture == ax.get_active_polygons()[0].texture,
				"The ax preview should use the regular polygon's texture.")
	_expect_preview_fits(ax_visual, "the ax")
	ax_visual.free()

	# Arrow: a regular polygon with one nested child, plus a projectile
	# set that never previews.
	var arrow: Item = _arrow_scene.instantiate() as Item
	_created_items.append(arrow)
	add_child(arrow)
	await get_tree().process_frame
	_expect(arrow.get_active_polygons().size()
			== _regular_polygon_count(arrow),
			"The arrow should expose its regular polygons only, never "
			+ "the projectile set.")
	var arrow_visual: HudItemVisual = _make_preview(arrow)
	_expect(arrow_visual._preview != null
			and arrow_visual._preview.get_child_count()
			== _regular_polygon_count(arrow),
			"The arrow preview should draw each regular polygon once.")
	_expect_preview_fits(arrow_visual, "the arrow")
	arrow_visual.free()

	# Synthetic centred square: the plain root-polygon preview (scale
	# from the authored extent, centred in the cell) is unchanged.
	var synthetic: Item = Item.new()
	_created_items.append(synthetic)
	var square: Polygon2D = Polygon2D.new()
	square.polygon = PackedVector2Array([
		Vector2(-4, -4), Vector2(4, -4), Vector2(4, 4), Vector2(-4, 4),
	])
	synthetic.add_child(square)
	add_child(synthetic)
	await get_tree().process_frame
	var synthetic_visual: HudItemVisual = _make_preview(synthetic)
	var expected_scale: float = (
			(HudItemVisual.CELL_SIZE - HudItemVisual.PREVIEW_MARGIN * 2.0)
			/ 8.0)
	_expect(synthetic_visual._preview != null
			and synthetic_visual._preview.scale.is_equal_approx(
					Vector2.ONE * expected_scale)
			and synthetic_visual._preview.position.is_equal_approx(
					Vector2(HudItemVisual.CELL_SIZE,
							HudItemVisual.CELL_SIZE) * 0.5)
			and synthetic_visual._preview.get_child_count() == 1
			and (synthetic_visual._preview.get_child(0)
					as Polygon2D).visible,
			"A plain centred square should preview at the fitted scale, "
			+ "centred in the cell.")
	synthetic_visual.free()


func _make_flask(full: bool) -> GlassFlask:
	var flask: GlassFlask = _flask_scene.instantiate() as GlassFlask
	if full:
		flask.data = _potion_data
	_created_flasks.append(flask)
	return flask


func _make_preview(item: Item) -> HudItemVisual:
	var visual: HudItemVisual = HudItemVisual.new()
	add_child(visual)
	visual.setup(item)
	return visual


## The preview of [param label] should sit centred in the cell with its
## longest side spanning the available preview area.
func _expect_preview_fits(visual: HudItemVisual, label: String) -> void:
	var bounds: Dictionary = _preview_bounds(visual)
	_expect(bool(bounds["has_points"]),
			"The preview of %s should have geometry." % label)
	if not bool(bounds["has_points"]):
		return
	var min_point: Vector2 = bounds["min"]
	var max_point: Vector2 = bounds["max"]
	var cell: float = HudItemVisual.CELL_SIZE
	var available: float = cell - HudItemVisual.PREVIEW_MARGIN * 2.0
	var tolerance: float = 0.01
	_expect(min_point.x >= -tolerance and min_point.y >= -tolerance
			and max_point.x <= cell + tolerance
			and max_point.y <= cell + tolerance,
			"The preview of %s should fit within the cell." % label)
	var centre: Vector2 = (min_point + max_point) * 0.5
	var cell_centre: Vector2 = Vector2(cell, cell) * 0.5
	_expect(absf(centre.x - cell_centre.x) <= tolerance
			and absf(centre.y - cell_centre.y) <= tolerance,
			"The preview of %s should be centred in the cell." % label)
	var extent: Vector2 = max_point - min_point
	_expect(absf(maxf(extent.x, extent.y) - available) <= tolerance,
			"The preview of %s should span the available area." % label)


func _preview_bounds(visual: HudItemVisual) -> Dictionary:
	var result: Dictionary = {
		"min": Vector2.INF,
		"max": -Vector2.INF,
		"has_points": false,
	}
	if visual._preview == null:
		return result
	for child: Node in visual._preview.get_children():
		var polygon: Polygon2D = child as Polygon2D
		if polygon == null:
			continue
		var combined: Transform2D = visual._preview.transform * polygon.transform
		for point: Vector2 in polygon.polygon:
			var drawn_point: Vector2 = combined * (point + polygon.offset)
			var min_point: Vector2 = result["min"]
			var max_point: Vector2 = result["max"]
			result["min"] = min_point.min(drawn_point)
			result["max"] = max_point.max(drawn_point)
			result["has_points"] = true
	return result


func _preview_polygon_named(
		visual: HudItemVisual, polygon_name: StringName) -> Polygon2D:
	if visual._preview == null:
		return null
	for child: Node in visual._preview.get_children():
		if child.name == polygon_name:
			return child as Polygon2D
	return null


## Polygon2D descendants of [param root] outside the alternative visual
## sets (equipped, projectile, visual states, quantity tiers).
func _regular_polygon_count(root: Node) -> int:
	var count: int = 0
	for child: Node in root.get_children():
		if (child.name == &"EquippedVisual"
				or child.name == &"ProjectileVisual"
				or child.name == &"VisualStates"
				or child.name == &"QuantityVisuals"):
			continue
		if child is Polygon2D:
			count += 1
		count += _regular_polygon_count(child)
	return count


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)
