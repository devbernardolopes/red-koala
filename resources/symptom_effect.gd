class_name SymptomEffect
extends Resource

## One concrete consequence of an affliction symptom, following the
## [class TerrainEffect] pattern: subclasses override [method apply] to
## make something happen to the afflicted entity.


## Applies this effect to [param afflicted] on behalf of [param affliction].
## Returns true when something actually happened, which is what makes the
## symptom journal its line.
func apply(_afflicted: Entity, _affliction: AfflictionData) -> bool:
	return false
