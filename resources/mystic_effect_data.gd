class_name MysticEffectData
extends MagicEffectData

@export var mystic_modifier: Helper.MysticModifier = Helper.MysticModifier.NONE


## Picks the effect for [param modifier]: the first exact match wins,
## otherwise the first unmodified (NONE) effect, otherwise null. Null
## entries are skipped. Works for wand effects and, later, scrolls.
static func pick(effects: Array,
		modifier: Helper.MysticModifier) -> MysticEffectData:
	for entry: Variant in effects:
		var effect: MysticEffectData = entry as MysticEffectData
		if effect and effect.mystic_modifier == modifier:
			return effect
	for entry: Variant in effects:
		var effect: MysticEffectData = entry as MysticEffectData
		if effect and effect.mystic_modifier == Helper.MysticModifier.NONE:
			return effect
	return null
