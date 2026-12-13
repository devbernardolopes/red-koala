@tool
class_name DiceProgression
extends Resource

## Hit point or mana progression over levels: [member base] is the value at
## level 1, and every level after the first gains one [method roll_gain]
## (rolled dice plus [member fixed_bonus], or only the bonus when there are
## no dice). Ability bonuses are added by the caller, not here.

@export var base: int = 1
@export var dice_count: int = 1
## Zero dice sides means no dice are rolled.
@export var dice_sides: int = 0
## Added once to every level-up gain, with or without dice.
@export var fixed_bonus: int = 0


func roll_gain() -> int:
	if dice_sides <= 0:
		return fixed_bonus
	return Dice.roll(dice_count, dice_sides, fixed_bonus)


## Expected gain before ability bonuses; mirrors [method roll_gain].
func average_gain() -> float:
	if dice_sides <= 0:
		return float(fixed_bonus)
	return float(dice_count) * (float(dice_sides) + 1.0) / 2.0 + float(fixed_bonus)
