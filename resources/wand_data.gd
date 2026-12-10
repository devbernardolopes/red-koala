class_name WandData
extends ItemData

@export var max_charges: int = 10
@export var can_be_recharged: bool = true
@export var effects: Array[WandEffectData] = []
@export var projectile_scene: PackedScene = null
