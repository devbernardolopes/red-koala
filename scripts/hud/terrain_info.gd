class_name TerrainInfoBuilder
extends RefCounted

## Builds the info-panel data for one [TerrainData]: a title, the tile to
## preview and sections of label/value rows. The panel itself stays
## content-agnostic (see [HudInfoPanel]); items use [ItemInfoBuilder] with
## the same shape.
##
## Rows describe what the terrain actually is and does: its description
## and material when authored, whether it can be walked on or seen
## through, and — for breakable terrain — its break DC and what destroying
## it leaves behind. [param damage] is the damage already taken on the
## cell being inspected, shown only when positive.

## The info data for [param terrain]. [param tile_set] is the level's
## terrain tileset, carried through so the panel can draw the terrain's
## tile (see [member TerrainData.tile_source_id]).
static func build(terrain: TerrainData, damage: int = 0,
		tile_set: TileSet = null) -> Dictionary:
	if not terrain:
		return {
			"title": "", "visual": null, "sections": [],
			"tile_set": null, "tile_source_id": -1,
			"tile_atlas_coords": Vector2i.ZERO,
		}
	var general_rows: Array[Dictionary] = []
	if not terrain.description.is_empty():
		general_rows.append(_row("Description", terrain.description, true))
	if terrain.material:
		general_rows.append(_row("Material", _data_name(terrain.material)))
	var terrain_rows: Array[Dictionary] = []
	terrain_rows.append(_row(
			"Type", "Structure" if terrain.is_structure else "Ground"))
	terrain_rows.append(_row("Walkable", "Yes" if terrain.walkable else "No"))
	terrain_rows.append(_row(
			"Blocks sight", "Yes" if terrain.blocks_sight else "No"))
	if terrain.walkable and terrain.move_cost != 1.0:
		terrain_rows.append(_row("Move cost", str(terrain.move_cost)))
	if terrain.breakable:
		terrain_rows.append(_row("Breakable", "Yes"))
		terrain_rows.append(_row("Break DC", str(terrain.break_dc)))
		if terrain.broken_into:
			terrain_rows.append(_row(
					"Leaves behind", _data_name(terrain.broken_into)))
	if damage > 0:
		terrain_rows.append(_row("Damage", str(damage)))
	var sections: Array = []
	if not general_rows.is_empty():
		sections.append({"title": "", "rows": general_rows})
	if not terrain_rows.is_empty():
		sections.append({"title": "Terrain", "rows": terrain_rows})
	return {
		"title": terrain.name,
		"visual": null,
		"sections": sections,
		"tile_set": tile_set,
		"tile_source_id": terrain.tile_source_id,
		"tile_atlas_coords": terrain.tile_atlas_coords,
	}


static func _row(label_text: String, value_text: String,
		span_row: bool = false) -> Dictionary:
	return {"label": label_text, "value": value_text, "span": span_row}


## Data resources fall back to their id when they have no display name.
static func _data_name(data: BaseData) -> String:
	if not data:
		return ""
	if not data.name.is_empty():
		return data.name
	if not String(data.id).is_empty():
		return String(data.id).replace("_", " ").capitalize()
	return ""
