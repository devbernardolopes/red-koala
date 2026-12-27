@tool
extends EntityActionTask

## Performs one authored door interaction ([Door] action ids: `unlock`,
## `open`, `close`, `lock`) on the routine door through
## [EntityActions.interact_with_object]. Succeeds only when the agent is
## adjacent and the door actually offers that choice right now — which is
## what enforces the key/equip and open/closed preconditions. Fails
## freely otherwise, so a door subtree can fall through to its approach
## or next-state branch.


@export var action: StringName = &"unlock"


func _generate_name() -> String:
	return "Interact door: %s" % String(action)


func _tick(_delta: float) -> Status:
	var entity: Entity = _entity()
	var actions: EntityActions = _actions()
	if not entity or not actions or entity.is_dead:
		return FAILURE
	var door: Door = DoorResolver.resolve(entity)
	if not door:
		return FAILURE
	for choice: Dictionary in door.get_interaction_choices(entity):
		if choice.get("meta") == action:
			return SUCCESS if actions.interact_with_object(
					entity, door, action) else FAILURE
	return FAILURE
