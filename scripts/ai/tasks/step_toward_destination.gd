@tool
extends EntityActionTask

## Takes one pathfinding step toward the blackboard destination
## ([constant BrainBlackboard.DESTINATION_ORIGIN]), the non-combat twin of
## [StepTowardTarget]. The path is cached like the pursuit path: reused
## while the destination is unchanged and its next step is legal, replanned
## on blockage, and put on a short cooldown when unreachable so a sealed
## goal does not repay a full-board search every turn. Arrival (within
## [member arrive_radius] Chebyshev tiles, so an occupied goal tile still
## counts as reached) clears the destination and fails, letting the parent
## pick the next goal in the same tick. Fails with no destination set.

## Ticks an unreachable destination stays on cooldown before a retry.
const FAIL_REPLAN_TICKS: int = 4

## Chebyshev tiles from the destination origin that count as arrived.
## 0 = must stand exactly on the destination tile; 1 also accepts an
## adjacent tile, for goals another occupant may be standing on.
@export_range(0, 3, 1) var arrive_radius: int = 0


func _generate_name() -> String:
	return "Step toward destination"


func _tick(_delta: float) -> Status:
	var entity: Entity = _entity()
	var board: Board = _board()
	var actions: EntityActions = _actions()
	if not entity or not board or not actions:
		return FAILURE
	if entity.is_paralyzed():
		return FAILURE
	if not blackboard.get_var(BrainBlackboard.HAS_DESTINATION, false, false):
		return FAILURE
	var destination: Vector2i = blackboard.get_var(
			BrainBlackboard.DESTINATION_ORIGIN, Vector2i.ZERO, false)
	var origin: Vector2i = board.get_origin(entity)
	var delta: Vector2i = destination - origin
	if maxi(absi(delta.x), absi(delta.y)) <= arrive_radius:
		_clear_destination()
		return FAILURE
	var mode: Helper.MoveMode = entity.get_move_mode()
	var path: Array = _reusable_cached_path(board, entity, origin, destination)
	if path.is_empty() and _failure_cooldown_active(destination):
		return FAILURE
	if path.is_empty():
		path = board.find_path(entity, destination, mode)
		_store_cached_path(path, destination)
		if path.is_empty():
			return FAILURE
	var next_tile: Vector2i = path[0]
	var direction: Vector2i = next_tile - origin
	if not actions.move(entity, direction):
		_clear_cached_path()
		return FAILURE
	path.pop_front()
	blackboard.set_var(BrainBlackboard.DESTINATION_PATH, path)
	return SUCCESS


## The cached remaining path when it still leads to [param destination]
## and its next tile is a legal neighbour step from [param origin].
func _reusable_cached_path(board: Board, entity: Entity, origin: Vector2i,
		destination: Vector2i) -> Array:
	var cached: Array = blackboard.get_var(
			BrainBlackboard.DESTINATION_PATH, [], false)
	if cached.is_empty():
		return []
	var planned: Vector2i = blackboard.get_var(
			BrainBlackboard.DESTINATION_PATH_ORIGIN, Vector2i.ZERO, false)
	if planned != destination:
		return []
	var next_tile: Vector2i = cached[0]
	var step: Vector2i = next_tile - origin
	if step == Vector2i.ZERO or absi(step.x) > 1 or absi(step.y) > 1:
		return []
	if not board.can_step(entity, step, entity.get_move_mode()):
		return []
	return cached


func _store_cached_path(path: Array, destination: Vector2i) -> void:
	if path.is_empty():
		_note_failed_plan(destination)
		return
	blackboard.set_var(BrainBlackboard.DESTINATION_PATH, path)
	blackboard.set_var(BrainBlackboard.DESTINATION_PATH_ORIGIN, destination)
	blackboard.set_var(BrainBlackboard.DESTINATION_PATH_FAIL_TICKS, 0)


func _note_failed_plan(destination: Vector2i) -> void:
	blackboard.set_var(BrainBlackboard.DESTINATION_PATH, [])
	blackboard.set_var(BrainBlackboard.DESTINATION_PATH_ORIGIN, destination)
	blackboard.set_var(BrainBlackboard.DESTINATION_PATH_FAIL_TICKS,
			FAIL_REPLAN_TICKS)


## Whether planning to [param destination] is still cooling down; spends
## one tick of the cooldown when asked. Only this branch owns the counter,
## so a tick never spends it twice.
func _failure_cooldown_active(destination: Vector2i) -> bool:
	var ticks: int = blackboard.get_var(
			BrainBlackboard.DESTINATION_PATH_FAIL_TICKS, 0, false)
	var failed_key: Vector2i = blackboard.get_var(
			BrainBlackboard.DESTINATION_PATH_ORIGIN, Vector2i.ZERO, false)
	if ticks <= 0 or failed_key != destination:
		return false
	blackboard.set_var(BrainBlackboard.DESTINATION_PATH_FAIL_TICKS, ticks - 1)
	return true


func _clear_cached_path() -> void:
	blackboard.set_var(BrainBlackboard.DESTINATION_PATH, [])
	blackboard.set_var(BrainBlackboard.DESTINATION_PATH_FAIL_TICKS, 0)


## Arrival consumes the destination. The path cache goes with it, so the
## next picker starts from a clean plan.
func _clear_destination() -> void:
	blackboard.set_var(BrainBlackboard.HAS_DESTINATION, false)
	_clear_cached_path()
