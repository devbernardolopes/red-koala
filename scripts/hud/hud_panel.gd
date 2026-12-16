class_name HudPanel
extends PanelContainer

## A collapsible HUD panel with a scrollable list of rows.
##
## Rows are plain dictionaries so the same panel can display items or journal
## messages:
## [codeblock]
## {"text": "Sword", "subtitle": "", "suffix": "×2", "meta": sword,
##  "items": [sword, other_sword], "visual": sword, "weight": 20.0,
##  "dim": false, "swap_label_styles": false}
## [code]swap_label_styles[/code] (default false) opts a row with a non-empty
## [code]subtitle[/code] into swapping the label styles: the top label takes
## the muted [code]HudRowSuffix[/code] style with no colour override and the
## subtitle label takes the prominent [code]HudRowLabel[/code] style with the
## [code]label_color[/code] override. Equipped slot rows set it; other rows
## with a subtitle keep the default styles.
## [/codeblock]
## The [code]meta[/code] value is opaque to the panel and is handed back through
## [signal selection_changed] and [method get_selected_meta]. [code]items[/code]
## lists every value a row represents (a grouped stack has more than one), so
## the selection can be preserved even when a group's [code]meta[/code] changes.

signal selection_changed(index: int, meta: Variant)
signal collapsed_changed(is_collapsed: bool)

const ROW_SCENE: PackedScene = preload("res://scenes/hud/item_row.tscn")
const SCROLL_STEP: int = 40
## Frames the layout is given to settle before a pending scroll restore runs.
const RESTORE_SCROLL_FRAMES: int = 2

@export var title: String = "Panel":
	set(v):
		title = v
		if is_node_ready():
			_title_label.text = v.to_upper()

## Height of the scrollable body in pixels. The header is added on top.
@export var body_height: float = 132.0

## Whether the panel title bar is shown.
@export var show_header: bool = true:
	set(v):
		show_header = v
		if is_node_ready():
			_header.visible = v

## Whether the panel starts collapsed. Only the initial state; toggling at
## runtime does not change it.
@export var start_collapsed: bool = false

## Whether the optional footer under the body is shown. The inventory uses it
## for the carried weight; the other panels leave it off.
@export var show_footer: bool = false:
	set(v):
		show_footer = v
		if is_node_ready():
			_apply_collapsed()

## Whether rows can be selected and navigated. Journal-style panels turn this
## off so no selection marker is drawn.
@export var selectable: bool = true:
	set(v):
		selectable = v
		if is_node_ready():
			_apply_selection()

@onready var _title_label: Label = %TitleLabel
@onready var _count_label: Label = %CountLabel
@onready var _header: Control = $Layout/Header
@onready var _body: ScrollContainer = %Body
@onready var _footer: Label = %FooterLabel
@onready var _rows_container: VBoxContainer = %Rows

var _rows: Array[Dictionary] = []
var _row_nodes: Array[Control] = []
var _selected_index: int = -1
var _collapsed: bool = false
var _focused: bool = false
var _scroll_to_bottom_pending: bool = false
var _scroll_restore_revision: int = 0
var _scroll_restore_pending: bool = false
var _pending_scroll_vertical: int = 0
var _restore_scroll_revision: int = 0
var _restore_scroll_vertical: int = 0
var _restore_scroll_frames_left: int = 0


func _ready() -> void:
	_title_label.text = title.to_upper()
	_header.visible = show_header
	_body.custom_minimum_size.y = body_height
	_collapsed = start_collapsed
	_apply_collapsed()
	_apply_focus()
	_update_header()


## Replaces every row. [param selected_meta] is matched against the row
## [code]meta[/code] values to preserve the selection; when it is not found the
## first row is selected.
func set_rows(rows: Array[Dictionary], selected_meta: Variant = null) -> void:
	_rows = rows.duplicate()
	_rebuild(selected_meta)


## Appends a row, optionally discarding the oldest rows to stay within
## [param max_rows]. A non-positive limit leaves the list unbounded.
func append_row(row_data: Dictionary, max_rows: int = 0) -> void:
	while max_rows > 0 and _rows.size() >= max_rows:
		_remove_first_row()
	if _rows.is_empty():
		for child: Node in _rows_container.get_children():
			_rows_container.remove_child(child)
			child.queue_free()
	_rows.append(row_data)
	var row: Control = ROW_SCENE.instantiate()
	_rows_container.add_child(row)
	row.setup(row_data)
	_row_nodes.append(row)
	if _selected_index < 0:
		_selected_index = 0
	_apply_selection()
	_update_header()


