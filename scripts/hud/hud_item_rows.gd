class_name HudItemRows
extends RefCounted

## Static row builders shared by the HUD panels and the enchant selection
## panel: equipped slot rows, grouped stack rows, stack grouping, and the
## small helpers behind them. [Hud] keeps thin instance wrappers with the
## same shapes, so panel behaviour is unchanged whichever entry point a
## caller uses.


## A body-part slot row: the body part is the muted title and the item name
## sits below it in the prominent style (see "swap_label_styles"). When
## [param viewer] is given and cannot use the item's required skill, the
## item name (title or subtitle) gains an " (unskilled)" suffix; panels
## outside Ground/Inventory pass no viewer and stay unadorned.
static func make_equipped_row(item: Item, body_part_name: String = "",
		items: Array[Item] = [], viewer: Entity = null) -> Dictionary:
	var subtitle: String = ""
	var title: String = body_part_name
	if title.is_empty():
		title = item.get_panel_name() + unskilled_suffix(item, viewer)
	else:
		subtitle = item.get_panel_name() + unskilled_suffix(item, viewer)
	var row_items: Array[Item] = []
	if items.is_empty():
		row_items.append(item)
	else:
		row_items.append_array(items)
	var suffix: String = (
			"×%d" % total_quantity(row_items) if total_quantity(row_items) > 1 else "")
	var modifier: String = modifier_suffix(item)
	if not modifier.is_empty():
		suffix = (suffix + " " + modifier).strip_edges()
	var total_weight: float = 0.0
	for row_item: Item in row_items:
		total_weight += get_weight(row_item)
	return {
		"text": title,
		"subtitle": subtitle,
		"swap_label_styles": true,
		"suffix": suffix,
		"meta": item,
		"items": row_items,
		"visual": item,
		"weight": total_weight,
		"label_color": item.get_label_color(),
		"dim": false,
	}


static func make_group_row(group: Dictionary,
		viewer: Entity = null) -> Dictionary:
	var items: Array[Item] = group.get("items")
	var representative: Item = group.get("item")
	var suffix: String = ""
	if total_quantity(items) > 1:
		suffix = "×%d" % total_quantity(items)
	var modifier: String = modifier_suffix(representative)
	if not modifier.is_empty():
		suffix = (suffix + " " + modifier).strip_edges()
	return {
		"text": representative.get_panel_name()
			+ unskilled_suffix(representative, viewer),
		"suffix": suffix,
		"meta": representative,
		"items": items,
		"visual": representative,
		"weight": float(group.get("weight", 0.0)),
		"label_color": representative.get_label_color(),
		"dim": false,
	}


## Groups items into stacks. Inventory excludes equipped items; ground items
## include every item in the supplied list.
static func group_items(items: Array[Item], exclude: Array[Item],
		skip_equipped: bool) -> Array[Dictionary]:
	var groups: Array[Dictionary] = []
	var exclude_set: Dictionary[Item, bool] = {}
	for excluded_item: Item in exclude:
		exclude_set[excluded_item] = true
	for item: Item in items:
		if ((skip_equipped and item.is_equipped)
				or exclude_set.has(item)):
			continue
		var group: Dictionary = {}
		for candidate: Dictionary in groups:
			if is_same_stack(candidate, item):
				group = candidate
				break
		if group.is_empty():
			var _group_items: Array[Item] = [item]
			groups.append({
				"item": item,
				"items": _group_items,
				"weight": get_weight(item),
			})
			continue
		var stack: Array[Item] = group.get("items")
		stack.append(item)
		group["weight"] = float(group.get("weight", 0.0)) + get_weight(item)
	return groups


static func is_same_stack(group: Dictionary, item: Item) -> bool:
	var representative: Item = group.get("item")
	return representative.is_same_stack_as(item)


## Copies represented by [param items]: each node's quantity (1 for
## non-stackable items), so rows over a single stack node read the same as
## rows over one node per copy did.
static func total_quantity(items: Array[Item]) -> int:
	var total: int = 0
	for item: Item in items:
		if is_instance_valid(item):
			total += item.quantity
	return total


static func get_weight(item: Item) -> float:
	return item.get_total_weight()


## " (unskilled)" when [param viewer] exists and cannot use [param item]'s
## required weapon/armor skill (see [method Entity.can_use_item_skill]).
## The suffix lives only in the row label: it never alters the item's
## display name, sorting, identity, or stack grouping.
static func unskilled_suffix(item: Item, viewer: Entity = null) -> String:
	if is_instance_valid(viewer) and not viewer.can_use_item_skill(item):
		return " (unskilled)"
	return ""


## Mystic modifiers are shown after the count, but only once the party has
## learned them. Unknown items reveal nothing.
static func modifier_suffix(item: Item) -> String:
	if not item.mystic_known:
		return ""
	match item.mystic_modifier:
		Helper.MysticModifier.CURSED:
			return "Cursed"
		Helper.MysticModifier.BLESSED:
			return "Blessed"
	return ""


## A Party panel row: the member's name over the name of the level it is
## currently on, previewing the entity itself at a larger cell size.
## [param dim] marks members that cannot be switched to right now.
static func make_party_row(entity: Entity, level_name: String = "",
		dim: bool = false) -> Dictionary:
	return {
		"text": entity.get_display_name(),
		"subtitle": level_name,
		"meta": entity,
		"entity": entity,
		"visual_size": 40.0,
		"dim": dim,
	}


static func sort_items_by_name(a: Item, b: Item) -> bool:
	return a.get_display_name().nocasecmp_to(b.get_display_name()) < 0
