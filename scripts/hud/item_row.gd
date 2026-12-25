class_name HudItemRow
extends PanelContainer

@onready var _visual: HudItemVisual = %Visual
@onready var _subtitle_label: Label = %SubtitleLabel
@onready var _name_label: Label = %NameLabel
@onready var _rich_text_label: RichTextLabel = %RichTextLabel
@onready var _suffix_label: Label = %SuffixLabel
@onready var _weight_label: Label = %WeightLabel

var _selected: bool = false


func _ready() -> void:
	_apply_selection()


## Fills the row from the dictionary schema documented in [HudPanel].
## An optional "visual_size" entry sizes the preview cell (default the item
## cell size); an optional "entity" entry previews that entity instead of an
## item or spell texture.
func setup(data: Dictionary) -> void:
	var visual_size: float = float(data.get("visual_size", HudItemVisual.CELL_SIZE))
	_visual.preview_size = visual_size
	_visual.custom_minimum_size = Vector2(visual_size, visual_size)
	var text: String = String(data.get("text", ""))
	var label_color: Color = data.get("label_color", Color.WHITE)
	var use_bbcode: bool = bool(data.get("bbcode", false))
	var subtitle: String = String(data.get("subtitle", ""))
	# Equipped rows opt in via "swap_label_styles": the slot (top) takes the
	# muted style with no colour override and the item (subtitle) takes the
	# prominent style. BBCode rows and rows without a subtitle keep the
	# default styles. Both labels are reset on every call so a reused row
	# never keeps the other layout's styles or overrides.
	var swap_styles: bool = (
			bool(data.get("swap_label_styles", false))
			and not use_bbcode
			and not subtitle.is_empty())
	_name_label.visible = not use_bbcode
	_rich_text_label.visible = use_bbcode
	if use_bbcode:
		_rich_text_label.text = text
	else:
		_name_label.text = text
	if swap_styles:
		_name_label.theme_type_variation = &"HudRowSuffix"
		_name_label.remove_theme_color_override("font_color")
		_subtitle_label.theme_type_variation = &"HudRowLabel"
	else:
		_name_label.theme_type_variation = &"HudRowLabel"
		_subtitle_label.theme_type_variation = &"HudRowSuffix"
		if not use_bbcode:
			if label_color == Color.WHITE:
				_name_label.remove_theme_color_override("font_color")
			else:
				_name_label.add_theme_color_override("font_color", label_color)
	_subtitle_label.text = subtitle
	_subtitle_label.visible = not subtitle.is_empty()
	if label_color == Color.WHITE:
		_subtitle_label.remove_theme_color_override("font_color")
	else:
		_subtitle_label.add_theme_color_override("font_color", label_color)
	var suffix: String = String(data.get("suffix", ""))
	_suffix_label.text = suffix
	_suffix_label.visible = not suffix.is_empty()
	var weight: float = data.get("weight", -1.0)
	_weight_label.visible = weight >= 0.0
	if _weight_label.visible:
		_weight_label.text = "%.1f kg" % weight
	var visual: Variant = data.get("visual")
	var entity_visual: Variant = data.get("entity")
	if visual is Item:
		_visual.setup(visual as Item)
	elif entity_visual is Entity:
		_visual.setup_entity(entity_visual as Entity)
	elif data.get("spell_icon") is Texture2D:
		_visual.setup_texture(
				data.get("spell_icon") as Texture2D,
				data.get("icon_color", Color.WHITE))
	else:
		_visual.clear()
	_visual.visible = (visual is Item or entity_visual is Entity
			or data.get("spell_icon") is Texture2D)
	modulate.a = 0.6 if bool(data.get("dim", false)) else 1.0
	_apply_selection()


func set_selected(selected: bool) -> void:
	_selected = selected
	_apply_selection()


func _apply_selection() -> void:
	if not is_node_ready():
		return
	theme_type_variation = &"HudRowSelected" if _selected else &"HudRow"