func get_rows() -> Array[Dictionary]:
	return _rows


## Sets the optional footer text. The footer only appears when
## [member show_footer] is on, the panel is expanded and the text is not empty.
func set_footer_text(text: String) -> void:
	_footer.text = text
	if is_node_ready():
		_apply_collapsed()


func get_selected_index() -> int:
	return _selected_index


func get_selected_meta() -> Variant:
	if _selected_index < 0 or _selected_index >= _rows.size():
		return null
	return _rows[_selected_index].get("meta")


func contains_position(_position: Vector2) -> bool:
	return get_global_rect().has_point(_position)


func row_index_at(_position: Vector2) -> int:
	if _collapsed or not visible:
		return -1
	for index: int in _row_nodes.size():
		var row: Control = _row_nodes[index]
		if row.visible and row.get_global_rect().has_point(_position):
			return index
	return -1


func select(index: int) -> void:
	if not selectable or _row_nodes.is_empty():
		return
	_set_selected(clampi(index, 0, _row_nodes.size() - 1), true)


func select_next() -> void:
	if not selectable or _row_nodes.is_empty():
		return
	_set_selected((_selected_index + 1) % _row_nodes.size(), true)


func select_previous() -> void:
	if not selectable or _row_nodes.is_empty():
		return
	_set_selected((_selected_index - 1 + _row_nodes.size()) % _row_nodes.size(), true)


func set_collapsed(collapsed: bool) -> void:
	if _collapsed == collapsed:
		return
	_collapsed = collapsed
	if is_node_ready():
		_apply_collapsed()
		if not _collapsed and _scroll_to_bottom_pending:
			scroll_to_bottom()
		elif not _collapsed and _scroll_restore_pending:
			_restore_scroll_after_layout.call_deferred(
					_scroll_restore_revision, _pending_scroll_vertical)
	collapsed_changed.emit(_collapsed)


func toggle_collapsed() -> void:
	set_collapsed(not _collapsed)


func is_collapsed() -> bool:
	return _collapsed


func set_focused(focused: bool) -> void:
	_focused = focused
	if is_node_ready():
		_apply_focus()


func scroll_to_bottom() -> void:
	_scroll_restore_revision += 1
	_scroll_restore_pending = false
	_scroll_to_bottom_pending = true
	_scroll_to_bottom_async()


func scroll_content(direction: int) -> void:
	if _collapsed or direction == 0:
		return
	_body.scroll_vertical += direction * SCROLL_STEP


func _rebuild(selected_meta: Variant) -> void:
	var previous_scroll: int = (
			_pending_scroll_vertical if _scroll_restore_pending
			else _body.scroll_vertical)
	# Reuse surviving row nodes (their setup fully resets labels, styles
	# and previews): rebuilding frees and re-instantiates every row,
	# which dominates set_inventory cost when panels refresh on stats
	# changes. Only surplus rows and stray children (the "(empty)" label)
	# are freed; missing rows are instantiated and appended in order.
	while _row_nodes.size() > _rows.size():
		var surplus_row: Control = _row_nodes.pop_back()
		_rows_container.remove_child(surplus_row)
		surplus_row.queue_free()
	for child: Node in _rows_container.get_children():
		if not _row_nodes.has(child):
			_rows_container.remove_child(child)
			child.queue_free()
	if _rows.is_empty():
		_selected_index = -1
		_add_empty_label()
		_update_header()
		_schedule_scroll_restore(previous_scroll)
		return
	for row_index: int in range(_rows.size()):
		var row: Control = null
		if row_index < _row_nodes.size():
			row = _row_nodes[row_index]
		else:
			row = ROW_SCENE.instantiate()
			_rows_container.add_child(row)
			_row_nodes.append(row)
		row.setup(_rows[row_index])
	_selected_index = _find_index(selected_meta)
	if _selected_index < 0:
		_selected_index = 0
	_apply_selection()
	_update_header()
	_schedule_scroll_restore(previous_scroll)


func _add_empty_label() -> void:
	var label: Label = Label.new()
	label.text = "(empty)"
	label.theme_type_variation = &"HudEmpty"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rows_container.add_child(label)


