class_name EntityData
extends BaseData

@export var race: RaceData = null
## TODO: Diets are not implemented yet.
@export var diet: DietData = null
## Base ability scores shared by every entity of this kind.
@export var base_abilities: AbilityScores = null
## Hit point progression used only when the entity has no class. Null means
## base 1 and only the minimum gain per level.
@export var hp_progression: DiceProgression = null
## Mana progression used only when the entity has no class. Null means
## base 0 and no mana gain on level-up.
@export var mana_progression: DiceProgression = null
## Not implemented yet.
@export var challenge: int = 1
## Not implemented yet.
@export var difficulty: int = 1
## If greater than 0.0 it will override [member RaceData.base_weight] of
## this entity.
@export var weight: float = 0.0
## Overrides [member RaceData.base_speed] when greater than 0.0; 0.0
## inherits the race's speed.
@export var speed: float = 0.0
## Flat bonus added to the race's natural armor.
@export var natural_armor_bonus: int = 0
## Body of this kind. When set, replaces the race's body; when null, the
## race's body is inherited.
@export var body: BodyData = null
## Innate attacks of this kind. When non-empty, replaces the race's
## natural attacks; the first entry is the one used.
@export var natural_attacks: Array[NaturalAttackData] = []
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
