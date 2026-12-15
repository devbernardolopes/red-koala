class_name NaturalAttackData
extends BaseData

## An innate melee attack (claws, bite, touch...), used when the entity has
## no equipped weapon. See Combat.attack_profile.

@export var damage_dice: int = 1
@export var damage_sides: int = 4
@export var damage_bonus: int = 0
@export var attack_bonus: int = 0
## Ability code driving the attack and damage modifiers. Stored as String
## because @export_enum does not accept StringName.
@export_enum("STR", "DEX") var ability: String = "STR"
## Typed damage category, as on [member WeaponData.damage_type].
@export var damage_type: DamageData = null
## Element matched against resistances, as on
## [member WeaponData.damage_element].
@export var damage_element: ResistanceData = null
## Hits landed per attack action. One action pays one energy cost no matter
## how many strikes it makes; strikes stop early when the target dies or
## leaves reach.
@export_range(1, 10) var strikes: int = 1
## Relative chance of this attack being picked from its pool (melee or
## ranged) for an attack action. One attack is picked per action and every
## strike of that action uses it. See [method Combat.pick_natural_attack].
@export_range(1, 100) var weight: int = 1
## Whether this is a ranged attack. Ranged attacks form their own pool and
## never enter melee selection; their reach and projectile scene arrive
## with the natural ranged execution.
@export var ranged: bool = false
## Afflictions each landed strike may inflict on the target, rolled
## independently per strike. See [class AttackAffliction].
@export var afflictions: Array[AttackAffliction] = []
## Transient effects each landed strike may grant the target. Each effect
## rolls its own probability and duration per landed strike, independent
## of the others, through the usual property gate.
@export var transient_effects: Array[TransientEffectData] = []
