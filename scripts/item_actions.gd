class_name ItemActions
extends RefCounted

## Item actions offered by the right-click Action menu in the Ground and
## Inventory panels.
##
## Choices are listed by what the item supports in that source, not by what
## the entity can currently do, so refusals (CAN'T REACH, cursed, and so on)
## still surface from the action layer when a choice is picked. Rows use the
## same shape as the Action panel's other choices; the panel appends its own
## Cancel row. New item actions append their choice here.

enum Source {
	GROUND,
	INVENTORY,
}


## Every choice [param item] supports for [param source], in menu order.
static func get_choices(_entity: Entity, item: Item,
		source: Source) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if not is_instance_valid(item):
		return result
	match source:
		Source.GROUND:
			result.append(_choice("Take", &"take"))
			if _is_drinkable(item):
				result.append(_choice("Drink", &"drink"))
			if _is_readable(item):
				result.append(_choice("Read", &"read"))
			result.append(_choice("Throw", &"throw"))
		Source.INVENTORY:
			if item.is_equipped:
				result.append(_choice("Unequip", &"unequip"))
			else:
				if _has_equip_slot(item):
					result.append(_choice("Equip", &"equip"))
				if _is_drinkable(item):
					result.append(_choice("Drink", &"drink"))
				if _is_readable(item):
					result.append(_choice("Read", &"read"))
				result.append(_choice("Drop", &"drop"))
			result.append(_choice("Throw", &"throw"))
	return result


static func _choice(text: String, meta: StringName) -> Dictionary:
	return {"text": text, "meta": meta}


## A full flask, mirroring what drinking actually accepts.
static func _is_drinkable(item: Item) -> bool:
	return (item is GlassFlask and item.data is ConsumableData
			and (item as GlassFlask).liquid_amount == 100)


static func _is_readable(item: Item) -> bool:
	# Blank paper has nothing written on it, so it offers no Read at all.
	if (item.data is ScrollData
			and (item.data as ScrollData).behavior
					== ScrollData.Behavior.BLANK):
		return false
	return item.data is BookData or item.data is ScrollData


static func _has_equip_slot(item: Item) -> bool:
	var item_data: ItemData = item.get_item_data()
	return item_data != null and not item_data.equipped_on.is_empty()
