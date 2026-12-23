class_name TerrainData
extends BaseData

@export var walkable: bool = true
@export var blocks_sight: bool = false
## Whether this terrain is a structure (wall, tree, ...) standing on a
## ground terrain, rather than the ground itself. A cell holds at most one
## of each; destroying a structure reveals the ground beneath it.
@export var is_structure: bool = false
## Atlas source in the terrain tileset drawn for this terrain, or -1 when
## there is no tile to draw.
@export var tile_source_id: int = -1
## Atlas coordinates of the tile drawn for this terrain.
@export var tile_atlas_coords: Vector2i = Vector2i.ZERO
@export_range(1.0, 100.0, 0.1) var move_cost: float = 1.0
@export var material: MaterialData = null
@export var effects: Array[TerrainEffect] = []
@export var breakable: bool = false
@export var break_dc: int = 10
@export var broken_into: TerrainData = null
