class_name HudCharacterPanel
extends PanelContainer

## Collapsible panel showing the active playable entity's sheet.
##
## Unlike [HudPanel] the Stats tab is a fixed layout of stat cells rather than a
## list of rows. Skills and properties are separate variable-length lists. The
## helper flags such as [member Entity.is_phasing] are deliberately ignored;
## they drive gameplay and visuals, not the character sheet.

## Placeholder shown when there is no value to display.
const EMPTY_VALUE: String = "—"
const SCROLL_STEP: int = 40

signal collapsed_changed(is_collapsed: bool)

@export var title: String = "Character":
	set(v):
		title = v
		if is_node_ready():
			_title_label.text = v.to_upper()

## Whether the panel starts collapsed. Only the initial state; toggling at
## runtime does not change it.
@export var start_collapsed: bool = false

@onready var _title_label: Label = %TitleLabel
@onready var _body: Control = %Body
@onready var _tabs: TabContainer = %Body
@onready var _name_label: Label = %NameLabel
@onready var _class_label: Label = %ClassLabel
@onready var _race_label: Label = %RaceLabel
@onready var _level_label: Label = %LevelLabel
@onready var _current_xp_label: Label = %CurrentXpLabel
@onready var _strength_label: Label = %StrengthLabel
@onready var _dexterity_label: Label = %DexterityLabel
@onready var _constitution_label: Label = %ConstitutionLabel
@onready var _wisdom_label: Label = %WisdomLabel
@onready var _intelligence_label: Label = %IntelligenceLabel
@onready var _charisma_label: Label = %CharismaLabel
@onready var _health_label: Label = %HealthLabel
@onready var _mana_label: Label = %ManaLabel
@onready var _attack_label: Label = %AttackLabel
@onready var _defense_label: Label = %DefenseLabel
@onready var _speed_label: Label = %SpeedLabel
@onready var _encumbrance_label: Label = %EncumbranceLabel
@onready var _properties: VBoxContainer = %Properties
@onready var _properties_empty: Label = %PropertiesEmpty
@onready var _skills: VBoxContainer = %SkillsList
@onready var _skills_empty: Label = %SkillsEmpty

var _entity: Entity = null
var _collapsed: bool = false
var _focused: bool = false


func _ready() -> void:
	_title_label.text = title.to_upper()
	_tabs.set_tab_title(0, "Stats")
	_tabs.set_tab_title(1, "Skills")
	_tabs.set_tab_title(2, "Properties")
	_collapsed = start_collapsed
	_apply_collapsed()
	refresh()


## Shows [param entity]'s sheet. Passing [code]null[/code] clears every value.
func set_entity(entity: Entity) -> void:
	_disconnect_entity()
	_entity = entity
	if is_instance_valid(_entity):
		_entity.stats_changed.connect(refresh)
		_entity.inventory_changed.connect(refresh)
	refresh()


func _disconnect_entity() -> void:
	if not is_instance_valid(_entity):
		return
	if _entity.stats_changed.is_connected(refresh):
		_entity.stats_changed.disconnect(refresh)
	if _entity.inventory_changed.is_connected(refresh):
		_entity.inventory_changed.disconnect(refresh)


## One ability label: the score plus its saving-throw bonus, e.g.
## "DEX 16 (save +5)".
func _ability_label(entity: Entity, code: StringName) -> String:
	var bonus: int = entity.get_save_bonus(code)
	var bonus_text: String = ("+%d" % bonus) if bonus >= 0 else str(bonus)
	return "%s %d (save %s)" % [
			String(code), entity.get_ability_score(code), bonus_text]


## Re-reads the current entity, for when its stats may have changed while the
## panel was already showing it.
func refresh() -> void:
	if not is_node_ready():
		return
	var entity: Entity = _entity if is_instance_valid(_entity) else null
	if not entity:
		_show_placeholder()
		return
	_name_label.text = _display_name(entity)
	_class_label.text = _data_name(entity.entity_class)
	_race_label.text = _data_name(_get_race(entity))
	_level_label.text = "Level %d" % entity.level
	_current_xp_label.text = "XP: %d" % entity.xp
	_strength_label.text = _ability_label(entity, &"STR")
	_dexterity_label.text = _ability_label(entity, &"DEX")
	_constitution_label.text = _ability_label(entity, &"CON")
	_wisdom_label.text = _ability_label(entity, &"WIS")
	_intelligence_label.text = _ability_label(entity, &"INT")
	_charisma_label.text = _ability_label(entity, &"CHA")
	_health_label.text = "Health: %d/%d" % [entity.hit_points, entity.max_hit_points]
	_mana_label.text = "Mana: %d/%d" % [entity.mana_points, entity.max_mana_points]
	# Final damage ranges of the profiles actually available to the entity
	# (melee, then ranged), per strike. See Combat.format_attack_preview.
	_attack_label.text = "ATK: " + Combat.format_attack_preview(entity)
	_defense_label.text = "DEF: %d" % entity.get_armor_class()
	_speed_label.text = "Speed: %0.1f" % entity.total_speed
	_encumbrance_label.text = Encumbrance.display_name(entity.encumbrance_level)
	_encumbrance_label.visible = entity.encumbrance_level != Encumbrance.EncumbranceLevel.NONE
	_refresh_properties(entity)
	_refresh_skills(entity)


