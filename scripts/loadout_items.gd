class_name LoadoutItems
extends RefCounted

## Shared [LoadoutEntry] instantiation: resolving choice groups, rolling
## quantities and creating item instances with an entry's per-instance
## overrides applied. Used by [Entity.materialize_loadout] (which then
## inventories and equips the results) and by terrain drops (which place
## them on the ground), so both grant items identically and never mutate
## the shared entry resources.

## The concrete entry to instantiate for [param entry]: the entry itself
## when it carries no alternatives, otherwise one uniformly picked usable
## alternative, resolved recursively (alternatives may nest). Unusable
## alternatives (no scene reachable through their own alternatives) are
## warned about and skipped before the pick, so the pick is uniform over
## the usable ones. Null when a choice group has no usable alternative.
static func resolve_entry(entry: LoadoutEntry,
		rng: RandomNumberGenerator, owner_name: String = "",
		visited: Array[LoadoutEntry] = []) -> LoadoutEntry:
	if entry.alternatives.is_empty():
		return entry
	if visited.has(entry):
		push_warning(("%s loadout choice group cycles through itself; "
				+ "skipping.") % owner_name)
		return null
	visited.append(entry)
	if entry.scene:
		push_warning(("%s loadout entry has both a scene and alternatives; "
				+ "the alternatives win, the scene is ignored.") % owner_name)
	var candidates: Array[LoadoutEntry] = []
	for alternative: LoadoutEntry in entry.alternatives:
		if not alternative:
			continue
		if entry_has_scene(alternative, {}):
			candidates.append(alternative)
		else:
			push_warning(("%s loadout choice alternative has no scene; "
					+ "skipping it.") % owner_name)
	if candidates.is_empty():
		push_warning(("%s loadout choice entry has no usable alternative; "
				+ "skipping.") % owner_name)
		return null
	var picked: LoadoutEntry = candidates[0]
	if candidates.size() > 1:
		picked = candidates[rng.randi_range(0, candidates.size() - 1)]
	return resolve_entry(picked, rng, owner_name, visited)


## Whether [param entry] can reach a scene without choosing: itself when
## it has no alternatives, or any alternative that can. [param seen]
## guards against cyclic alternative graphs authored through shared
## resources.
static func entry_has_scene(entry: LoadoutEntry,
		seen: Dictionary) -> bool:
	if not entry or seen.has(entry):
		return false
	if entry.alternatives.is_empty():
		return entry.scene != null
	seen[entry] = true
	for alternative: LoadoutEntry in entry.alternatives:
		if entry_has_scene(alternative, seen):
			seen.erase(entry)
			return true
	seen.erase(entry)
	return false


## How many copies of [param entry] to instantiate: one roll inside its
## authored quantity range, or the fixed bound when the range is a
## single value (consuming no draw from [param rng] in that case).
static func roll_quantity(entry: LoadoutEntry,
		rng: RandomNumberGenerator) -> int:
	var min_quantity: int = maxi(entry.min_quantity, 1)
	var max_quantity: int = maxi(entry.max_quantity, min_quantity)
	if max_quantity == min_quantity:
		return min_quantity
	return rng.randi_range(min_quantity, max_quantity)


## Instantiates [param entry]'s rolled number of copies (resolving choice
## groups first), each with the entry's overrides applied. A stackable
## entry becomes one node carrying the whole rolled quantity instead of
## one node per copy. The instances are parentless; the caller decides
## where they go (inventory, ground, ...). Returns the created items.
static func instantiate_entry(entry: LoadoutEntry,
		rng: RandomNumberGenerator, owner_name: String = "") -> Array[Item]:
	var created: Array[Item] = []
	var concrete_entry: LoadoutEntry = resolve_entry(entry, rng, owner_name)
	if not concrete_entry:
		return created
	if not concrete_entry.scene:
		push_warning("%s loadout entry has no scene; skipping."
				% owner_name)
		return created
	var quantity: int = roll_quantity(concrete_entry, rng)
	for _copy_index: int in range(quantity):
		var instance_node: Node = concrete_entry.scene.instantiate()
		if not instance_node is Item:
			var scene_warning: String = (
					"%s loadout scene %s does not root an Item; "
					+ "skipping entry.")
			push_warning(scene_warning % [owner_name,
					concrete_entry.scene.resource_path])
			instance_node.free()
			break
		var item: Item = instance_node as Item
		apply_entry(item, concrete_entry)
		created.append(item)
		if item.is_stackable():
			# One node carrying the whole rolled amount replaces one node
			# per copy; non-stackable entries keep instantiating per copy.
			item.quantity = quantity
			break
	return created


## Writes [param entry]'s per-instance overrides onto a freshly
## instantiated [param item], before it joins an inventory or the tree.
## A flask entry's data override becomes its liquid, marked full so the
## unparented carried flask is drinkable without a round in the tree.
static func apply_entry(item: Item, entry: LoadoutEntry) -> void:
	if entry.item_data:
		if item is GlassFlask and entry.item_data is ConsumableData:
			var flask: GlassFlask = item as GlassFlask
			flask.set_liquid(entry.item_data as ConsumableData)
			flask.liquid_amount = 100
		else:
			item.data = entry.item_data
	item.mystic_modifier = entry.mystic_modifier
	item.enchantment_level = entry.enchantment_level
	item.damage_element_override = entry.damage_element_override
	item.mystic_known = entry.identified
