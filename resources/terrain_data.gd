class_name TerrainData
extends BaseData

@export var walkable: bool = true
@export var blocks_sight: bool = false
@export_range(1.0, 100.0, 0.1) var move_cost: float = 1.0
@export var material: MaterialData = null
@export var effects: Array[TerrainEffect] = []