func set_collapsed(collapsed: bool) -> void:
	if _collapsed == collapsed:
		return
	_collapsed = collapsed
	if is_node_ready():
		_apply_collapsed()
	collapsed_changed.emit(_collapsed)


func toggle_collapsed() -> void:
	set_collapsed(not _collapsed)
	if not _collapsed:
		refresh()


func is_collapsed() -> bool:
	return _collapsed


func contains_position(_position: Vector2) -> bool:
	return get_global_rect().has_point(_position)


func tab_index_at(_position: Vector2) -> int:
	if _collapsed or not visible:
		return -1
	var tab_bar: TabBar = _tabs.get_tab_bar()
	if not tab_bar.get_global_rect().has_point(_position):
		return -1
	var tab_position: Vector2 = (
			tab_bar.get_global_transform_with_canvas().affine_inverse()
			* _position)
	return tab_bar.get_tab_idx_at_point(tab_position)


## The Skills or Properties entry under [param position] on the current
## tab, for a right-click Info request: {"kind": &"skill", "skill": ...}
## or {"kind": &"property", "property": ..., "sources": [...]}, each
## with the sheet's entity under "entity" (null when none). Empty when
## the panel is collapsed or hidden, the Stats tab is showing, or no
## entry row contains the point.
func entry_at(_position: Vector2) -> Dictionary:
	if _collapsed or not visible:
		return {}
	var current_tab: int = _tabs.current_tab
	var container: VBoxContainer = null
	if current_tab == 1:
		container = _skills
	elif current_tab == 2:
		container = _properties
	else:
		return {}
	var sheet_entity: Entity = _entity if is_instance_valid(_entity) else null
	for child: Node in container.get_children():
		if child == _skills_empty or child == _properties_empty:
			continue
		var row: Control = child as Control
		if row == null or not row.get_global_rect().has_point(_position):
			continue
		if current_tab == 1:
			if not row.has_meta("skill_data"):
				return {}
			return {
				"kind": &"skill",
				"skill": row.get_meta("skill_data") as SkillData,
				"entity": sheet_entity,
			}
		if not row.has_meta("property_data"):
			return {}
		var sources: Array = []
		if row.has_meta("property_sources"):
			sources = row.get_meta("property_sources")
		return {
			"kind": &"property",
			"property": row.get_meta("property_data") as PropertyData,
			"sources": sources,
			"entity": sheet_entity,
		}
	return {}


func set_current_tab(index: int) -> void:
	if _tabs.get_tab_count() == 0:
		return
	_tabs.current_tab = clampi(index, 0, _tabs.get_tab_count() - 1)


func set_focused(focused: bool) -> void:
	_focused = focused
	if is_node_ready():
		_apply_focus()


func scroll_content(direction: int) -> void:
	if _collapsed or direction == 0:
		return
	var active_tab: Control = _tabs.get_current_tab_control()
	if active_tab is ScrollContainer:
		(active_tab as ScrollContainer).scroll_vertical += direction * SCROLL_STEP


func handle_tab_input(event: InputEvent) -> bool:
	if _collapsed or not visible:
		return false
	var direction: int = 0
	if event.is_action_pressed(&"character_tab_previous"):
		direction = -1
	elif event.is_action_pressed(&"character_tab_next"):
		direction = 1
	if direction == 0:
		return false
	_tabs.current_tab = posmod(_tabs.current_tab + direction, _tabs.get_tab_count())
	return true


func _apply_collapsed() -> void:
	visible = not _collapsed
	_body.visible = not _collapsed


func _apply_focus() -> void:
	theme_type_variation = &"HudPanelFocused" if _focused else &"HudPanel"


