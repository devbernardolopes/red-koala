class_name ScrollData
extends ItemData

## One-shot spell effects, selected by the scroll item's mystic modifier
## exactly like wand effects (see MysticEffectData.pick).
@export var effects: Array[MysticEffectData] = []
## Not implemented yet.
@export var is_enchantment: bool = false
## Not implemented yet.
@export var is_charging: bool = false
