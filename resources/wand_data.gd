class_name WandData
extends ItemData

@export var max_charges: int = 10
@export var can_be_recharged: bool = true
@export var effects: Array[WandEffectData] = []
@export var projectile_scene: PackedScene = null


func get_effect_for(modifier: Helper.MysticModifier) -> WandEffectData:
	for effect: WandEffectData in effects:
		if effect and effect.mystic_modifier == modifier:
			return effect
	for effect: WandEffectData in effects:
		if effect and effect.mystic_modifier == Helper.MysticModifier.NONE:
			return effect
	return null
