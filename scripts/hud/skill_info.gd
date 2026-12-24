class_name SkillInfoBuilder
extends RefCounted

## Builds the info-panel data for one [SkillData]: a title, no visual
## preview, and sections of label/value rows. The panel itself stays
## content-agnostic (see [HudInfoPanel]); later element types add their
## own builder with the same shape.
##
## Rows describe the skill itself (description and category) and, when
## [param viewer] is given, the viewer's level and tier in it — the
## same values the Character panel's Skills tab shows.


## The info data for [param skill].
static func build(skill: SkillData, viewer: Entity = null) -> Dictionary:
	if not skill:
		return {"title": "", "visual": null, "sections": []}
	var general_rows: Array[Dictionary] = []
	if not skill.description.is_empty():
		general_rows.append(_row("Description", skill.description, true))
	general_rows.append(_row("Category", _category_name(skill.category)))
	var sections: Array = [{"title": "", "rows": general_rows}]
	if is_instance_valid(viewer):
		var level: int = viewer.get_skill_level(skill)
		var tier: SkillLevelData = SkillProgression.tier_for(level)
		sections.append({"title": "Skill", "rows": [
			_row("Level", str(level)),
			_row("Tier", _data_name(tier)),
		]})
	return {
		"title": _display_name(skill), "visual": null,
		"sections": sections,
	}


static func _category_name(category: Helper.SkillCategory) -> String:
	match category:
		Helper.SkillCategory.DEFENSIVE:
			return "Defensive"
		Helper.SkillCategory.OFFENSIVE:
			return "Offensive"
		Helper.SkillCategory.MYSTICAL:
			return "Mystical"
		Helper.SkillCategory.UTILITY:
			return "Utility"
	return "Utility"


static func _display_name(skill: SkillData) -> String:
	if not skill.name.is_empty():
		return skill.name
	if not String(skill.id).is_empty():
		return String(skill.id).replace("_", " ").capitalize()
	return "Skill"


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
