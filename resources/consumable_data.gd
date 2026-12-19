class_name ConsumableData
extends ItemData

@export var nutrition: int = 0
@export var transient_effects: Array[TransientEffectData] = []
## Composable effects selected by each effect's mystic modifier, applied
## in authored order after the properties, resistances and transient
## effects above. See [class ConsumableEffectData].
@export var effects: Array[ConsumableEffectData] = []
#@export var removal_effects: Array[] = []
@export_range(0.01, 1.0, 0.01) var impact_effect_chance: float = 1.0
## Volatile triggers applied on the break tile when a flask containing
## this liquid shatters (see [VolatileTriggers]).
@export var splash_triggers: Array[StringName] = []
