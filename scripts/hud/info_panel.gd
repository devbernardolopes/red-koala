class_name HudInfoPanel
extends Control

## Modal info panel: a centered card over a semi-transparent backdrop,
## instanced last in the HUD so it draws above every other element.
##
## The panel is content-agnostic: callers pass a title, an optional item
## to preview and sections of label/value rows through [method show_info]
## (or the whole dictionary from a builder through [method
## show_info_data]). Later element types reuse it with their own builder.
## While open it blocks gameplay input; [Hud] owns that gate, this panel
## only renders and scrolls ([member HudPanel.SCROLL_STEP] per step).

signal closed

## Fraction of the viewport height the whole card may take. The body is
## capped lower so the title and preview always stay on screen.
const MAX_HEIGHT_FRACTION: float = 0.82
const BODY_HEIGHT_FRACTION: float = 0.62
const MAX_WIDTH_FRACTION: float = 0.92
const PANEL_WIDTH: float = 440.0

@onready var _panel: PanelContainer = %Panel
@onready var _title_label: Label = %TitleLabel
@onready var _visual_row: CenterContainer = %VisualRow
@onready var _visual: HudItemVisual = %Visual
@onready var _body: ScrollContainer = %Body
@onready var _body_margin: MarginContainer = %BodyMargin
@onready var _sections_container: VBoxContainer = %Sections

var _is_open: bool = false
var _rows_data: Array[Dictionary] = []
var _visual_item: Item = null
## Bumped on every show so a deferred body sizing from an earlier show
## cannot apply to the current content.
var _show_generation: int = 0


func _ready() -> void:
	visible = false
	_is_open = false
	_apply_height_cap()
	var viewport: Viewport = get_viewport()
	if viewport and not viewport.size_changed.is_connected(_apply_height_cap):
		viewport.size_changed.connect(_apply_height_cap)


## Shows [param title_text], previews [param visual_item] when given and
## lays out [param sections]: each section is a dictionary with an
## optional "title" and "rows" of {"label": ..., "value": ...} pairs.
func show_info(title_text: String, visual_item: Item = null,
		sections: Array = []) -> void:
	_title_label.text = title_text
	_visual_item = visual_item
	if is_instance_valid(visual_item):
		_visual.setup(visual_item)
		_visual.visible = true
		_visual_row.visible = true
	else:
		_visual.clear()
		_visual.visible = false
		_visual_row.visible = false
	_rebuild_sections(sections)
	visible = true
	_is_open = true
	_apply_height_cap()
	_body.scroll_vertical = 0
	_show_generation += 1
	_update_body_height_deferred(_show_generation)


## Shows the dictionary a content builder produced (see
## [ItemInfoBuilder.build]): "title", "visual" and "sections".
func show_info_data(data: Dictionary) -> void:
	var visual_item: Item = data.get("visual") as Item
	var sections: Array = data.get("sections", [])
	show_info(String(data.get("title", "")), visual_item, sections)


## Hides the panel. Safe to call when already closed.
func close_info() -> void:
	if not _is_open:
		return
	_is_open = false
	visible = false
	closed.emit()


func is_open() -> bool:
	return _is_open


## The centered card's rect (not the full-screen backdrop).
func panel_contains_position(_position: Vector2) -> bool:
	if not is_instance_valid(_panel):
		return false
	return _panel.get_global_rect().has_point(_position)


## Scrolls the body one HUD panel step in [param direction].
func scroll_content(direction: int) -> void:
	if not _is_open or direction == 0:
		return
	_body.scroll_vertical += direction * HudPanel.SCROLL_STEP


func get_scroll_vertical() -> int:
	if not is_instance_valid(_body):
		return 0
	return _body.scroll_vertical


func get_title_text() -> String:
	if is_instance_valid(_title_label):
		return _title_label.text
	return ""


## Every row currently shown, flattened across sections in display order.
func get_rows() -> Array[Dictionary]:
	return _rows_data.duplicate()


## The item being previewed, or null when the panel shows no visual.
func get_visual_item() -> Item:
	return _visual_item if is_instance_valid(_visual_item) else null


