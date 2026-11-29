class_name ClassSkillData
extends Resource

@export var skill: SkillData = null
@export var starting_level: int = 0:
	set(value):
		starting_level = clampi(value, SkillProgression.min_value(),
				SkillProgression.max_value())
