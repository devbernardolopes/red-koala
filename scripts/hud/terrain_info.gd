class_name TerrainInfoBuilder
extends RefCounted

## Builds the info-panel data for one [TerrainData]: a title, the tile to
## preview and sections of label/value rows. The panel itself stays
## content-agnostic (see [HudInfoPanel]); items use [ItemInfoBuilder] with
## the same shape.
##
## Rows describe what the terrain actually is and does: its description
## and material (with the material's damage weaknesses and resistances)
## when authored, whether it can be walked on or seen through, and —
## for breakable terrain — its remaining hit points and what destroying
## it leaves behind. [param damage] is the damage already taken on the
## cell being inspected. The preview tile defaults to the terrain's own
## tile; pass [param shown_tile_source_id] (when not -1) to preview the
## damage-stage tile currently shown on the inspected cell instead.

## The info data for [param terrain]. [param tile_set] is the level's
## terrain tileset, carried through so the panel can draw the tile (see
## [member TerrainData.tile_source_id]).
static func build(terrain: TerrainData, damage: int = 0,
		tile_set: TileSet = null, shown_tile_source_id: int = -1,
		shown_tile_atlas_coords: Vector2i = Vector2i.ZERO) -> Dictionary:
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
	if terrain.reflective:
		terrain_rows.append(_row("Reflective", "Yes"))
	if terrain.walkable and terrain.move_cost != 1.0:
		terrain_rows.append(_row("Move cost", str(terrain.move_cost)))
	if terrain.breakable:
		terrain_rows.append(_row("Breakable", "Yes"))
		if terrain.max_hp > 0:
			terrain_rows.append(_row("HP", "%d / %d" % [
					maxi(0, terrain.max_hp - damage), terrain.max_hp]))
		if terrain.broken_into:
			terrain_rows.append(_row(
					"Leaves behind", _data_name(terrain.broken_into)))
	if terrain.material:
		var weaknesses: Array[String] = []
		var resistances: Array[String] = []
		for kind_id: StringName in terrain.material.damage_modifiers.keys():
			var modifier: int = terrain.material.damage_modifiers[kind_id]
			var kind_name: String = _kind_name(kind_id)
			if modifier < 0:
				weaknesses.append(kind_name)
			elif modifier >= 100:
				resistances.append("%s (immune)" % kind_name)
			elif modifier > 0:
				resistances.append("%s (%d%%)" % [kind_name, modifier])
		if not weaknesses.is_empty():
			terrain_rows.append(_row("Weaknesses", ", ".join(weaknesses)))
		if not resistances.is_empty():
			terrain_rows.append(_row("Resistances", ", ".join(resistances)))
	var sections: Array = []
	if not general_rows.is_empty():
		sections.append({"title": "", "rows": general_rows})
	if not terrain_rows.is_empty():
		sections.append({"title": "Terrain", "rows": terrain_rows})
	var preview_source_id: int = terrain.tile_source_id
	var preview_coords: Vector2i = terrain.tile_atlas_coords
	if shown_tile_source_id >= 0:
		preview_source_id = shown_tile_source_id
		preview_coords = shown_tile_atlas_coords
	return {
		"title": terrain.name,
		"visual": null,
		"sections": sections,
		"tile_set": tile_set,
		"tile_source_id": preview_source_id,
		"tile_atlas_coords": preview_coords,
	}


static func _row(label_text: String, value_text: String,
		span_row: bool = false) -> Dictionary:
	return {"label": label_text, "value": value_text, "span": span_row}


## Display name for a damage kind id: the id capitalized, matching how
## [method _data_name] falls back for unnamed resources.
static func _kind_name(kind_id: StringName) -> String:
	return String(kind_id).replace("_", " ").capitalize()


## Data resources fall back to their id when they have no display name.
static func _data_name(data: BaseData) -> String:
	if not data:
		return ""
	if not data.name.is_empty():
		return data.name
	if not String(data.id).is_empty():
		return String(data.id).replace("_", " ").capitalize()
	return ""