func _show_placeholder() -> void:
	_name_label.text = EMPTY_VALUE
	_class_label.text = EMPTY_VALUE
	_race_label.text = EMPTY_VALUE
	_level_label.text = EMPTY_VALUE
	_current_xp_label.text = "XP: " + EMPTY_VALUE
	_strength_label.text = "STR " + EMPTY_VALUE
	_dexterity_label.text = "DEX " + EMPTY_VALUE
	_constitution_label.text = "CON " + EMPTY_VALUE
	_wisdom_label.text = "WIS " + EMPTY_VALUE
	_intelligence_label.text = "INT " + EMPTY_VALUE
	_charisma_label.text = "CHA " + EMPTY_VALUE
	_health_label.text = "Health: " + EMPTY_VALUE
	_mana_label.text = "Mana: " + EMPTY_VALUE
	_attack_label.text = "ATK: " + EMPTY_VALUE
	_defense_label.text = "DEF: " + EMPTY_VALUE
	_encumbrance_label.visible = false
	_clear_properties()
	_properties_empty.visible = true
	_clear_skills()
	_skills_empty.visible = true


func _refresh_properties(entity: Entity) -> void:
	_clear_properties()
	var properties: Array[Dictionary] = entity.get_property_sources()
	properties.sort_custom(_sort_properties)
	_properties_empty.visible = properties.is_empty()
	for property_source: Dictionary in properties:
		var property: PropertyData = property_source["property"]
		var label: Label = Label.new()
		var source_details: PackedStringArray = property_source["item_names"]
		var turns_remaining: PackedInt32Array = property_source["turns_remaining"]
		for turns: int in turns_remaining:
			var unit: String = "turn" if turns == 1 else "turns"
			source_details.append("%d %s" % [turns, unit])
		var details: String = ""
		if not source_details.is_empty():
			details = " (%s)" % ", ".join(source_details)
		label.text = _data_name(property) + details
		label.theme_type_variation = &"HudCharacterProperty"
		label.set_meta("property_data", property)
		label.set_meta("property_sources", source_details)
		_properties.add_child(label)


func _clear_properties() -> void:
	for child: Node in _properties.get_children():
		if child == _properties_empty:
			continue
		_properties.remove_child(child)
		child.queue_free()


func _refresh_skills(entity: Entity) -> void:
	_clear_skills()
	var skill_data: Array[SkillData] = []
	for skill: SkillData in entity.skills:
		if skill:
			skill_data.append(skill)
	skill_data.sort_custom(_sort_skills)
	_skills_empty.visible = skill_data.is_empty()
	for skill: SkillData in skill_data:
		var level: int = entity.get_skill_level(skill)
		var tier: SkillLevelData = SkillProgression.tier_for(level)
		var tier_name: String = _data_name(tier)
		_skills.add_child(_make_skill_row(
				skill, _data_name(skill), level, tier_name))


func _make_skill_row(skill: SkillData, skill_name: String, level: int,
		tier_name: String) -> HBoxContainer:
	var row: HBoxContainer = HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.set_meta("skill_data", skill)
	var name_label: Label = Label.new()
	name_label.text = skill_name
	name_label.theme_type_variation = &"HudCharacterProperty"
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	name_label.clip_text = true
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(name_label)
	var value_label: Label = Label.new()
	value_label.text = "%d  %s" % [level, tier_name]
	value_label.theme_type_variation = &"HudCharacterProperty"
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(value_label)
	return row


func _sort_skills(a: SkillData, b: SkillData) -> bool:
	var name_a: String = _data_name(a).to_lower()
	var name_b: String = _data_name(b).to_lower()
	if name_a != name_b:
		return name_a < name_b
	return String(a.id).to_lower() < String(b.id).to_lower()


func _sort_properties(a: Dictionary, b: Dictionary) -> bool:
	var property_a: PropertyData = a["property"]
	var property_b: PropertyData = b["property"]
	var name_a: String = _data_name(property_a).to_lower()
	var name_b: String = _data_name(property_b).to_lower()
	if name_a != name_b:
		return name_a < name_b
	return String(property_a.id).to_lower() < String(property_b.id).to_lower()


func _clear_skills() -> void:
	for child: Node in _skills.get_children():
		if child == _skills_empty:
			continue
		_skills.remove_child(child)
		child.queue_free()


func _get_race(entity: Entity) -> RaceData:
	if entity.data is EntityData:
		return (entity.data as EntityData).race
	return null


func _display_name(entity: Entity) -> String:
	var who: String = entity.get_display_name()
	return who if not who.is_empty() else "Someone"


## Data resources fall back to their id when they have no display name.
func _data_name(data: BaseData) -> String:
	if not data:
		return EMPTY_VALUE
	if not data.name.is_empty():
		return data.name
	if not String(data.id).is_empty():
		return String(data.id)
	return EMPTY_VALUE
