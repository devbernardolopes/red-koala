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
