class_name TransientSymptomEffect
extends SymptomEffect

## Applies transient effects (properties and resistances for a few turns)
## to the afflicted entity. Each effect rolls its own probability inside
## [method Entity.apply_transient_effects].

@export var effects: Array[TransientEffectData] = []


func apply(afflicted: Entity, _affliction: AfflictionData) -> bool:
	if not afflicted or afflicted.is_dead:
		return false
	return afflicted.apply_transient_effects(effects, true)
