class_name PropertyGate
extends RefCounted

## The single gate every attempt to grant a property passes through, in
## order: already effective (a silent no-op), the property's anatomy
## requirement, then immunity granted by another effective property.
## [Entity] routes durable, consumable and transient grants through here,
## and the runtime suppression in [method Entity.get_properties] applies
## the same anatomy and immunity rules to item-granted and innate
## properties, which are suppressed rather than removed.

enum Block {
	NONE,
	ALREADY_HAS,
	ANATOMY,
	IMMUNE,
}

## The part that has `can_be_confused = false` on purpose: an enlightened
## mind cannot be confused, so a blocked anatomy requirement reads as
## NO EFFECT there rather than the property's missing-anatomy label.
const ENLIGHTENED_MIND_ID: StringName = &"enlightened_mind"


## Why [param entity] cannot newly acquire [param property], or
## [constant Block.NONE] when it can. Purely a check: nothing is labelled,
## stored or removed here.
static func check(entity: Entity, property: PropertyData) -> Block:
	if not is_instance_valid(entity) or not property:
		return Block.ALREADY_HAS
	if entity.has_property_id(property.id):
		return Block.ALREADY_HAS
	if not anatomy_met(entity, property):
		return Block.ANATOMY
	for other: PropertyData in entity.get_properties():
		if (other and other.id != property.id
				and grants_immunity_to(other, property)):
			return Block.IMMUNE
	return Block.NONE


## Whether [param entity]'s body meets [param property]'s anatomy
## requirement. A property with no requirement always meets it.
static func anatomy_met(entity: Entity, property: PropertyData) -> bool:
	if (not is_instance_valid(entity) or not property
			or property.required_anatomy_flag == &""):
		return true
	return entity.has_anatomy_flag(property.required_anatomy_flag)


## The floating label for a blocked acquisition: anatomy blocks read
## NO EFFECT on an enlightened mind, otherwise the property's
## [member PropertyData.missing_anatomy_label] (falling back to
## NO EFFECT); immune blocks read IMMUNE. Unblocked and already-held
## acquisitions are silent and return an empty string.
static func label_for(entity: Entity, property: PropertyData,
		block: Block) -> String:
	match block:
		Block.ANATOMY:
			if _has_enlightened_mind(entity):
				return "NO EFFECT"
			if property and not property.missing_anatomy_label.is_empty():
				return property.missing_anatomy_label
			return "NO EFFECT"
		Block.IMMUNE:
			return "IMMUNE"
	return ""


static func grants_immunity_to(other: PropertyData,
		property: PropertyData) -> bool:
	if not other or not property:
		return false
	for immunity: PropertyData in other.immunities:
		if immunity and immunity.id == property.id:
			return true
	return false


static func _has_enlightened_mind(entity: Entity) -> bool:
	if not is_instance_valid(entity):
		return false
	var body: BodyData = entity.get_body()
	if not body:
		return false
	for part: AnatomyData in body.anatomy:
		if part and part.id == ENLIGHTENED_MIND_ID:
			return true
	return false
