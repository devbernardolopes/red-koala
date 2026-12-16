class_name Enchanting
extends RefCounted

## Enchantment attempts over one identical stack of items: each item rolls
## its own failure chance per level. Levels at or below the item's
## [member ItemData.max_enchantment] never fail; each level above adds
## 10% failure. A failed item is destroyed and the holder takes damage
## equal to its level before the failed step, in d10 dice, summed over the
## batch and taken once. Disenchanting never fails and clamps at 0.

const EXPLOSION_SIDES: int = 10

class EnchantResult extends RefCounted:
	## Items that survived at their new level (also the disenchanted ones).
	var enchanted: Array[Item] = []
	## Items destroyed by a failed step. Invalid right after the frame in
	## which [Enchanting.apply] queue-freed them, like any freed item.
	var destroyed: Array[Item] = []
	## Total explosion damage taken by the holder, summed over failures.
	var damage: int = 0
	## Surviving copies across stack nodes (their quantities after any
	## destroyed copies were removed); 0 when no stack was involved.
	var enchanted_copies: int = 0
	## Copies destroyed across stack nodes, including copies lost from a
	## node that itself survived with the rest of its stack.
	var destroyed_copies: int = 0
	## The requested change per item (positive to enchant, negative to
	## disenchant).
	var delta: int = 0
	## Final level per item: survivors at their new level, destroyed items
	## at the level they held before the failed step.
	var final_levels: Dictionary[Item, int] = {}
	## Whether anything actually changed (a level moved or an item was
	## destroyed). A disenchant of an already level-0 stack changes nothing.
	var changed: bool = false


## Failure chance for raising [param item] to [param target_level]: 0 at or
## below its authored maximum, else 10% per level above it, capped at 100%.
static func failure_chance(item: Item, target_level: int) -> float:
	var max_level: int = 5
	if is_instance_valid(item):
		var item_data: ItemData = item.get_item_data()
		if item_data:
			max_level = item_data.max_enchantment
	if target_level <= max_level:
		return 0.0
	return clampf(0.1 * float(target_level - max_level), 0.0, 1.0)


## Applies [param delta] enchantment steps to every item in [param items]
## (one identical stack), owned by [param entity]. Ineligible items (no
## data, or [member ItemData.can_be_enchanted] false) refuse the whole
## call with an empty result. Destroyed items leave inventory, equipment
## and the board cleanly (cursed items included); the holder then takes
## the summed explosion damage once, with no killer. The holder may die
## from it; callers must tolerate that. One Journal entry summarises the
## call for a playable holder.
static func apply(entity: Entity, items: Array[Item], delta: int,
		rng: RandomNumberGenerator = null) -> EnchantResult:
	var result: EnchantResult = EnchantResult.new()
	result.delta = delta
	if (not is_instance_valid(entity) or items.is_empty() or delta == 0
			or not _all_eligible(items)):
		return result
	var roller: RandomNumberGenerator = (
			rng if rng else RandomNumberGenerator.new())
	if delta > 0:
		for item: Item in items:
			# Each copy in a stack node rolls its own steps, exactly as
			# separate one-copy nodes would: survivors share the new
			# level, destroyed copies only reduce the node's quantity.
			var copies: int = item.quantity
			var initial_level: int = item.enchantment_level
			var destroyed_copies: int = 0
			var survivor_level: int = initial_level
			for _copy_index: int in copies:
				var level_before: int = initial_level
				var copy_destroyed: bool = false
				for _step: int in delta:
					var target: int = level_before + 1
					var chance: float = failure_chance(item, target)
					if chance > 0.0 and roller.randf() < chance:
						for _die: int in level_before:
							result.damage += roller.randi_range(
									1, EXPLOSION_SIDES)
						destroyed_copies += 1
						copy_destroyed = true
						break
					level_before = target
				if not copy_destroyed:
					survivor_level = level_before
			result.destroyed_copies += destroyed_copies
			result.changed = true
			if destroyed_copies >= copies:
				result.final_levels[item] = initial_level
				result.destroyed.append(item)
			else:
				result.enchanted_copies += copies - destroyed_copies
				if destroyed_copies > 0:
					item.quantity = copies - destroyed_copies
				item.enchantment_level = survivor_level
				result.final_levels[item] = survivor_level
				result.enchanted.append(item)
	else:
		for item: Item in items:
			var initial_level: int = item.enchantment_level
			var new_level: int = maxi(0, initial_level + delta)
			item.enchantment_level = new_level
			result.final_levels[item] = new_level
			result.enchanted.append(item)
			result.enchanted_copies += item.quantity
			if new_level != initial_level:
				result.changed = true
	for item: Item in result.destroyed:
		_destroy_item(entity, item)
	entity._update_properties()
	entity.stats_changed.emit()
	entity.inventory_changed.emit()
	Journal.enchanted(entity, result)
	if result.damage > 0 and is_instance_valid(entity):
		# TODO(enchant): choose the explosion's damage type/element (and
		# any area effect) here once explosions have an authored element;
		# until then this is untyped damage with no killer, so no XP.
		entity.take_damage(result.damage, null)
	return result


## Whether [param item] can be enchanted at all: it exists and its data
## allows enchantment. The Enchantment scroll itself fails this (scroll
## data is never enchantable), so it never appears as a candidate.
static func is_eligible(item: Item) -> bool:
	if not is_instance_valid(item):
		return false
	var item_data: ItemData = item.get_item_data()
	return item_data != null and item_data.can_be_enchanted


static func _all_eligible(items: Array[Item]) -> bool:
	for item: Item in items:
		if not is_eligible(item):
			return false
	return true


## Every enchantable entry [param entity] could pick from, in panel order:
## see [ItemCandidates.collect], with [method is_eligible] as the filter.
static func collect_candidates(entity: Entity,
		board: Board) -> Array[Dictionary]:
	return ItemCandidates.collect(
			entity, board, Callable(Enchanting, &"is_eligible"))


## Removes [param item] from its holder and the world: unequipped first
## (cursed included, through the force path), then out of the inventory
## (or off the board when it was lying loose), and freed.
static func _destroy_item(entity: Entity, item: Item) -> void:
	if not is_instance_valid(item):
		return
	if item.is_equipped:
		entity.force_unequip(item)
		item.is_equipped = false
	if entity.inventory.has(item):
		entity.drop(item, true)
	else:
		var owner_level: Level = Level.of(item)
		var item_board: Board = owner_level.board if owner_level else null
		if item_board and item_board.get_all_elements().has(item):
			item_board.unregister(item)
	item.queue_free()
