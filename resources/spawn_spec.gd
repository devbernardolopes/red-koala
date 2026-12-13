class_name SpawnSpec
extends Resource

## Describes a group of entities to spawn around an origin entity: which
## scenes may appear, how many, and how far from the origin they may land.
## Consumed by [class EntitySpawner], which enforces a minimum count of 1
## and a maximum of at least the minimum when rolling the group size.

@export var entries: Array[SpawnEntry] = []
@export_range(1, 100) var min_count: int = 1
@export_range(1, 100) var max_count: int = 1
## Chebyshev radius (in tiles) around the origin within which spawned
## entities may land.
@export var max_distance: int = 10
## When true, spawned entities join [member team] instead of the team
## authored in their scene.
@export var override_team: bool = false
@export var team: Helper.EntityTeam = Helper.EntityTeam.NEUTRAL
## Optional [class BrainComponent] behavior tree for spawned entities that
## have a brain. Null keeps each scene's authored brain.
@export var behavior_tree: BehaviorTree = null
