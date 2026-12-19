class_name ItemCandidates
extends RefCounted

## Item selection entries for targeted scrolls, shared by every behaviour:
## whole stacks in panel order — equipped by body slot, then unequipped
## inventory, then reachable ground items not hidden under blocks. A scroll's
## filter decides which items enter; see [Enchanting.collect_candidates] for
## the Enchantment flavour.

## Where a candidate's items come from, in panel order.
enum CandidateSource { EQUIPPED, INVENTORY, GROUND }


## Every entry [param entity] could pick from, keeping only items for which
## [param filter] (called with the item) returns true. Each entry is
## `{items, source, slot}` with the whole stack in `items`; `slot` is the
## equipped body part for EQUIPPED entries collected by slot, else null.
## Ground entries (sorted by name like the Ground panel) are included only
## when [param include_ground] is set, the ground is reachable and the item
## is not hidden under a block.
static func collect(entity: Entity, board: Board, filter: Callable,
		include_ground: bool = true) -> Array[Dictionary]:
	var candidates: Array[Dictionary] = []
	if not is_instance_valid(entity):
		return candidates
	var equipped_all: Array[Item] = []
	var body: BodyData = entity.get_body()
	# An untyped [] from a ternary cannot assign to the typed array.
	var body_parts: Array[AnatomyData] = []
	if body:
		body_parts = body.anatomy
	for part: AnatomyData in body_parts:
		for item: Item in entity.get_equipped_items_in_slot(part):
			if (not item.is_equipped or equipped_all.has(item)
					or not bool(filter.call(item))):
				continue
			var stack: Array[Item] = []
			for candidate_item: Item in entity.get_equipped_items_in_slot(part):
				if (not equipped_all.has(candidate_item)
						and bool(filter.call(candidate_item))
						and candidate_item.is_same_stack_as(item)):
					stack.append(candidate_item)
			candidates.append({
				"items": stack,
				"source": CandidateSource.EQUIPPED,
				"slot": part,
			})
			equipped_all.append_array(stack)
	for item: Item in entity.inventory:
		if (item.is_equipped and not equipped_all.has(item)
				and bool(filter.call(item))):
			candidates.append({
				"items": [item],
				"source": CandidateSource.EQUIPPED,
				"slot": null,
			})
			equipped_all.append(item)
	for group: Dictionary in HudItemRows.group_items(
			entity.inventory, equipped_all, true):
		var representative: Item = group.get("item")
		if not bool(filter.call(representative)):
			continue
		candidates.append({
			"items": group.get("items"),
			"source": CandidateSource.INVENTORY,
			"slot": null,
		})
	if include_ground and board and entity.can_reach_ground():
		var ground_items: Array[Item] = []
		for element: Base in board.get_elements_at(
				board.get_origin(entity)):
			if (element is Item and bool(filter.call(element as Item))
					and not _is_hidden_under_block(board, element as Item)):
				ground_items.append(element as Item)
		ground_items.sort_custom(HudItemRows.sort_items_by_name)
		for group: Dictionary in HudItemRows.group_items(
				ground_items, [], false):
			candidates.append({
				"items": group.get("items"),
				"source": CandidateSource.GROUND,
				"slot": null,
			})
	return candidates


## One entry picked uniformly over [param candidates] (entries, not items),
## or an empty dictionary when there are none.
static func pick_random(candidates: Array[Dictionary],
		rng: RandomNumberGenerator = null) -> Dictionary:
	if candidates.is_empty():
		return {}
	var roller: RandomNumberGenerator = (
			rng if rng else RandomNumberGenerator.new())
	return candidates[roller.randi_range(0, candidates.size() - 1)]


## Whether any block covering [param item]'s tile hides it (the same
## footprint intersection the fog uses to hide items under blocks).
static func _is_hidden_under_block(board: Board, item: Item) -> bool:
	var item_cells: Array[Vector2i] = Board.footprint_cells(
			board.get_origin(item), item.tile_size)
	for element: Base in board.get_elements_at(board.get_origin(item)):
		if element == item or not element.hides_items_beneath():
			continue
		var block_cells: Array[Vector2i] = Board.footprint_cells(
				board.get_origin(element), element.tile_size)
		for cell: Vector2i in item_cells:
			if block_cells.has(cell):
				return true
	return false
