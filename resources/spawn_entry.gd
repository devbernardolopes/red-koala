class_name SpawnEntry
extends Resource

## One weighted spawn candidate of a [class SpawnSpec]: a scene to
## instantiate, picked against the other entries by [member weight].

@export var scene: PackedScene = null
@export_range(1, 100) var weight: int = 1
