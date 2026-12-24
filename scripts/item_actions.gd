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
			_append_partial_choices(result, item, "Take")
			if _is_drinkable(item):
				result.append(_choice("Drink", &"drink"))
			if _is_readable(item):
				result.append(_choice("Read", &"read"))
			result.append(_choice("Throw", &"throw"))
		Source.INVENTORY:
			if item.is_equipped:
				# An equipped wand can be zapped right away, charges or
				# not: the action layer reveals an empty wand's count
				# when the choice is picked (see EntityActions.zap_wand).
				if item is Wand:
					result.append(_choice("Zap", &"zap"))
				result.append(_choice("Unequip", &"unequip"))
			else:
				if _has_equip_slot(item):
					result.append(_choice("Equip", &"equip"))
				if _is_drinkable(item):
					result.append(_choice("Drink", &"drink"))
				if _is_readable(item):
					result.append(_choice("Read", &"read"))
				result.append(_choice("Drop", &"drop"))
				_append_partial_choices(result, item, "Drop")
			result.append(_choice("Throw", &"throw"))
	result.append(_choice("Info", &"info"))
	return result


## Copies a partial-stack choice moves for [param item], or -1 when the
## choice does not apply: `take_one`/`drop_one` move 1 copy, the half
## variants move half the stack (floor) and only apply when that is at
## least 2 copies, so quantities 2-3 offer no distinct half. Amounts apply
## to the representative stack node; whole-stack choices still cover
## groups spread over several nodes.
static func stack_amount(item: Item, choice_id: StringName) -> int:
	if not is_instance_valid(item) or not item.is_stackable() or item.quantity < 2:
		return -1
	match choice_id:
		&"take_one", &"drop_one":
			return 1
		&"take_half", &"drop_half":
			var half_amount: int = floori(float(item.quantity) / 2.0)
			return half_amount if half_amount >= 2 else -1
	return -1


## Appends the Half/One variants of [param verb] ("Take"/"Drop") offered for
## a stackable [param item] holding more than one copy.
static func _append_partial_choices(result: Array[Dictionary], item: Item,
		verb: String) -> void:
	var verb_id: String = verb.to_lower()
	var half_amount: int = stack_amount(item, StringName(verb_id + "_half"))
	if half_amount >= 2:
		result.append(_choice(
				"%s Half (%d)" % [verb, half_amount],
				StringName(verb_id + "_half")))
	if stack_amount(item, StringName(verb_id + "_one")) >= 1:
		result.append(_choice(
				"%s 1" % verb, StringName(verb_id + "_one")))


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
