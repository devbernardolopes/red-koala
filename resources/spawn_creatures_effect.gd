class_name SpawnCreaturesEffect
extends SymptomEffect

## Spawns a group of entities around the afflicted one, per [member spec].

@export var spec: SpawnSpec = null


func apply(afflicted: Entity, _affliction: AfflictionData) -> bool:
	if not afflicted or not spec:
		return false
	return not EntitySpawner.spawn_group(afflicted, spec).is_empty()
