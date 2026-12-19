class_name VolatileInteraction
extends Resource

## One authored reaction of a [VolatileData] to a trigger (see
## [VolatileTriggers]): when [VolatileSystem.trigger] fires
## [member trigger] on a cell, every volatile whose interaction
## matches is removed, and one instance of [member result] (if any)
## spawns per cell instead.
@export var trigger: StringName = &""
## The volatile left behind, or null when the trigger simply removes
## this volatile.
@export var result: VolatileData = null
## Duration override for the result spawn in rounds; 0/0 uses the
## result data's own defaults.
@export var result_duration_min: int = 0
@export var result_duration_max: int = 0
