class_name EntityData
extends BaseData

@export var playable: bool = false
@export var race: RaceData = null
@export var diet: DietData = null
@export var level: int = 1
## Base ability scores shared by every entity of this kind.
@export var base_abilities: AbilityScores = null
## Hit point progression used only when the entity has no class. Null means
## base 1 and only the minimum gain per level.
@export var hp_progression: DiceProgression = null
## Mana progression used only when the entity has no class. Null means
## base 0 and no mana gain on level-up.
@export var mana_progression: DiceProgression = null
@export var challenge: int = 1
@export var difficulty: int = 1
## If greater than 0.0 it will override [param base_weight] of the race of this
## entity.
@export var weight: float = 0.0
@export var hit_points: int = 1
@export var mana_points: int = 1
## Overrides [param base_speed] from the race of this entity.
@export var speed: float = 5.0
@export var attack: int = 10
## Overrides [param base_defense] from the race of this entity.
@export var defense: int = 10
## Resistances of this entity. It should not collide with the resistances set
## for the race of this entity.
@export var resistances: Array[ResistanceEntry] = []
@export var properties: Array[PropertyData] = []
## Experience awarded to whoever lands the killing blow on this entity. Heroes
## stay at zero: playable entities gain XP by killing, they are not worth XP.
@export var xp_reward: int = 0
## Optional per-creature-type hit effect material. Overrides the project default,
## but a material set directly on [member Entity.hit_material] wins.
@export var hit_material: ShaderMaterial = null
