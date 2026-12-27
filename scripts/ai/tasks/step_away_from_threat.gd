@tool
extends EntityActionTask

## Takes one legal step that leaves the agent as far from the current
## threat ([constant BrainBlackboard.TARGET], set by a select task) as
## possible. Every neighbour the board allows is scored by footprint
## distance to the threat after the step; ties break randomly, so a
## cornered agent drifts laterally instead of freezing. Fails when there
## is no threat or no legal step, letting the caller fall through to its
## next behaviour (typically waiting).


func _generate_name() -> String:
	return "Step away from threat"


func _tick(_delta: float) -> Status:
	var entity: Entity = _entity()
	var board: Board = _board()
	var actions: EntityActions = _actions()
	if not entity or not board or not actions:
		return FAILURE
	if entity.is_paralyzed():
		return FAILURE
	var threat: Entity = blackboard.get_var(
			BrainBlackboard.TARGET, null, false) as Entity
	if not is_instance_valid(threat) or threat.is_dead or threat == entity:
		return FAILURE
	var mode: Helper.MoveMode = entity.get_move_mode()
	var origin: Vector2i = board.get_origin(entity)
	var threat_origin: Vector2i = board.get_origin(threat)
	var directions: Array[Vector2i] = Board.NEIGHBOURS.duplicate()
	directions.shuffle()
	var best_direction: Vector2i = Vector2i.ZERO
	var best_distance: int = -1
	for direction: Vector2i in directions:
		if not board.can_step(entity, direction, mode):
			continue
		var distance: int = Board.footprint_distance(
				origin + direction, entity.tile_size,
				threat_origin, threat.tile_size)
		if distance > best_distance:
			best_distance = distance
			best_direction = direction
	if best_direction == Vector2i.ZERO:
		return FAILURE
	return SUCCESS if actions.move(entity, best_direction) else FAILURE
