class_name ObjectInfoBuilder
extends RefCounted

## Builds the info-panel data for one breakable [Base] object (a door, chest,
## crate, ...): a title, no visual preview, and sections of label/value rows.
## The panel itself stays content-agnostic (see [HudInfoPanel]); terrain uses
## [TerrainInfoBuilder] with the same shape.
##
## Rows describe what the object actually is: its material (with the
## material's damage weaknesses and resistances), remaining hit points,
## whether it can be walked through or seen through, flammability, and
## whether it is locked. Its authored drops are never shown.


## The info data for [param target_object].
static func build(target_object: Base) -> Dictionary:
	if not is_instance_valid(target_object):
		return {"title": "", "visual": null, "sections": []}
	var general_rows: Array[Dictionary] = []
	if target_object.object_material:
		general_rows.append(_row("Material", _data_name(target_object.object_material)))
	var object_rows: Array[Dictionary] = []
	if target_object.max_hp > 0:
		object_rows.append(_row("HP", "%d / %d" % [
				target_object.get_current_hp(), target_object.max_hp]))
	object_rows.append(_row("Walkable", "Yes" if target_object.walkable else "No"))
	object_rows.append(_row(
			"Blocks sight", "Yes" if target_object.blocks_sight else "No"))
	if target_object.is_flammable():
		object_rows.append(_row("Flammable", "Yes"))
	if target_object.reflective:
		object_rows.append(_row("Reflective", "Yes"))
	if target_object.lock_state != null:
		object_rows.append(_row(
				"Locked", "Yes" if target_object.is_locked() else "No"))
	if target_object.object_material:
		var weaknesses: Array[String] = []
		var resistances: Array[String] = []
		var modifiers: Dictionary[StringName, int] = (
				target_object.object_material.damage_modifiers)
		for kind_id: StringName in modifiers.keys():
			var modifier: int = modifiers[kind_id]
			var kind_name: String = _kind_name(kind_id)
			if modifier < 0:
				weaknesses.append(kind_name)
			elif modifier >= 100:
				resistances.append("%s (immune)" % kind_name)
			elif modifier > 0:
				resistances.append("%s (%d%%)" % [kind_name, modifier])
		if not weaknesses.is_empty():
			object_rows.append(_row("Weaknesses", ", ".join(weaknesses)))
		if not resistances.is_empty():
			object_rows.append(_row("Resistances", ", ".join(resistances)))
	var sections: Array = []
	if not general_rows.is_empty():
		sections.append({"title": "", "rows": general_rows})
	sections.append({"title": "Object", "rows": object_rows})
	return {
		"title": target_object.get_display_name(),
		"visual": null,
		"sections": sections,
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
