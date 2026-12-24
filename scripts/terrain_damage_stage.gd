class_name TerrainDamageStage
extends Resource

## One visual damage stage of a breakable [TerrainData]: once a terrain's
## accumulated damage reaches this stage's threshold (see
## [member TerrainData.damage_stages]), the stage's tile is drawn instead
## of the undamaged one.
##
## The tile currently shown is the one for the latest damaging kind:
## [member kind_tiles] keyed by that kind's id ([DamageData] or
## [ResistanceData]), falling back to the generic tile.

## Atlas source in the terrain tileset drawn for this stage, or -1 to use
## the terrain's own [member TerrainData.tile_source_id].
@export var tile_source_id: int = -1
## Atlas coordinates of the generic tile drawn for this stage.
@export var tile_atlas_coords: Vector2i = Vector2i.ZERO
## Per-damage-kind atlas coordinates for this stage (drawn from the same
## atlas source), keyed by the latest damaging kind's id.
@export var kind_tiles: Dictionary[StringName, Vector2i] = {}
