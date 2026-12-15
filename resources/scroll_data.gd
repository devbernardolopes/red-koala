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


func _validate_property(property: Dictionary) -> void:
	var property_name: StringName = StringName(property["name"])
	var usage: int = int(property["usage"])
	if property_name == &"confused_effects" and behavior != Behavior.MAGIC:
		property["usage"] = usage & ~PROPERTY_USAGE_EDITOR
