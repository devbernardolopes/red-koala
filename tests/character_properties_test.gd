extends Node

var failures: PackedStringArray = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	var innate: PropertyData = _make_property(&"innate", "Innate Gift")
	var quickness: PropertyData = _make_property(&"quickness", "Quickness")
	var armor: PropertyData = _make_property(&"armor", "Armor")
	# Equipment is discovered through the body, so the fixture needs a race
	# with the slot its ring occupies.
	var finger: AnatomyData = AnatomyData.new()
	finger.id = &"finger"
	finger.name = "Finger"
	var race: RaceData = RaceData.new()
	race.body = BodyData.new()
	race.body.anatomy = [finger]
	var entity_data: EntityData = EntityData.new()
	entity_data.race = race
	entity_data.properties = [innate]
	var entity: Entity = Entity.new()
	entity.data = entity_data
	entity.added_properties = [quickness, armor]

	var equipment_item: Item = Item.new()
	var equipment_data: ItemData = ItemData.new()
	equipment_data.name = "Ring of Speed"
	equipment_data.properties = [innate, quickness]
	equipment_item.data = equipment_data
	entity.equipment[finger] = [equipment_item]

	var quickness_effect: TransientEffectData = _make_effect([innate, quickness], 4)
	entity.active_transient_effects.append({
		"effect": quickness_effect,
		"turns_remaining": 4,
		"fresh": false,
	})
	var panel_scene: PackedScene = load(
			"res://scenes/hud/character_panel.tscn")
	var panel: HudCharacterPanel = panel_scene.instantiate()
	get_tree().root.add_child(panel)
	await get_tree().process_frame
	panel._refresh_properties(entity)
	panel._refresh_skills(entity)
	_expect(
			_panel_has_property(panel, "Quickness (Ring of Speed, 4 turns)"),
			"Property label should show equipment and remaining turns once.")
	_expect(
			_count_property_labels(panel, "Quickness") == 1,
			"Properties should not duplicate a property with multiple sources.")
	_expect(
			_panel_has_property(panel, "Innate Gift"),
			"Innate property should remain listed without source annotations.")
	_expect(
			(panel._properties.get_child(1) as Label).text.begins_with("Armor"),
			"Properties should be sorted alphabetically.")

	var alphabetic_entity: Entity = Entity.new()
	alphabetic_entity.skills[_make_skill("Zulu", Helper.SkillCategory.DEFENSIVE)] = 1
	alphabetic_entity.skills[_make_skill("Apple", Helper.SkillCategory.UTILITY)] = 1
	panel._refresh_skills(alphabetic_entity)
	var skill_row: HBoxContainer = panel._skills.get_child(1) as HBoxContainer
	_expect(
			skill_row != null,
			"Each skill row should be a two-label HBoxContainer.")
	if skill_row:
		var skill_name_label: Label = skill_row.get_child(0) as Label
		var skill_value_label: Label = skill_row.get_child(1) as Label
		_expect(
				skill_name_label.text.begins_with("Apple"),
				"Skills should be sorted by display name rather than category.")
		_expect(
				skill_name_label.horizontal_alignment == HORIZONTAL_ALIGNMENT_LEFT
				and skill_name_label.size_flags_horizontal == Control.SIZE_EXPAND_FILL,
				"Skill name should be left-aligned and expand to fill the row.")
		var expected_tier_name: String = _data_name_for_test(
				SkillProgression.tier_for(1))
		_expect(
				skill_value_label.text == "%d  %s" % [1, expected_tier_name],
				"Skill value should come before the tier name on the right.")
		_expect(
				skill_value_label.horizontal_alignment == HORIZONTAL_ALIGNMENT_RIGHT,
				"Skill value and tier should be right-aligned.")

	var mixed_entity: Entity = Entity.new()
	mixed_entity.data = entity_data
	mixed_entity.equipment[finger] = [equipment_item]
	var mixed_effect: TransientEffectData = _make_effect([innate, quickness], 3)
	var mixed_liquid: ConsumableData = _make_liquid([], [mixed_effect])
	var mixed_flask: GlassFlask = _make_flask(mixed_liquid)
	Journal.clear()
	_expect(mixed_entity.drink(mixed_flask), "A valid potion should be consumed.")
	_expect(mixed_flask.data == null, "Drinking should consume the liquid.")
	_expect(
			mixed_entity.active_transient_effects.size() == 1,
			"A mixed potion should apply its non-innate transient property.")
	_expect(
			not Journal.entries.has("Nothing happened."),
			"A mixed potion should not report that nothing happened.")
	_expect(
			mixed_entity.get_properties().size() == 2,
			"Mixed potion should not duplicate its innate property.")
	panel._refresh_properties(mixed_entity)
	_expect(
			_panel_has_property(panel, "Quickness (Ring of Speed, 3 turns)"),
			"Potion effect should show both its equipped-item source and duration.")

	var blocked_entity: Entity = Entity.new()
	blocked_entity.is_playable = true
	blocked_entity.data = entity_data
	var blocked_liquid: ConsumableData = _make_liquid(
			[innate], [_make_effect([innate], 2)])
	var blocked_flask: GlassFlask = _make_flask(blocked_liquid)
	Journal.clear()
	_expect(blocked_entity.drink(blocked_flask), "Blocked potion should be consumed.")
	_expect(blocked_flask.data == null, "Blocked potion liquid should be consumed.")
	_expect(
			blocked_entity.active_transient_effects.is_empty(),
			"Innate transient properties should have no effect.")
	_expect(
			blocked_entity.added_properties.is_empty(),
			"Innate permanent properties should not be added again.")
	_expect(
			Journal.entries.has("Nothing happened."),
			"Fully blocked potion should report that nothing happened.")

	# Right-click entry lookup: the Properties row carries its property
	# and formatted sources; the Skills row carries its skill data.
	panel.set_current_tab(2)
	await get_tree().process_frame
	await get_tree().process_frame
	var quickness_center: Vector2 = Vector2(-9999, -9999)
	for child: Node in panel._properties.get_children():
		var label: Label = child as Label
		if label and label.text.begins_with("Quickness"):
			quickness_center = label.get_global_rect().get_center()
	var property_entry: Dictionary = panel.entry_at(quickness_center)
	var property_sources: String = ", ".join(
			property_entry.get("sources", []) as PackedStringArray)
	_expect(String(property_entry.get("kind", "")) == "property"
			and property_entry.get("property") == quickness
			and property_sources.contains("Ring of Speed")
			and property_sources.contains("3 turns"),
			"A Properties row should resolve to its property and sources.")
	panel.set_current_tab(1)
	await get_tree().process_frame
	await get_tree().process_frame
	var apple_center: Vector2 = Vector2(-9999, -9999)
	var apple_skill: SkillData = null
	for child: Node in panel._skills.get_children():
		var row: Control = child as Control
		if row and row.has_meta("skill_data"):
			var row_skill: SkillData = row.get_meta("skill_data") as SkillData
			if row_skill and row_skill.name == "Apple":
				apple_skill = row_skill
				apple_center = row.get_global_rect().get_center()
	var skill_entry: Dictionary = panel.entry_at(apple_center)
	_expect(String(skill_entry.get("kind", "")) == "skill"
			and skill_entry.get("skill") == apple_skill,
			"A Skills row should resolve to its skill data.")
	panel.set_current_tab(0)
	await get_tree().process_frame
	_expect(panel.entry_at(panel.get_global_rect().get_center()).is_empty(),
			"The Stats tab should have no right-click entries.")

	panel.free()
	equipment_item.free()
	entity.free()
	alphabetic_entity.free()
	mixed_flask.free()
	mixed_entity.free()
	blocked_flask.free()
	blocked_entity.free()
	if failures.is_empty():
		print("Character property tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _make_property(property_id: StringName, display_name: String) -> PropertyData:
	var property: PropertyData = PropertyData.new()
	property.id = property_id
	property.name = display_name
	return property


func _make_effect(
		properties: Array[PropertyData],
		duration: int) -> TransientEffectData:
	var effect: TransientEffectData = TransientEffectData.new()
	effect.properties = properties
	effect.min_turns = duration
	effect.max_turns = duration
	return effect


func _make_liquid(
		properties: Array[PropertyData],
		effects: Array[TransientEffectData]) -> ConsumableData:
	var liquid: ConsumableData = ConsumableData.new()
	liquid.properties = properties
	liquid.transient_effects = effects
	return liquid


func _make_flask(liquid: ConsumableData) -> GlassFlask:
	var flask: GlassFlask = GlassFlask.new()
	flask.data = liquid
	flask.liquid_amount = 100
	return flask


func _make_skill(skill_name: String, category: Helper.SkillCategory) -> SkillData:
	var skill: SkillData = SkillData.new()
	skill.name = skill_name
	skill.id = StringName(skill_name.to_snake_case())
	skill.category = category
	return skill


func _data_name_for_test(data: BaseData) -> String:
	if not data:
		return "—"
	if not data.name.is_empty():
		return data.name
	if not String(data.id).is_empty():
		return String(data.id)
	return "—"


func _panel_has_property(panel: HudCharacterPanel, property_text: String) -> bool:
	for child: Node in panel._properties.get_children():
		if child is Label and (child as Label).text == property_text:
			return true
	return false


func _count_property_labels(panel: HudCharacterPanel, property_name: String) -> int:
	var count: int = 0
	for child: Node in panel._properties.get_children():
		if child is Label and (child as Label).text.begins_with(property_name):
			count += 1
	return count


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
