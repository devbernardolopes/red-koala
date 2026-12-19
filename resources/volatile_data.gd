class_name VolatileData
extends BaseData

## Authored definition of a timed or perennial thing on a tile (fire,
## steam, acid). A [Volatile] instance of [member scene] is placed on the
## board by [VolatileSystem]; this resource carries its lifetime, layer
## and the [TerrainEffect]s it applies to entities standing in it.

enum Layer { GROUND, OVERHEAD }
enum StackMode { STACK, REFRESH }

## GROUND volatiles draw above terrain and decals but below items and
## entities (all z 0, ordered by the Volatiles container's sibling
## position). OVERHEAD volatiles draw above entities and the fog memory
## layer (z 1), still below floating labels and the HUD.
const GROUND_Z_INDEX: int = 0
const OVERHEAD_Z_INDEX: int = 2

@export var scene: PackedScene = null
## GROUND sits under items and entities; OVERHEAD above entities.
@export var layer: Layer = Layer.GROUND
## Perennial volatiles never expire; [member duration_min] and
## [member duration_max] are ignored for them.
@export var perennial: bool = false
## Lifetime in world rounds when not perennial. Duration N means N
## per-round applications after creation (see [VolatileSystem]).
@export var duration_min: int = 1
@export var duration_max: int = 1
## STACK adds an instance per spawn up to [member max_stack] (further
## spawns are ignored). REFRESH keeps one instance per cell and a new
## spawn extends its remaining duration to the longer of the two.
@export var stack_mode: StackMode = StackMode.STACK
## Only meaningful for [enum StackMode.STACK].
@export var max_stack: int = 1
## Effects applied to entities in the volatile, reusing the terrain
## effect shape: contact-immunity properties stay opt-in per effect.
@export var effects: Array[TerrainEffect] = []
## Harmful volatiles are avoided by CPU/auto pathing like harmful
## terrain.
@export var avoid_in_pathing: bool = true
## Authored reactions to triggers (water, cold, ...); see
## [VolatileInteraction] and [VolatileSystem.trigger].
@export var interactions: Array[VolatileInteraction] = []
## Per-round chances for exposed scroll stacks to turn blank while
## this volatile persists (Steam). See [ScrollBlankingEffect].
@export var item_effects: Array[ScrollBlankingEffect] = []
## TODO(save): when level state is serialized, persist the data path
## and the instance's remaining turns alongside the level.


## The z_index a volatile of this data's [member layer] draws at.
func z_index_for_layer() -> int:
	return OVERHEAD_Z_INDEX if layer == Layer.OVERHEAD else GROUND_Z_INDEX


## A duration rolled with the shared [class Dice] generator, inclusive
## of both bounds. Perennial data rolls as 0 (no expiry).
func roll_duration() -> int:
	if perennial:
		return 0
	return Dice.rng.randi_range(
			mini(duration_min, duration_max), maxi(duration_min, duration_max))


## Authoring errors for this volatile, as readable strings; empty
## means the definition can work.
func validate() -> PackedStringArray:
	var errors: PackedStringArray = []
	if not scene:
		errors.append("Volatile needs a scene.")
	if not perennial:
		if duration_min < 1:
			errors.append("Volatile duration_min must be at least 1.")
		if duration_max < duration_min:
			errors.append("Volatile duration_max must be at least duration_min.")
	if stack_mode == StackMode.STACK and max_stack < 1:
		errors.append("STACK volatile needs max_stack of at least 1.")
	return errors
