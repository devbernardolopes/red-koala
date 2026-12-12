class_name WandData
extends ItemData

@export var max_charges: int = 10
@export var can_be_recharged: bool = true
@export var effects: Array[MysticEffectData] = []
@export var projectile_scene: PackedScene = null


func get_effect_for(modifier: Helper.MysticModifier) -> MysticEffectData:
	return MysticEffectData.pick(effects, modifier)
