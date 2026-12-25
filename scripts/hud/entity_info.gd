class_name EntityInfoBuilder
extends RefCounted

## Builds the info-panel data for one [Entity]: a title and sections of
## label/value rows with the essential current state — kind, race, class
## and level, hit/mana points, armor class, attack preview, speed,
## challenge rating (non-playable entities only), ability scores, skills,
## active transient effects and afflictions. Empty sections are omitted.
## The panel itself stays content-agnostic (see [HudInfoPanel]).


## The info data for [param entity].
static func build(entity: Entity) -> Dictionary:
	if not is_instance_valid(entity):
		return {"title": "", "visual": null, "sections": []}
	var sections: Array = []
	var general_rows: Array[Dictionary] = []
	var entity_data: EntityData = entity.data as EntityData
	if entity_data and not entity_data.description.is_empty():
		general_rows.append(_row("Description", entity_data.description, true))
	if entity_data and entity_data.race:
		general_rows.append(_row("Race", _data_name(entity_data.race)))
	if entity.entity_class:
		general_rows.append(_row("Class", _data_name(entity.entity_class)))
	general_rows.append(_row("Level", str(entity.level)))
	if not entity.is_playable:
		general_rows.append(_row(
				"Challenge rating", _challenge_text(entity)))
	if not general_rows.is_empty():
		sections.append({"title": "", "rows": general_rows})

	var combat_rows: Array[Dictionary] = []
	combat_rows.append(_row("HP", "%d / %d" % [
			entity.hit_points, entity.max_hit_points]))
	if entity.max_mana_points > 0:
		combat_rows.append(_row("MP", "%d / %d" % [
				entity.mana_points, entity.max_mana_points]))
	combat_rows.append(_row("AC", str(entity.get_armor_class())))
	var attack_preview: String = Combat.format_attack_preview(entity)
	if not attack_preview.is_empty():
		combat_rows.append(_row("Attack", attack_preview))
	combat_rows.append(_row("Speed", "%0.1f" % entity.get_effective_speed()))
	sections.append({"title": "Combat", "rows": combat_rows})

	var ability_rows: Array[Dictionary] = []
	for code: StringName in AbilityScores.CODES:
		ability_rows.append(_row(
				String(code), str(entity.get_ability_score(code))))
	sections.append({"title": "Abilities", "rows": ability_rows})

	var skill_rows: Array[Dictionary] = []
	var skill_data: Array[SkillData] = []
	for skill: SkillData in entity.skills:
		if skill:
			skill_data.append(skill)
	skill_data.sort_custom(_sort_skills)
	for skill: SkillData in skill_data:
		var skill_level: int = entity.get_skill_level(skill)
		var tier_name: String = _data_name(
				SkillProgression.tier_for(skill_level))
		var value_text: String = str(skill_level)
		if not tier_name.is_empty():
			value_text += "  " + tier_name
		skill_rows.append(_row(_data_name(skill), value_text))
	if not skill_rows.is_empty():
		sections.append({"title": "Skills", "rows": skill_rows})

	var transient_rows: Array[Dictionary] = _transient_rows(entity)
	if not transient_rows.is_empty():
		sections.append({"title": "Transients", "rows": transient_rows})

	var affliction_rows: Array[Dictionary] = []
	for affliction: AfflictionData in entity.get_afflictions():
		if affliction:
			affliction_rows.append(_row(_data_name(affliction), ""))
	if not affliction_rows.is_empty():
		sections.append({"title": "Afflictions", "rows": affliction_rows})

	return {
		"title": entity.get_display_name(),
		"visual": null,
		"sections": sections,
	}


static func _transient_rows(entity: Entity) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for active_effect: Dictionary in entity.get_active_transient_effects():
		var effect: TransientEffectData = active_effect.get("effect")
		if not effect:
			continue
		var turns_remaining: int = int(active_effect.get("turns_remaining", 0))
		var duration_text: String = "%d %s" % [
				turns_remaining, "turn" if turns_remaining == 1 else "turns"]
		var property_names: Array[String] = []
		for property: PropertyData in effect.properties:
			if property:
				property_names.append(_data_name(property))
		if property_names.is_empty():
			property_names.append(_effect_name(effect))
		for property_name: String in property_names:
			if not property_name.is_empty():
				rows.append(_row(property_name, duration_text))
	return rows


static func _effect_name(effect: TransientEffectData) -> String:
	var path: String = effect.resource_path
	if not path.is_empty():
		return path.get_file().get_basename().replace("_", " ").capitalize()
	return "Transient effect"


static func _challenge_text(entity: Entity) -> String:
	var rating: float = Challenge.challenge_rating(entity)
	if rating == floorf(rating):
		return str(int(rating))
	return str(rating)


static func _sort_skills(a: SkillData, b: SkillData) -> bool:
	var name_a: String = _data_name(a).to_lower()
	var name_b: String = _data_name(b).to_lower()
	if name_a != name_b:
		return name_a < name_b
	return String(a.id).to_lower() < String(b.id).to_lower()


static func _row(label_text: String, value_text: String,
		span_row: bool = false) -> Dictionary:
	return {"label": label_text, "value": value_text, "span": span_row}


## Data resources fall back to their id when they have no display name.
static func _data_name(data: BaseData) -> String:
	if not data:
		return ""
	if not data.name.is_empty():
		return data.name
	if not String(data.id).is_empty():
		return String(data.id).replace("_", " ").capitalize()
	return ""
