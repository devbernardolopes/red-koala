class_name AttackProfile
extends RefCounted

## Everything an attack needs that does not depend on the target: the weapon
## (or the natural attack, or an unarmed strike), which ability drives it and
## the dice it rolls.

var weapon: Item = null
## Innate attack used when no weapon is equipped; null for weapon and
## unarmed profiles.
var natural_attack: NaturalAttackData = null
## Strikes landed per attack action. Copied from the natural attack; always
## 1 for weapon, unarmed and ranged profiles.
var strikes: int = 1
## On-hit affliction chances of the natural attack. Empty for weapon,
## unarmed and ranged profiles.
var afflictions: Array[AttackAffliction] = []
## On-hit transient effects of the natural attack, applied per landed
## strike while the target lives. Empty for weapon, unarmed and ranged
## profiles.
var transient_effects: Array[TransientEffectData] = []
var skill: SkillData = null
## Ability code used for the attack and damage modifiers ([code]STR[/code] or
## [code]DEX[/code]).
var ability: StringName = &"STR"
## Bonus printed on the weapon itself. Proficiency, skill competency and the
## ability modifier are added by [Combat].
var attack_bonus: int = 0
var damage_dice: int = 1
var damage_sides: int = 4
var damage_bonus: int = 0
var is_ranged: bool = false
var grants_skill: bool = true
## Damage category id ([member DamageData.id]) of the weapon or natural
## attack, or "physical" when neither sets one.
var damage_type: StringName = &"physical"
## Element matched against resistances; null means untyped damage.
var damage_element: ResistanceData = null
