class_name GrantTransientEffect
extends TerrainEffect

## A terrain/volatile effect that grants one [TransientEffectData] to
## entities it can affect (Steam's blindness). Re-application while the
## properties are already held refreshes the matching active entry to
## the longer remaining duration instead of stacking it.
@export var transient: TransientEffectData = null


func apply(entity: Entity, _board: Board, _cell: Vector2i) -> void:
	if not entity or not transient or not can_affect(entity):
		return
	var effects: Array[TransientEffectData] = [transient]
	entity.apply_transient_effects(effects, false, true)


## Harmful while at least one granted property would actually take
## hold: not anatomy-blocked (eyeless entities gain nothing) and not
## immunized by another effective property.
func is_harmful_to(entity: Entity) -> bool:
	if not entity or not transient or not can_affect(entity):
		return false
	for property: PropertyData in transient.properties:
		if not property:
			continue
		var block: PropertyGate.Block = PropertyGate.check(entity, property)
		if block == PropertyGate.Block.NONE \
				or block == PropertyGate.Block.ALREADY_HAS:
			return true
	return false