func _rebuild_sections(sections: Array) -> void:
	_rows_data.clear()
	for child: Node in _sections_container.get_children():
		_sections_container.remove_child(child)
		child.queue_free()
	for section_value: Variant in sections:
		if not section_value is Dictionary:
			continue
		var section: Dictionary = section_value as Dictionary
		var section_title: String = String(section.get("title", ""))
		var section_rows: Variant = section.get("rows", [])
		if not section_rows is Array:
			continue
		var has_rows: bool = not (section_rows as Array).is_empty()
		if has_rows and not section_title.is_empty():
			var heading: Label = Label.new()
			heading.text = section_title.to_upper()
			heading.theme_type_variation = &"HudTitle"
			heading.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_sections_container.add_child(heading)
		for row_value: Variant in section_rows as Array:
			if not row_value is Dictionary:
				continue
			var row_data: Dictionary = row_value as Dictionary
			var label_text: String = String(row_data.get("label", ""))
			var value_text: String = String(row_data.get("value", ""))
			var span_row: bool = bool(row_data.get("span", false))
			_rows_data.append({
				"label": label_text, "value": value_text, "span": span_row})
			_sections_container.add_child(
					_make_row(label_text, value_text, span_row))


## One row, styled like the character Skills tab: label left, value
## right. A [param span_row] stacks the value under the label at full
## width instead, for long values such as a description.
func _make_row(label_text: String, value_text: String,
		span_row: bool = false) -> Control:
	if span_row:
		return _make_span_row(label_text, value_text)
	var row: HBoxContainer = HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 8)
	var name_label: Label = Label.new()
	name_label.text = label_text
	name_label.theme_type_variation = &"HudCharacterProperty"
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	name_label.clip_text = true
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(name_label)
	var value_label: Label = Label.new()
	value_label.text = value_text
	value_label.theme_type_variation = &"HudCharacterProperty"
	value_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	value_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(value_label)
	return row


## A full-width row: the label on its own line, the value wrapped below.
func _make_span_row(label_text: String, value_text: String) -> VBoxContainer:
	var row: VBoxContainer = VBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 2)
	var name_label: Label = Label.new()
	name_label.text = label_text
	name_label.theme_type_variation = &"HudCharacterProperty"
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(name_label)
	var value_label: Label = Label.new()
	value_label.text = value_text
	value_label.theme_type_variation = &"HudCharacterProperty"
	value_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	value_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	value_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(value_label)
	return row


## Sizes the scroll body to its content, capped at the body fraction of
## the viewport. A ScrollContainer reports a minimum height of 0, so
## without this the centered card would collapse the body to nothing and
## clip every row. Autowrap labels only report their true minimum height
## once layout has allocated their width.
func _update_body_height() -> void:
	if not is_node_ready() or not is_instance_valid(_body_margin):
		return
	var viewport_size: Vector2 = get_viewport_rect().size
	if viewport_size == Vector2.ZERO or _body.size.x <= 0.0:
		# No allocated width yet: autowrap minimum heights are meaningless
		# until layout, and the deferred recompute will size us then.
		return
	var content_height: float = _body_margin.get_combined_minimum_size().y
	_body.custom_minimum_size.y = minf(
			content_height, viewport_size.y * BODY_HEIGHT_FRACTION)


## Recomputes the body size after layout settles, ignoring the result
## when a later show (or a close) has superseded [param generation].
func _update_body_height_deferred(generation: int) -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	if (not is_inside_tree() or not _is_open
			or generation != _show_generation):
		return
	_update_body_height()


## Caps the card to a fraction of the viewport; the body scrolls past it.
func _apply_height_cap() -> void:
	if not is_node_ready():
		return
	var viewport_size: Vector2 = get_viewport_rect().size
	if viewport_size == Vector2.ZERO:
		return
	_panel.custom_maximum_size = Vector2(
			viewport_size.x * MAX_WIDTH_FRACTION,
			viewport_size.y * MAX_HEIGHT_FRACTION)
	_panel.custom_minimum_size = Vector2(
			minf(PANEL_WIDTH, viewport_size.x * MAX_WIDTH_FRACTION), 0.0)
	# The x cap must be finite-positive: a 0 component clamps that axis
	# to 0 rather than disabling the cap, which would crush the body.
	_body.custom_maximum_size = Vector2(
			viewport_size.x * MAX_WIDTH_FRACTION,
			viewport_size.y * BODY_HEIGHT_FRACTION)
	if _is_open:
		_update_body_height()
		_update_body_height_deferred(_show_generation)
