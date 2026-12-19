class_name VolatileSpawn
extends Resource

## An authored chance for a magic effect to leave a volatile on a
## cell its path crosses (a Fireball trailing Blazes). Rolled per
## traversed cell by [Volatiles.apply_path_triggers], after that
## cell's interaction triggers, with [class Dice]'s shared generator.
@export var volatile: VolatileData = null
@export_range(0.01, 1.0, 0.01) var chance: float = 1.0
## Duration override for the spawn in rounds; 0/0 uses the volatile
## data's own defaults.
@export var duration_min: int = 0
@export var duration_max: int = 0


## Authoring errors for this spawn, as readable strings; empty means
## it can work.
func validate() -> PackedStringArray:
	var errors: PackedStringArray = []
	if not volatile:
		errors.append("VolatileSpawn needs a volatile.")
	if chance <= 0.0 or chance > 1.0:
		errors.append("VolatileSpawn chance must lie in (0, 1].")
	if duration_min < 0 or duration_max < 0 \
			or (duration_min > 0 and duration_max > 0
					and duration_max < duration_min):
		errors.append(
				"VolatileSpawn durations must be 0 or min <= max, both >= 0.")
	return errors
