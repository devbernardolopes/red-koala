class_name TransientEffectData
extends Resource

@export var mystic_modifier: Helper.MysticModifier = Helper.MysticModifier.NONE
## Probability that this effect will trigger from 0.01 (1%) to 1.00 (100%).
@export_range(0.01, 1.00, 0.01) var probability = 1.00
@export var min_turns: int = 1
@export var max_turns: int = 1
@export var properties: Array[PropertyData] = []
@export var resistances: Array[ResistanceData] = []
