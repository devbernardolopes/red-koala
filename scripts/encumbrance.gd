class_name Encumbrance
extends RefCounted

## Encumbrance bands derived from the ratio between the weight an entity carries
## and its carry capacity.
##
## Nothing here touches the world: [method level_for] only observes an entity,
## and [Entity] caches the result in [member Entity.encumbrance_level]. All
## balance numbers live in the constants below so they are easy to retune.

enum EncumbranceLevel {
	NONE,
	BURDENED,
	STRAINED,
	OVERLOADED,
}

## Ratios of carried weight to carry capacity. Up to [constant NONE_MAX_RATIO]
## there is no penalty, up to [constant BURDENED_MAX_RATIO] the entity is
## burdened, up to [constant STRAINED_MAX_RATIO] it is strained and beyond that
## it is overloaded.
const NONE_MAX_RATIO: float = 1.0
const BURDENED_MAX_RATIO: float = 1.5
const STRAINED_MAX_RATIO: float = 2.0
## A single item heavier than this ratio of the entity's carry capacity
## cannot be taken (or thrown) at all, however empty the entity's hands are:
## 25% above where OVERLOADED begins.
const TOO_HEAVY_RATIO: float = STRAINED_MAX_RATIO * 1.25

## Speed multipliers per band.
const BURDENED_SPEED_MULTIPLIER: float = 0.75
const STRAINED_SPEED_MULTIPLIER: float = 0.5
const OVERLOADED_SPEED_MULTIPLIER: float = 0.5

## Combat penalties per band.
const STRAINED_ATTACK_PENALTY: int = 2
const OVERLOADED_ATTACK_PENALTY: int = 2
const STRAINED_DEFENSE_PENALTY: int = 2
const OVERLOADED_DEFENSE_PENALTY: int = 2


## The band [param entity] falls into right now. Entities with no capacity at
## all are treated as unencumbered.
static func level_for(entity: Entity) -> EncumbranceLevel:
	if not is_instance_valid(entity):
		return EncumbranceLevel.NONE
	var capacity: float = entity.get_carry_capacity()
	if capacity <= 0.0:
		return EncumbranceLevel.NONE
	var ratio: float = entity.get_carried_weight() / capacity
	if ratio <= NONE_MAX_RATIO:
		return EncumbranceLevel.NONE
	if ratio <= BURDENED_MAX_RATIO:
		return EncumbranceLevel.BURDENED
	if ratio <= STRAINED_MAX_RATIO:
		return EncumbranceLevel.STRAINED
	return EncumbranceLevel.OVERLOADED


## Whether [param item] alone is too heavy for [param entity] to take: its
## own weight (per single item) against [constant TOO_HEAVY_RATIO] times the
## entity's carry capacity. Entities with no capacity at all, invalid
## entities and items without item data are never too heavy, matching
## [method level_for].
static func is_too_heavy(entity: Entity, item: Item) -> bool:
	if not is_instance_valid(entity) or not is_instance_valid(item):
		return false
	var item_data: ItemData = item.get_item_data()
	if not item_data:
		return false
	var capacity: float = entity.get_carry_capacity()
	if capacity <= 0.0:
		return false
	return item_data.weight > TOO_HEAVY_RATIO * capacity


static func speed_multiplier(level: EncumbranceLevel) -> float:
	match level:
		EncumbranceLevel.BURDENED:
			return BURDENED_SPEED_MULTIPLIER
		EncumbranceLevel.STRAINED:
			return STRAINED_SPEED_MULTIPLIER
		EncumbranceLevel.OVERLOADED:
			return OVERLOADED_SPEED_MULTIPLIER
	return 1.0


static func attack_penalty(level: EncumbranceLevel) -> int:
	match level:
		EncumbranceLevel.STRAINED:
			return STRAINED_ATTACK_PENALTY
		EncumbranceLevel.OVERLOADED:
			return OVERLOADED_ATTACK_PENALTY
	return 0


static func defense_penalty(level: EncumbranceLevel) -> int:
	match level:
		EncumbranceLevel.STRAINED:
			return STRAINED_DEFENSE_PENALTY
		EncumbranceLevel.OVERLOADED:
			return OVERLOADED_DEFENSE_PENALTY
	return 0


static func blocks_movement(level: EncumbranceLevel) -> bool:
	return level == EncumbranceLevel.OVERLOADED


static func display_name(level: EncumbranceLevel) -> String:
	match level:
		EncumbranceLevel.BURDENED:
			return "Burdened"
		EncumbranceLevel.STRAINED:
			return "Strained"
		EncumbranceLevel.OVERLOADED:
			return "Overloaded"
	return "Unencumbered"
