class_name ItemInfoBuilder
extends RefCounted

## Builds the info-panel data for one [Item]: a title, the item to preview
## and sections of label/value rows. The panel itself stays
## content-agnostic (see [HudInfoPanel]); later element types add their own
## builder with the same shape.
##
## Rows describe what combat actually uses: weapon bonuses come from
## [method Combat.weapon_profile] (enchantment folded into damage, not
## attack) and armor defense from [method Combat.armor_defense], instead
## of being recalculated here. Unknown mystic modifiers reveal nothing:
## the title suffix goes through [method HudItemRows.modifier_suffix],
## which stays silent until the modifier is known.

## The info data for [param item]. [param quantity_override] is the total
## copies a grouped stack row represents; -1 reads the item's own
## quantity.
static func build(item: Item, quantity_override: int = -1) -> Dictionary:
	if not is_instance_valid(item):
		return {"title": "", "visual": null, "sections": []}
	var item_data: ItemData = item.get_item_data()
	var title: String = item.get_panel_name()
	var modifier: String = HudItemRows.modifier_suffix(item)
	if not modifier.is_empty():
		title = (title + " " + modifier).strip_edges()
	var total_quantity: int = item.quantity
	if quantity_override >= 0:
		total_quantity = quantity_override
	var sections: Array = []
	var general_rows: Array[Dictionary] = []
	if item_data:
		if not item_data.description.is_empty():
			general_rows.append(_row("Description", item_data.description, true))
		if total_quantity > 1:
			general_rows.append(_row("Quantity", str(total_quantity)))
		general_rows.append(_row(
				"Weight", _weight_text(item_data, total_quantity)))
		if item_data.material:
			general_rows.append(_row("Material", _data_name(item_data.material)))
	if not general_rows.is_empty():
		sections.append({"title": "", "rows": general_rows})
	if item_data is WeaponData:
		var weapon_rows: Array[Dictionary] = _weapon_rows(
				item, item_data as WeaponData)
		if not weapon_rows.is_empty():
			sections.append({"title": "Weapon", "rows": weapon_rows})
	if item_data is ArmorData:
		var armor_rows: Array[Dictionary] = _armor_rows(
				item, item_data as ArmorData)
		if not armor_rows.is_empty():
			sections.append({"title": "Armor", "rows": armor_rows})
	return {"title": title, "visual": item, "sections": sections}


static func _weapon_rows(item: Item,
		weapon_data: WeaponData) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	var profile: AttackProfile = Combat.weapon_profile(item)
	if weapon_data.category:
		rows.append(_row("Category", _data_name(weapon_data.category)))
	rows.append(_row("Damage", _damage_text(profile)))
	if weapon_data.damage_type:
		rows.append(_row("Damage type", _data_name(weapon_data.damage_type)))
	var element: ResistanceData = item.damage_element_override
	if not element:
		element = weapon_data.damage_element
	if element:
		rows.append(_row("Element", _data_name(element)))
	rows.append(_row("Attack bonus", _bonus_text(profile.attack_bonus)))
	if weapon_data.finesse:
		rows.append(_row("Finesse", "Yes"))
	if weapon_data.reach > 1:
		rows.append(_row("Reach", str(weapon_data.reach)))
	if weapon_data.ranged:
		rows.append(_row("Max distance", "%d tiles" % weapon_data.max_distance))
	if not weapon_data.projectiles.is_empty():
		var projectile_names: Array[String] = []
		for projectile: WeaponData in weapon_data.projectiles:
			if projectile:
				projectile_names.append(_data_name(projectile))
		if not projectile_names.is_empty():
			rows.append(_row(
					"Accepted projectiles", ", ".join(projectile_names)))
	return rows


static func _armor_rows(item: Item,
		armor_data: ArmorData) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	if armor_data.category:
		rows.append(_row("Category", _data_name(armor_data.category)))
	rows.append(_row("Defense", str(Combat.armor_defense(item))))
	if not armor_data.bonus_against.is_empty():
		var against_names: Array[String] = []
		for damage_type: DamageData in armor_data.bonus_against:
			if damage_type:
				against_names.append(_data_name(damage_type))
		if not against_names.is_empty():
			rows.append(_row("Bonus against", ", ".join(against_names)))
	return rows


## One label/value row. [param span_row] asks the panel to lay the value
## out full-width under the label instead of beside it.
static func _row(label_text: String, value_text: String,
		span_row: bool = false) -> Dictionary:
	return {"label": label_text, "value": value_text, "span": span_row}


static func _weight_text(item_data: ItemData, total_quantity: int) -> String:
	var text: String = "%.1f kg" % item_data.weight
	if total_quantity > 1:
		text += " (%.1f kg total)" % (item_data.weight * float(total_quantity))
	return text


static func _damage_text(profile: AttackProfile) -> String:
	var text: String = "%dd%d" % [profile.damage_dice, profile.damage_sides]
	if profile.damage_bonus > 0:
		text += "+%d" % profile.damage_bonus
	elif profile.damage_bonus < 0:
		text += "%d" % profile.damage_bonus
	return text


static func _bonus_text(bonus: int) -> String:
	return ("+%d" % bonus) if bonus > 0 else ("%d" % bonus)


## Data resources fall back to their id when they have no display name.
static func _data_name(data: BaseData) -> String:
	if not data:
		return ""
	if not data.name.is_empty():
		return data.name
	if not String(data.id).is_empty():
		return String(data.id).replace("_", " ").capitalize()
	return ""
