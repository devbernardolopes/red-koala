class_name ScrollOutcomeData
extends Resource

## Authored result of reading one scroll behaviour (see ScrollData.behavior):
## which mystic modifier it belongs to, who or what it targets, and the signed
## amount rolled once per read and applied to the whole chosen entry.

enum TargetMode { NONE, RANDOM, PANEL }

## The scroll mystic modifier this outcome belongs to.
@export var mystic_modifier: Helper.MysticModifier = Helper.MysticModifier.NONE
## NONE: applies to the reader (for example restores mana). RANDOM: one
## random eligible entry. PANEL: the reader chooses from a panel.
@export var target_mode: TargetMode = TargetMode.NONE
## Signed amount range, rolled once per read and applied to the whole chosen
## entry (enchant levels, charges, mana). min <= max.
@export var min_amount: int = 1
@export var max_amount: int = 1
## Charging only: fill the target to its maximum instead of rolling.
@export var fill_to_max: bool = false
## Remove Curse only: the modifier the target ends up with.
@export var result_modifier: Helper.MysticModifier = Helper.MysticModifier.NONE


## Picks the outcome for [param modifier]: the first exact match wins,
## otherwise null. Null entries are skipped.
static func pick(outcomes: Array[ScrollOutcomeData],
		modifier: Helper.MysticModifier) -> ScrollOutcomeData:
	for outcome: ScrollOutcomeData in outcomes:
		if outcome and outcome.mystic_modifier == modifier:
			return outcome
	return null
