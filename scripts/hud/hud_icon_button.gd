class_name HudIconButton
extends Button

const BUTTON_SIZE: Vector2 = Vector2(64, 64)
const ICON_SIZE: int = 40
const ACTIVE_COLOR: Color = Color("#a58bff")
const INACTIVE_COLOR: Color = Color("#08050f")
const DISABLED_COLOR: Color = Color("#17131f")
const BORDER_COLOR: Color = Color("#6a5a91")
const HALO_WIDTH: float = 3.0
const HALO_PADDING: float = 3.0

var _active: bool = false
var _halo_visible: bool = false
var _icon_view: TextureRect


func _ready() -> void:
	custom_minimum_size = BUTTON_SIZE
	focus_mode = Control.FOCUS_NONE
	toggled.connect(_on_toggled)
	_add_icon_view()
	_apply_style()


func set_halo_visible(_is_visible: bool) -> void:
	if _halo_visible == _is_visible:
		return
	_halo_visible = _is_visible
	queue_redraw()


func is_halo_visible() -> bool:
	return _halo_visible


func set_active(is_active: bool) -> void:
	_active = is_active
	set_pressed_no_signal(is_active)
	_apply_style()


func _on_toggled(_is_pressed: bool) -> void:
	_active = _is_pressed
	_apply_style()


func _draw() -> void:
	if not _halo_visible:
		return
	var halo_radius: float = minf(size.x, size.y) * 0.5 + HALO_PADDING
	draw_arc(
			size * 0.5,
			halo_radius,
			0.0,
			TAU,
			64,
			ACTIVE_COLOR,
			HALO_WIDTH,
			true)


func _apply_style() -> void:
	var background: Color = ACTIVE_COLOR if _active else INACTIVE_COLOR
	if disabled:
		background = DISABLED_COLOR
	if is_instance_valid(_icon_view):
		_icon_view.modulate = Color("#77727f") if disabled else Color.WHITE
	add_theme_stylebox_override("normal", _make_stylebox(background))
	add_theme_stylebox_override(
			"hover", _make_stylebox(background.lightened(0.12)))
	add_theme_stylebox_override("pressed", _make_stylebox(ACTIVE_COLOR))
	add_theme_stylebox_override("disabled", _make_stylebox(DISABLED_COLOR))
	add_theme_stylebox_override("focus", StyleBoxEmpty.new())


func _make_stylebox(background: Color) -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = background
	style.border_color = BORDER_COLOR
	style.set_border_width_all(1)
	style.set_corner_radius_all(32)
	return style


func _add_icon_view() -> void:
	var button_icon: Texture2D = icon
	icon = null
	if not button_icon:
		return
	_icon_view = TextureRect.new()
	_icon_view.texture = button_icon
	_icon_view.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_icon_view.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_icon_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_icon_view.anchor_left = 0.5
	_icon_view.anchor_top = 0.5
	_icon_view.anchor_right = 0.5
	_icon_view.anchor_bottom = 0.5
	_icon_view.offset_left = -float(ICON_SIZE) / 2.0
	_icon_view.offset_top = -float(ICON_SIZE) / 2.0
	_icon_view.offset_right = float(ICON_SIZE) / 2.0
	_icon_view.offset_bottom = float(ICON_SIZE) / 2.0
	add_child(_icon_view)
