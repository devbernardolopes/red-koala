@tool
extends EntityConditionTask

## Succeeds while the routine door is in [member state]: `locked`,
## `open`, `closed` (shut but unlocked), or `broken`.


@export var state: StringName = &"locked"


func _generate_name() -> String:
	return "Door is %s" % String(state)


func _tick(_delta: float) -> Status:
	var entity: Entity = _entity()
	if not entity:
		return FAILURE
	var door: Door = DoorResolver.resolve(entity)
	if not door:
		return FAILURE
	match state:
		&"locked":
			return SUCCESS if door.is_locked() else FAILURE
		&"open":
			return SUCCESS if door.is_open() else FAILURE
		&"closed":
			var is_closed: bool = (not door.is_open() and not door.is_locked()
					and not door.is_broken())
			return SUCCESS if is_closed else FAILURE
		&"broken":
			return SUCCESS if door.is_broken() else FAILURE
	return FAILURE
