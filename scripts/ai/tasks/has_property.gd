@tool
extends EntityConditionTask

## Succeeds while the agent carries [member property_id] (any source:
## innate, item, spell or transient). Generic gate for property-driven
## behaviour branches, e.g. `fear` fleeing or `confusion` refusal.

@export var property_id: StringName = &"fear"


func _generate_name() -> String:
	return "Has property %s" % String(property_id)


func _tick(_delta: float) -> Status:
	var entity: Entity = _entity()
	if (entity and not property_id.is_empty()
			and entity.has_property_id(property_id)):
		return SUCCESS
	return FAILURE
