class_name SkillProgression
extends RefCounted

const LEVEL_TABLE: SkillLevelTable = preload("res://resources/skill_level_table.tres")


static func min_value() -> int:
	var levels: Array[SkillLevelData] = _ordered_levels()
	assert(not levels.is_empty(), "Skill level table must contain at least one tier.")
	return levels.front().value


static func max_value() -> int:
	var levels: Array[SkillLevelData] = _ordered_levels()
	assert(not levels.is_empty(), "Skill level table must contain at least one tier.")
	return levels.back().value


static func tier_for(value: int) -> SkillLevelData:
	var levels: Array[SkillLevelData] = _ordered_levels()
	assert(not levels.is_empty(), "Skill level table must contain at least one tier.")
	var tier: SkillLevelData = levels.front()
	for candidate: SkillLevelData in levels:
		if candidate.value > value:
			break
		tier = candidate
	return tier


static func competency_bonus(value: int) -> int:
	var levels: Array[SkillLevelData] = _ordered_levels()
	assert(not levels.is_empty(), "Skill level table must contain at least one tier.")
	var proficient_index: int = -1
	var current_index: int = -1
	var current_tier: SkillLevelData = tier_for(value)
	for index: int in range(levels.size()):
		if levels[index].id == &"proficient":
			proficient_index = index
		if levels[index] == current_tier:
			current_index = index
	assert(proficient_index >= 0, "Skill level table must contain a proficient tier.")
	return maxi(current_index - proficient_index, -1)


static func _ordered_levels() -> Array[SkillLevelData]:
	var result: Array[SkillLevelData] = []
	for level: SkillLevelData in LEVEL_TABLE.levels:
		if level:
			result.append(level)
	result.sort_custom(func(a: SkillLevelData, b: SkillLevelData) -> bool:
		return a.value < b.value)
	return result
