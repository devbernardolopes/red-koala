@tool
extends EntityActionTask

## Makes the tile [member tiles_beyond] past the routine door (on the far
## side from the recorded entry side) the blackboard destination,
## path-seeded. With the default 1 the agent walks through the doorway;
## 2+ targets a spot just inside. Fails when already there, when no door
## resolves, or when no path reaches it (e.g. the door is still closed —
## the interact branch ahead of this picker in a door subtree also guards
## that ordering). Free: spends no action.


@export_range(1, 8, 1) var tiles_beyond: int = 1


func _generate_name() -> String:
	return "Pick beyond-door destination"


func _tick(_delta: float) -> Status:
	var entity: Entity = _entity()
	var board: Board = _board()
	if not entity or not board or entity.is_dead:
		return FAILURE
	var door: Door = DoorResolver.resolve(entity)
	if not door:
		return FAILURE
	var side: Vector2i = DoorResolver.entry_side(entity, board, door)
	var destination: Vector2i = DoorResolver.beyond_origin(
			board, door, side, tiles_beyond)
	if board.get_origin(entity) == destination:
		return FAILURE
	var path: Array[Vector2i] = board.find_path(
			entity, destination, entity.get_move_mode())
	if path.is_empty():
		return FAILURE
	blackboard.set_var(BrainBlackboard.DESTINATION_ORIGIN, destination)
	blackboard.set_var(BrainBlackboard.HAS_DESTINATION, true)
	blackboard.set_var(BrainBlackboard.DESTINATION_PATH, path)
	blackboard.set_var(BrainBlackboard.DESTINATION_PATH_ORIGIN, destination)
	blackboard.set_var(BrainBlackboard.DESTINATION_PATH_FAIL_TICKS, 0)
	return SUCCESS
