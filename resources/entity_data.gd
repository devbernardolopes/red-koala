class_name EntityData
extends BaseData

@export var playable: bool = false
@export var race: RaceData = null
@export var diet: DietData = null
@export var weight: float = 0.0
@export var resistances: Array[ResistanceEntry] = []
@export var properties: Array[PropertyData] = []
## Experience awarded to whoever lands the killing blow on this entity. Heroes
## stay at zero: playable entities gain XP by killing, they are not worth XP.
@export var xp_reward: int = 0
## Optional per-creature-type hit effect material. Overrides the project default,
## but a material set directly on [member Entity.hit_material] wins.
@export var hit_material: ShaderMaterial = null
