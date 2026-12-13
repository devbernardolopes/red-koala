class_name DamageSymptomEffect
extends SymptomEffect

## Deals typed damage to the afflicted entity, with no killer credited (and
## therefore no kill experience). True when any damage got through, so an
## immune entity stays silent.

@export var damage_type: ResistanceData = null
@export var dice_count: int = 1
@export var dice_sides: int = 6
@export var bonus: int = 0


func apply(afflicted: Entity, _affliction: AfflictionData) -> bool:
	if not afflicted or afflicted.is_dead or not damage_type:
		return false
	var amount: int = Dice.roll(dice_count, dice_sides, bonus)
	return afflicted.take_typed_damage(amount, damage_type.id, null) > 0
