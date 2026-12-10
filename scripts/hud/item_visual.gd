class_name HudItemVisual
extends Control

## Draws a scaled-down preview of an [Item] by duplicating its [Polygon2D]
## children. Items author their looks as polygons (sometimes several, sometimes
## nested), so a copy is the most faithful and cheapest way to render them in
## the HUD.

const CELL_SIZE: float = 24.0
const PREVIEW_MARGIN: float = 3.0
const SPELL_ICON_SHADER: Shader = preload(
		"res://shaders/grimoire_spell_icon.gdshader")

var _preview: Node2D = null
var _icon: TextureRect = null


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## Replaces the current preview with the polygons of [param item], independent
## of their world visibility. Passing [code]null[/code] only clears it.
func setup(item: Item) -> void:
	clear()
	if not item:
		return
	var polygons: Array[Polygon2D] = []
	for child: Node in item.get_children():
		if child.name == &"EquippedVisual":
			continue
		if not child is Polygon2D:
			continue
		var polygon: Polygon2D = child as Polygon2D
		var _duplicate: Polygon2D = polygon.duplicate() as Polygon2D
		_duplicate.visible = true
		polygons.append(_duplicate)
	if polygons.is_empty():
		return
	var geometry: Dictionary = {
		"min": Vector2.INF,
		"max": -Vector2.INF,
		"has_points": false,
	}
	for child: Node in item.get_children():
		_collect_preview_geometry(child, Transform2D.IDENTITY, geometry)
	if not bool(geometry["has_points"]):
		return
	var min_point: Vector2 = geometry["min"]
	var max_point: Vector2 = geometry["max"]
	_preview = Node2D.new()
	add_child(_preview)
	for polygon: Polygon2D in polygons:
		_preview.add_child(polygon)
	var extent: Vector2 = max_point - min_point
	var longest: float = maxf(extent.x, extent.y)
	var available: float = CELL_SIZE - PREVIEW_MARGIN * 2.0
	var preview_scale: float = available / longest if longest > 0.0 else 1.0
	_preview.scale = Vector2.ONE * preview_scale
	_preview.position = (
			Vector2(CELL_SIZE, CELL_SIZE) * 0.5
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


func _collect_preview_geometry(
		node: Node,
		parent_transform: Transform2D,
		geometry: Dictionary) -> void:
	# Panel previews always use the regular visual set, never the
	# equipped-only one.
	if node.name == &"EquippedVisual":
		return
	var _node_transform: Transform2D = parent_transform
	if node is Node2D:
		_node_transform = parent_transform * (node as Node2D).transform
	if node is Polygon2D:
		var polygon: Polygon2D = node as Polygon2D
		for point: Vector2 in polygon.polygon:
			var _point: Vector2 = _node_transform * (point + polygon.offset)
			var _min_point: Vector2 = geometry["min"]
			var _max_point: Vector2 = geometry["max"]
			geometry["min"] = _min_point.min(_point)
			geometry["max"] = _max_point.max(_point)
			geometry["has_points"] = true
	for child: Node in node.get_children():
		_collect_preview_geometry(child, _node_transform, geometry)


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
