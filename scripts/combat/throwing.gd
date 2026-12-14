class_name Throwing
extends RefCounted

## Pure throwing calculations: how far an entity can throw an item. Nothing
## here touches the world; [EntityActions] owns aim, flight and landing.

const MIN_RANGE: int = 1
const MAX_RANGE: int = 20

## Thrown glass flasks break more often the stronger the thrower: never
## below [constant BREAK_MIN_STR], even odds at [constant BREAK_MIN_STR],
## and certain at [constant BREAK_FULL_STR] and above.
const BREAK_MIN_STR: int = 10
const BREAK_MIN_CHANCE: float = 0.5
const BREAK_FULL_STR: int = 40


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


## Whether [param item] can break when thrown. Only glass flasks qualify
## today; future breakable materials add their check here.
static func can_break(item: Item) -> bool:
	return is_instance_valid(item) and item is GlassFlask


## Chance that a flask thrown by [param entity] breaks on landing, from
## effective Strength. Zero below [constant BREAK_MIN_STR].
static func flask_break_chance(entity: Entity) -> float:
	if not is_instance_valid(entity):
		return 0.0
	var effective_str: int = (
			entity.get_ability_score(&"STR") + entity.get_strength_bonus())
	if effective_str < BREAK_MIN_STR:
		return 0.0
	var span: float = float(BREAK_FULL_STR - BREAK_MIN_STR)
	var per_point: float = (1.0 - BREAK_MIN_CHANCE) / span
	return clampf(BREAK_MIN_CHANCE + float(effective_str - BREAK_MIN_STR) * per_point,
			BREAK_MIN_CHANCE, 1.0)


## The break roll for a thrown [param item], on the shared [member Dice.rng]
## so tests can seed it with [method Dice.seed_rng]. Certain and impossible
## chances short-circuit without drawing from the RNG.
static func should_break_flask(entity: Entity, item: Item) -> bool:
	if not can_break(item):
		return false
	var chance: float = flask_break_chance(entity)
	if chance <= 0.0:
		return false
	if chance >= 1.0:
		return true
	return Dice.rng.randf() < chance
