class_name AttackAffliction
extends Resource

## One affliction a landed natural-attack strike may inflict on its target,
## with the probability of the infliction being attempted per landed strike.
## See [member NaturalAttackData.afflictions].

@export var affliction: AfflictionData = null
@export_range(0.01, 1.0, 0.01) var chance: float = 1.0
