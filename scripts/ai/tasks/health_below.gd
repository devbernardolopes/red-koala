@tool
extends EntityConditionTask

## Succeeds while the agent's hit points are strictly below [member fraction]
## of its maximum. The threshold is per-node, so the same subtree shape can
## be authored cautious (0.75) or desperate (0.25) in the editor.

@export_range(0.0, 1.0, 0.01) var fraction: float = 0.5


func _generate_name() -> String:
	return "Health below %d%%" % roundi(fraction * 100.0)


func _tick(_delta: float) -> Status:
	var entity: Entity = _entity()
	if not entity or entity.is_dead or entity.max_hit_points <= 0:
		return FAILURE
	var current_fraction: float = (
			float(entity.hit_points) / float(entity.max_hit_points))
	return SUCCESS if current_fraction < fraction else FAILURE
