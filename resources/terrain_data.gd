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
## Whether the drawn tile takes its atlas column from the tile already
## painted on the cell (the authored variant), with the row coming from
## [member tile_atlas_coords]. For multi-variant terrains (trees) whose
## damage stages and remains keep the same variant per cell; see also
## [member TerrainDamageStage.column_from_painted_tile].
@export var column_from_painted_tile: bool = false
@export_range(1.0, 100.0, 0.1) var move_cost: float = 1.0
@export var material: MaterialData = null
@export var effects: Array[TerrainEffect] = []
@export var breakable: bool = false
## Hit points of breakable terrain; reaching this total destroys it.
## A breakable terrain with no hit points cannot be destroyed.
@export var max_hp: int = 0
## Visual damage stages, in order: with N stages, stage i (1..N) applies
## once accumulated damage reaches [code]max_hp * i / (N + 1)[/code].
@export var damage_stages: Array[TerrainDamageStage] = []
## Items produced on destruction, on this cell. Only each entry's scene,
## quantity range, alternatives and per-item overrides apply; its equip
## fields are ignored.
@export var drops: Array[LoadoutEntry] = []
@export var broken_into: TerrainData = null
## What destruction leaves instead, keyed by the destroying damage
## kind's id ([DamageData] or [ResistanceData]), falling back to
## [member broken_into] for kinds with no entry. Trees leave a plain
## stump normally and a charred stump when fire destroys them.
@export var broken_into_by_kind: Dictionary[StringName, TerrainData] = {}
## Whether a reflectable projectile that stops at this terrain (as the
## effective terrain of its cell) is reflected back along its incoming
## line instead of damaging the terrain. See [method Board.is_reflective_at].
@export var reflective: bool = false
