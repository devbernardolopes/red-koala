class_name SpawnEntry
extends Resource

## One weighted spawn candidate of a [class SpawnSpec]: a scene to
## instantiate, picked against the other entries by [member weight].

@export var scene: PackedScene = null
## Path of the scene to load at spawn time when [member scene] is null.
## Prefer this over a direct scene reference when the spawned scene's own
## resources (transitively) reference the resource holding this entry —
## a direct ext_resource would close a load cycle (for example an
## affliction whose symptom spawns the creature that inflicts it).
@export var scene_path: String = ""
@export_range(1, 100) var weight: int = 1
