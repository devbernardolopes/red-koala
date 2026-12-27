@tool
extends EntityActionTask

## Makes a tile adjacent to the routine door the blackboard destination
## (path-seeded), unless the agent is already adjacent — then it fails so
## the following interact branch runs this tick. Either door side counts
## as adjacent; which side matters is [DoorResolver]'s entry-side record.
## Free: spends no action. Fails with no resolvable door, already
## adjacent, or no path to any adjacent tile.


func _generate_name() -> String:
	return "Pick door destination"


func _tick(_delta: float) -> Status:
	var entity: Entity = _entity()
	var board: Board = _board()
	if not entity or not board or entity.is_dead:
		return FAILURE
	var door: Door = DoorResolver.resolve(entity)
	if not door:
		return FAILURE
	# Record the approach side now, while the agent is still outside.
	DoorResolver.entry_side(entity, board, door)
	# On the door tile itself counts as at the door too: failing here lets
	# the next branch (interact, or step beyond) run instead of picking a
	# tile back on the approach side and oscillating across the threshold.
	if (board.is_footprints_adjacent(entity, door)
			or board.get_origin(entity) == board.get_origin(door)):
		return FAILURE
	var path: Array[Vector2i] = board.find_path_to_adjacent(
			entity, door, entity.get_move_mode())
	if path.is_empty():
		return FAILURE
	var destination: Vector2i = path[path.size() - 1]
	blackboard.set_var(BrainBlackboard.DESTINATION_ORIGIN, destination)
	blackboard.set_var(BrainBlackboard.HAS_DESTINATION, true)
	blackboard.set_var(BrainBlackboard.DESTINATION_PATH, path)
	blackboard.set_var(BrainBlackboard.DESTINATION_PATH_ORIGIN, destination)
	blackboard.set_var(BrainBlackboard.DESTINATION_PATH_FAIL_TICKS, 0)
	return SUCCESS
