class_name Throwing
extends RefCounted

## Pure throwing calculations: how far an entity can throw an item. Nothing
## here touches the world; [EntityActions] owns aim, flight and landing.

const MIN_RANGE: int = 1
const MAX_RANGE: int = 20


## Weight in kilograms of a single [param item], or 0 without item data.
static func item_weight(item: Item) -> float:
	if not is_instance_valid(item):
		return 0.0
	var item_data: ItemData = item.get_item_data()
	return item_data.weight if item_data else 0.0


## Tiles [param entity] can throw [param item]: ten tiles per point of
## effective Strength per kilogram, clamped to [constant MIN_RANGE] through
## [constant MAX_RANGE]. Weightless items always reach [constant MAX_RANGE].
static func get_range(entity: Entity, item: Item) -> int:
	var weight: float = item_weight(item)
	if weight <= 0.0 or not is_instance_valid(entity):
		return MAX_RANGE
	var effective_str: int = (
			entity.get_ability_score(&"STR") + entity.get_strength_bonus())
	return clampi(floori(float(effective_str) * 10.0 / weight),
			MIN_RANGE, MAX_RANGE)
