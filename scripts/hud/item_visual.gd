class_name HudItemVisual
extends Control

## Draws a scaled-down preview of an [Item] by duplicating its active
## regular polygons (see [method Item.get_active_polygons]). Items author
## their looks as polygons (sometimes several, sometimes nested, sometimes
## in quantity tiers), so a copy is the most faithful and cheapest way to
## render them in the HUD.

const CELL_SIZE: float = 24.0
const PREVIEW_MARGIN: float = 3.0

## Edge length of the square preview [method setup] draws into. Row
## previews keep [constant CELL_SIZE]; the info panel enlarges its copy
## through the scene.
@export var preview_size: float = CELL_SIZE
const SPELL_ICON_SHADER: Shader = preload(
		"res://shaders/grimoire_spell_icon.gdshader")

var _preview: Node2D = null
var _icon: TextureRect = null


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## Replaces the current preview with the active regular polygons of
## [param item] (see [method Item.get_active_polygons]), independent of their
## world visibility: quantity tiers preview at the item's current quantity,
## and the equipped-only set is never previewed. Nested polygons are the
## exception: they keep their source visibility, so a flask's liquid only
## draws while the flask holds any. Passing [code]null[/code] only clears
## it.
func setup(item: Item) -> void:
	if not item:
		clear()
		return
	_setup_polygons(item.get_active_polygons(), item)


## Replaces the current preview with [param entity]'s in-game look: every
## visible polygon under its body polygon (equipped items included, in draw
## order), flattened like item previews. Level/fog visibility above the body
## polygon is ignored, so members on other levels still preview. When the
## body polygon hides behind a visual state, falls back to the entity's own
## visible state polygons.
func setup_entity(entity: Entity) -> void:
	clear()
	if not is_instance_valid(entity) or not entity.polygon:
		return
	var source_polygons: Array[Polygon2D] = []
	_collect_visible_polygons(entity.polygon, true, source_polygons)
	if source_polygons.is_empty():
		for child: Node in entity.get_children():
			_collect_visible_polygons(child, true, source_polygons)
	if source_polygons.is_empty():
		return
	_setup_polygons(source_polygons, entity.polygon)


## Collects the [Polygon2D] descendants of [param node] whose whole local
## visibility chain from [param node] down is shown, in tree (draw) order.
func _collect_visible_polygons(node: Node, parent_visible: bool,
		polygons: Array[Polygon2D]) -> void:
	var visible_chain: bool = parent_visible
	if node is CanvasItem:
		visible_chain = parent_visible and (node as CanvasItem).visible
	if node is Polygon2D and visible_chain:
		polygons.append(node as Polygon2D)
	for child: Node in node.get_children():
		_collect_visible_polygons(child, visible_chain, polygons)


func _setup_polygons(source_polygons: Array[Polygon2D], root: Node) -> void:
	clear()
	var polygons: Array[Polygon2D] = []
	for polygon: Polygon2D in source_polygons:
		var _duplicate: Polygon2D = polygon.duplicate() as Polygon2D
		# Duplicates clone the whole subtree, but every polygon is drawn
		# flattened under the preview, so drop the cloned children and
		# place this copy where the source sits inside the item.
		while _duplicate.get_child_count() > 0:
			var cloned_child: Node = _duplicate.get_child(0)
			_duplicate.remove_child(cloned_child)
			cloned_child.free()
		_duplicate.transform = _relative_transform(root, polygon)
		if not _is_nested_polygon(root, polygon):
			_duplicate.visible = true
		polygons.append(_duplicate)
	if polygons.is_empty():
		return
	var geometry: Dictionary = {
		"min": Vector2.INF,
		"max": -Vector2.INF,
		"has_points": false,
	}
	for polygon: Polygon2D in polygons:
		for point: Vector2 in polygon.polygon:
			var _point: Vector2 = polygon.transform * (point + polygon.offset)
			var _min_point: Vector2 = geometry["min"]
			var _max_point: Vector2 = geometry["max"]
			geometry["min"] = _min_point.min(_point)
			geometry["max"] = _max_point.max(_point)
			geometry["has_points"] = true
	if not bool(geometry["has_points"]):
		for polygon: Polygon2D in polygons:
			polygon.free()
		return
	var min_point: Vector2 = geometry["min"]
	var max_point: Vector2 = geometry["max"]
	_preview = Node2D.new()
	add_child(_preview)
	for polygon: Polygon2D in polygons:
		_preview.add_child(polygon)
	var extent: Vector2 = max_point - min_point
	var longest: float = maxf(extent.x, extent.y)
	var available: float = preview_size - PREVIEW_MARGIN * 2.0
	var preview_scale: float = available / longest if longest > 0.0 else 1.0
	_preview.scale = Vector2.ONE * preview_scale
	_preview.position = (
			Vector2(preview_size, preview_size) * 0.5
			- ((min_point + max_point) * 0.5) * preview_scale)


## Displays a spell texture with its black pixels made transparent.
func setup_texture(texture: Texture2D, accent_color: Color) -> void:
	clear()
	if not texture:
		return
	_icon = TextureRect.new()
	_icon.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_icon.texture = texture
	_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var icon_material: ShaderMaterial = ShaderMaterial.new()
	icon_material.shader = SPELL_ICON_SHADER
	icon_material.set_shader_parameter("accent_color", accent_color)
	_icon.material = icon_material
	add_child(_icon)


## Whether [param polygon] sits below another polygon inside [param root].
## Root polygons (direct children, and quantity-tier polygons) are always
## shown in previews, while nested ones keep their authored visibility,
## so a flask's liquid only draws while the flask holds any.
func _is_nested_polygon(root: Node, polygon: Polygon2D) -> bool:
	var cursor: Node = polygon.get_parent()
	while cursor != null and cursor != root:
		if cursor is Polygon2D:
			return true
		cursor = cursor.get_parent()
	return false


## [param node]'s transform relative to [param root], accumulated down the
## ancestor chain between them (both exclusive of [param root] itself).
func _relative_transform(root: Node, node: Node) -> Transform2D:
	var chain: Array[Node] = []
	var cursor: Node = node
	while cursor != null and cursor != root:
		chain.append(cursor)
		cursor = cursor.get_parent()
	var relative: Transform2D = Transform2D.IDENTITY
	for index: int in range(chain.size() - 1, -1, -1):
		var ancestor: Node = chain[index]
		if ancestor is Node2D:
			relative = relative * (ancestor as Node2D).transform
	return relative


## Removes the current preview, if any.
func clear() -> void:
	if is_instance_valid(_icon):
		remove_child(_icon)
		_icon.queue_free()
		_icon = null
	if is_instance_valid(_preview):
		remove_child(_preview)
		_preview.queue_free()
		_preview = null
