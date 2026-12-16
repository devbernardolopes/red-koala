class_name ConsumableEffectData
extends Resource

## One composable effect of a [class ConsumableData], selected by
## [member mystic_modifier] like [class TransientEffectData] and applied
## by [method Entity.apply_consumable_effects]. A potion authors one
## effect per step it performs (for example a heal plus a maximum
## increase); the fields for other kinds are hidden in the inspector.
## Applying an effect never mutates this shared resource.

enum Kind {
	HEAL_HIT_POINTS,
	ADJUST_MAX_HIT_POINTS,
	RESTORE_MANA,
	DRAIN_MANA,
	ADJUST_MAX_MANA,
	ADJUST_ABILITY,
	GAIN_LEVEL,
	LOSE_LEVEL,
	DAMAGE,
	ADD_TRANSIENT,
	REMOVE_TRANSIENTS,
	CLEAR_AFFLICTIONS,
}

## Which abilities an [constant Kind.ADJUST_ABILITY] effect touches.
enum AbilityScope {
	ONE_RANDOM,
	ALL,
}

@export var mystic_modifier: Helper.MysticModifier = Helper.MysticModifier.NONE
## What this effect does. Only the fields for the chosen kind apply.
@export var kind: Kind = Kind.HEAL_HIT_POINTS:
	set(value):
		kind = value
		notify_property_list_changed()
## Dice rolled for heal/restore/drain/damage amounts.
@export var dice_count: int = 0
@export var dice_sides: int = 0
## Added once to the dice total (or the whole amount without dice).
@export var dice_bonus: int = 0
## Signed delta for maximum-pool adjustments, and the per-ability delta
## (typically +1 or -1) for [constant Kind.ADJUST_ABILITY].
@export var amount: int = 0
## Whether an [constant Kind.ADJUST_ABILITY] effect touches one random
## eligible ability or every eligible ability.
@export var ability_scope: AbilityScope = AbilityScope.ONE_RANDOM
## For [constant Kind.GAIN_LEVEL]: also grant random XP above the new
## level's starting value, strictly below the following level.
@export var random_xp_bonus: bool = false
## Typed-damage kind only: the resistance id the damage is typed as.
## Null is untyped damage.
@export var damage_type: ResistanceData = null
## Timed symptom granted by [constant Kind.ADD_TRANSIENT].
@export var transient_effect: TransientEffectData = null
## Timed symptoms removed (by property id, transient entries only) by
## [constant Kind.REMOVE_TRANSIENTS].
@export var properties: Array[PropertyData] = []


## The amount rolled for this effect's dice kinds, on the shared
## [class Dice] generator so tests can seed it. Dice-less effects roll
## only their bonus.
func roll() -> int:
	if dice_count <= 0 or dice_sides <= 0:
		return dice_bonus
	return Dice.roll(dice_count, dice_sides, dice_bonus)


func _validate_property(property: Dictionary) -> void:
	var property_name: StringName = StringName(property["name"])
	var usage: int = int(property["usage"])
	var hide_in_editor: bool = false
	if (property_name == &"dice_count" or property_name == &"dice_sides"
			or property_name == &"dice_bonus"):
		hide_in_editor = kind not in [
			Kind.HEAL_HIT_POINTS, Kind.RESTORE_MANA, Kind.DRAIN_MANA,
			Kind.DAMAGE]
	elif property_name == &"amount":
		hide_in_editor = kind not in [
			Kind.ADJUST_MAX_HIT_POINTS, Kind.ADJUST_MAX_MANA,
			Kind.ADJUST_ABILITY]
	elif property_name == &"ability_scope":
		hide_in_editor = kind != Kind.ADJUST_ABILITY
	elif property_name == &"random_xp_bonus":
		hide_in_editor = kind != Kind.GAIN_LEVEL
	elif property_name == &"damage_type":
		hide_in_editor = kind != Kind.DAMAGE
	elif property_name == &"transient_effect":
		hide_in_editor = kind != Kind.ADD_TRANSIENT
	elif property_name == &"properties":
		hide_in_editor = kind != Kind.REMOVE_TRANSIENTS
	if hide_in_editor:
		property["usage"] = usage & ~PROPERTY_USAGE_EDITOR