func _remove_first_row() -> void:
	_rows.pop_front()
	if not _row_nodes.is_empty():
		var row: Control = _row_nodes.pop_front()
		_rows_container.remove_child(row)
		row.queue_free()
	if _selected_index >= 0:
		_selected_index = maxi(0, _selected_index - 1)


func _find_index(meta: Variant) -> int:
	if meta == null:
		return -1
	for i: int in _rows.size():
		var row_meta: Variant = _rows[i].get("meta")
		# Comparing across variant types (e.g. an object to a bool) is an error.
		if typeof(row_meta) == typeof(meta) and row_meta == meta:
			return i
	# A grouped row exposes one representative item as its meta, but the
	# selection may be any member of the group.
	for i: int in _rows.size():
		var items: Variant = _rows[i].get("items")
		if items is Array and (items as Array).has(meta):
			return i
	return -1


func _set_selected(index: int, notify: bool) -> void:
	_scroll_restore_revision += 1
	_scroll_restore_pending = false
	if index == _selected_index:
		_apply_selection()
		_scroll_to_selection()
		return
	_selected_index = index
	_apply_selection()
	_scroll_to_selection()
	if notify:
		selection_changed.emit(_selected_index, get_selected_meta())


func _apply_selection() -> void:
	for i: int in _row_nodes.size():
		var row: HudItemRow = _row_nodes[i] as HudItemRow
		if row:
			row.set_selected(selectable and i == _selected_index)


func _apply_collapsed() -> void:
	visible = not _collapsed
	_body.visible = not _collapsed
	_footer.visible = show_footer and not _collapsed and not _footer.text.is_empty()


func _apply_focus() -> void:
	theme_type_variation = &"HudPanelFocused" if _focused else &"HudPanel"


func _update_header() -> void:
	# Grouped rows stand for several items, so count items rather than rows.
	var total: int = 0
	for row_data: Dictionary in _rows:
		var items: Variant = row_data.get("items")
		if items is Array:
			total += (items as Array).size()
		else:
			total += 1
	_count_label.text = str(total)


func _scroll_to_selection() -> void:
	call_deferred(&"_ensure_selection_visible")


func _schedule_scroll_restore(scroll_vertical: int) -> void:
	_scroll_restore_revision += 1
	_scroll_restore_pending = true
	_pending_scroll_vertical = scroll_vertical
	if _collapsed:
		return
	_restore_scroll_after_layout.call_deferred(
			_scroll_restore_revision, scroll_vertical)


func _restore_scroll_after_layout(revision: int, scroll_vertical: int) -> void:
	var tree: SceneTree = get_tree()
	if not tree:
		return
	_restore_scroll_revision = revision
	_restore_scroll_vertical = scroll_vertical
	_restore_scroll_frames_left = RESTORE_SCROLL_FRAMES
	# Driven by a frame signal instead of `await`: a panel freed while the
	# layout settles drops the connection, instead of resuming a coroutine
	# whose script is already gone. Connecting once and counting frames keeps
	# repeated schedules in the same frame from double-connecting.
	if not tree.process_frame.is_connected(_on_restore_scroll_frame):
		tree.process_frame.connect(_on_restore_scroll_frame)


func _on_restore_scroll_frame() -> void:
	_restore_scroll_frames_left -= 1
	if _restore_scroll_frames_left > 0:
		return
	var tree: SceneTree = get_tree()
	if tree and tree.process_frame.is_connected(_on_restore_scroll_frame):
		tree.process_frame.disconnect(_on_restore_scroll_frame)
	if not is_inside_tree() or _collapsed:
		return
	if _restore_scroll_revision != _scroll_restore_revision:
		return
	var scroll_bar: VScrollBar = _body.get_v_scroll_bar()
	var max_scroll: int = maxi(
			0, int(scroll_bar.max_value - scroll_bar.page))
	_body.scroll_vertical = clampi(_restore_scroll_vertical, 0, max_scroll)
	_scroll_restore_pending = false


func _ensure_selection_visible() -> void:
	if not is_inside_tree():
		return
	if not _body.visible:
		return
	if _selected_index < 0 or _selected_index >= _row_nodes.size():
		return
	_body.ensure_control_visible(_row_nodes[_selected_index])


func _scroll_to_bottom_async() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	if not is_inside_tree():
		return
	_body.scroll_vertical = int(_body.get_v_scroll_bar().max_value)
	if _body.visible:
		_scroll_to_bottom_pending = false
