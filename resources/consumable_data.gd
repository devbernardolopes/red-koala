class_name ConsumableData
extends ItemData

@export var nutrition: int = 0
@export var transient_effects: Array[TransientEffectData] = []
#@export var removal_effects: Array[] = []
@export_range(0.01, 1.0, 0.01) var impact_effect_chance: float = 1.0
