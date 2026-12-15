class_name ScrollData
extends ItemData

enum Behavior { MAGIC = 0, ENCHANTMENT = 1, REMOVE_CURSE = 2, CHARGING = 3,
		DESTRUCTION = 4, BLANK = 5 }

## One-shot spell effects, selected by the scroll item's mystic modifier
## exactly like wand effects (see MysticEffectData.pick).
@export var effects: Array[MysticEffectData] = []
## What reading this scroll does. Only MAGIC scrolls resolve their
## [member effects] (or [member confused_effects] while confused); the
## other behaviours have their own reading paths.
@export var behavior: Behavior = Behavior.MAGIC:
	set(value):
		behavior = value
		notify_property_list_changed()
## Only for MAGIC scrolls: effects used instead of [member effects] while the
## reader is confused, picked by mystic modifier like [member effects].
## Empty means the scroll is consumed and nothing happens.
@export var confused_effects: Array[MysticEffectData] = []
## Authored outcomes for the non-MAGIC behaviours (Enchantment, Charging,
## Remove Curse), picked by the scroll item's mystic modifier. MAGIC and
## BLANK scrolls do not use them.
@export var outcomes: Array[ScrollOutcomeData] = []
## Outcomes used instead of [member outcomes] while the reader is confused.
@export var confused_outcomes: Array[ScrollOutcomeData] = []


func _validate_property(property: Dictionary) -> void:
	var property_name: StringName = StringName(property["name"])
	var usage: int = int(property["usage"])
	if property_name == &"confused_effects" and behavior != Behavior.MAGIC:
		property["usage"] = usage & ~PROPERTY_USAGE_EDITOR
	if (property_name == &"outcomes"
			or property_name == &"confused_outcomes"):
		if behavior == Behavior.MAGIC or behavior == Behavior.BLANK:
			property["usage"] = usage & ~PROPERTY_USAGE_EDITOR


## The outcome for [param modifier] on a calm ([param confused] false) or
## confused read, or null when the scroll authors none for it.
func get_outcome(modifier: Helper.MysticModifier,
		confused: bool = false) -> ScrollOutcomeData:
	return ScrollOutcomeData.pick(
			confused_outcomes if confused else outcomes, modifier)
