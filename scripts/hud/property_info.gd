class_name PropertyInfoBuilder
extends RefCounted

## Builds the info-panel data for one [PropertyData]: a title, the
## property's authored visual when it has one, and sections of
## label/value rows. The panel itself stays
## content-agnostic (see [HudInfoPanel]); later element types add their
## own builder with the same shape.
##
## Rows describe the property itself: its description, challenge power
## bonus when authored, the properties it immunises, and any anatomy
## requirement. [param source_labels] are the preformatted source
## annotations the Character panel already shows beside the property
## name (granting items, remaining turns), repeated here in full.


## The info data for [param property].
static func build(property: PropertyData,
		source_labels: Array = []) -> Dictionary:
	if not property:
		return {"title": "", "visual": null, "sections": []}
	var general_rows: Array[Dictionary] = []
	if not property.description.is_empty():
		general_rows.append(
				_row("Description", property.description, true))
	if property.power_bonus != 0.0:
		var percent: int = int(round(property.power_bonus * 100.0))
		var bonus_text: String = (
				"+%d%%" % percent if percent >= 0 else "%d%%" % percent)
		general_rows.append(_row("Power bonus", bonus_text))
	if not property.immunities.is_empty():
		var immunity_names: Array[String] = []
		for immunity: PropertyData in property.immunities:
			if immunity:
				immunity_names.append(_data_name(immunity))
		if not immunity_names.is_empty():
			general_rows.append(_row(
					"Immunities", ", ".join(immunity_names)))
	if property.required_anatomy_flag != &"":
		general_rows.append(_row("Requires anatomy", String(
				property.required_anatomy_flag).replace(
						"_", " ").capitalize()))
	var sections: Array = []
	if not general_rows.is_empty():
		sections.append({"title": "", "rows": general_rows})
	if not source_labels.is_empty():
		var source_texts: Array[String] = []
		for label: Variant in source_labels:
			source_texts.append(String(label))
		sections.append({"title": "Sources", "rows": [
			_row("Active sources", ", ".join(source_texts), true),
		]})
	return {
		"title": _display_name(property), "visual": null,
		"visual_texture": property.visual,
		"sections": sections,
	}


static func _display_name(property: PropertyData) -> String:
	if not property.name.is_empty():
		return property.name
	if not String(property.id).is_empty():
		return String(property.id).replace("_", " ").capitalize()
	return "Property"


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
