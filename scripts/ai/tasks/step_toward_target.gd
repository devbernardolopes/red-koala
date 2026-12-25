@tool
extends EntityActionTask

## Takes one pathfinding step toward the target, or toward the tile it was last
## seen on.
##
## The A* path is cached on the blackboard and reused across ticks: a fresh
## search runs only when the cached path is exhausted, its next step is no
## longer legal (a door, crate or moving entity now blocks it), or a pursued
## target has drifted more than [constant MAX_TARGET_DRIFT] tiles from where
## the path was planned. Recomputing A* every tick cost tens of milliseconds
## per chasing actor (measured ~87ms worst-case in the spider pen), which at
## dozens of chasers made every player step hitch. Reuse is still safe: the
## next-step legality check runs every tick, exactly as a fresh plan's first
## step would have to, and any blockage falls back to replanning here.

## How far (Chebyshev tiles) a pursued target may move from its planned
## origin before the cached path is replanned. A fleeing or strafing target
## is re-aimed within a few steps; a target moving one tile per round (the
## usual player) reuses the path for several steps between replans.
const MAX_TARGET_DRIFT: int = 3
## Ticks a proved-unreachable goal stays on failed-plan cooldown (see
## [constant BrainBlackboard.TARGET_PATH_FAIL_TICKS]). Reachability is
## retried after this many of the actor's own turns, so a gap that opens
## (a blocker dies or moves away) is picked up within a few rounds.
const FAIL_REPLAN_TICKS: int = 4


func _generate_name() -> String:
	return "Step toward target"


func _tick(_delta: float) -> Status:
	var entity: Entity = _entity()
	var board: Board = _board()
	var actions: EntityActions = _actions()
	if not entity or not board or not actions:
		return FAILURE
	if entity.is_paralyzed():
		return FAILURE
	var origin: Vector2i = board.get_origin(entity)
	var mode: Helper.MoveMode = entity.get_move_mode()
	var target: Entity = blackboard.get_var(BrainBlackboard.TARGET, null, false) as Entity
	var path: Array = []
	if is_instance_valid(target) and target != entity:
		if board.can_reach_adjacent_attack(entity, target):
			_clear_cached_path()
			return FAILURE
		var target_origin: Vector2i = board.get_origin(target)
		path = _reusable_cached_path(entity, board, origin, mode,
				target_origin, target)
		if path.is_empty() and _failure_cooldown_active(target_origin, true):
			return FAILURE
		if path.is_empty():
			path = board.find_path_to_adjacent(entity, target, mode)
			_store_cached_path(path, target_origin, target)
		if not path.is_empty():
			return _step_along(entity, board, origin, path, mode)
	if not blackboard.get_var(
			BrainBlackboard.HAS_LAST_KNOWN_TARGET_POS, false, false):
		return FAILURE
	var last_known: Vector2i = blackboard.get_var(
			BrainBlackboard.LAST_KNOWN_TARGET_POS, Vector2i.ZERO, false)
	if origin == last_known:
		# Searched the last known position and found nothing.
		_clear_last_known()
		_clear_cached_path()
		return FAILURE
	path = _reusable_cached_path(entity, board, origin, mode, last_known, null)
	if path.is_empty() and _failure_cooldown_active(last_known, true):
		return FAILURE
	if path.is_empty():
		path = board.find_path(entity, last_known, mode)
		_store_cached_path(path, last_known, null)
		if path.is_empty():
			# The last known tile is unreachable, so there is nothing to
			# search. The failure stays on cooldown under its tile key:
			# the pursuit branch above checks the same key first, so a
			# chaser whose goal both failed this tick does not repay a
			# second full search for the same unreachable area.
			_clear_last_known()
			_note_failed_plan(last_known)
			return FAILURE
	return _step_along(entity, board, origin, path, mode)


## The cached remaining path when it is still worth following: planned for
## the same target (or the same last-known tile, whose key drift check is
## exact because the drift allowance passes through a zero-tolerance key),
## its next tile is a legal neighbour step from the actor's current origin,
## and a pursued target has not drifted too far. Empty means "replan".
func _reusable_cached_path(entity: Entity, board: Board, origin: Vector2i,
		mode: Helper.MoveMode, destination_key: Vector2i,
		planned_target: Entity) -> Array:
	var cached: Array = blackboard.get_var(BrainBlackboard.TARGET_PATH, [], false)
	if cached.is_empty():
		return []
	var cached_target: Entity = blackboard.get_var(
			BrainBlackboard.TARGET_PATH_TARGET, null, false) as Entity
	if cached_target != planned_target:
		return []
	var planned_origin: Vector2i = blackboard.get_var(
			BrainBlackboard.TARGET_PATH_ORIGIN, Vector2i.ZERO, false)
	# A last-known search has no entity to drift: its key is the tile itself,
	# so only an exact match may reuse (drift allowance applies only when
	# pursuing a live target, where destination_key tracks its origin).
	if planned_target == null:
		if destination_key != planned_origin:
			return []
	elif (absi(destination_key.x - planned_origin.x) > MAX_TARGET_DRIFT
			or absi(destination_key.y - planned_origin.y) > MAX_TARGET_DRIFT):
		return []
	var next_tile: Vector2i = cached[0]
	var step: Vector2i = next_tile - origin
	if step == Vector2i.ZERO or absi(step.x) > 1 or absi(step.y) > 1:
		return []
	if not board.can_step(entity, step, mode):
		return []
	return cached


## Takes the first step of [param path] and keeps the remainder cached for
## the next tick. A failed move (a push that cannot land, an interaction
## prompt) clears the cache so the next tick replans from the new reality.
func _step_along(entity: Entity, _board_old: Board, origin: Vector2i,
		path: Array, _mode: Helper.MoveMode) -> Status:
	var actions: EntityActions = _actions()
	var next_tile: Vector2i = path[0]
	var direction: Vector2i = next_tile - origin
	if not actions.move(entity, direction):
		_clear_cached_path()
		return FAILURE
	path.pop_front()
	blackboard.set_var(BrainBlackboard.TARGET_PATH, path)
	return SUCCESS


func _store_cached_path(path: Array, key: Vector2i,
		planned_target: Entity) -> void:
	if path.is_empty():
		_note_failed_plan(key)
		return
	blackboard.set_var(BrainBlackboard.TARGET_PATH, path)
	blackboard.set_var(BrainBlackboard.TARGET_PATH_ORIGIN, key)
	blackboard.set_var(BrainBlackboard.TARGET_PATH_TARGET, planned_target)
	blackboard.set_var(BrainBlackboard.TARGET_PATH_FAIL_TICKS, 0)


## Records that no path to [param key] existed, starting its cooldown. The
## key is the goal tile area, shared by both branches, so whichever branch
## failed first suppresses the other's identical search this tick.
func _note_failed_plan(key: Vector2i) -> void:
	blackboard.set_var(BrainBlackboard.TARGET_PATH, [])
	blackboard.set_var(BrainBlackboard.TARGET_PATH_ORIGIN, key)
	blackboard.set_var(BrainBlackboard.TARGET_PATH_TARGET, null)
	blackboard.set_var(BrainBlackboard.TARGET_PATH_FAIL_TICKS, FAIL_REPLAN_TICKS)


## Whether a failed plan near [param key] is still cooling down. The
## caller that owns this tick's branch passes [param decrement] to spend
## one tick of it; the fallthrough branch only peeks, so a tick can never
## spend the same cooldown twice.
func _failure_cooldown_active(key: Vector2i, decrement: bool) -> bool:
	var ticks: int = blackboard.get_var(
			BrainBlackboard.TARGET_PATH_FAIL_TICKS, 0, false)
	if ticks <= 0:
		return false
	var failed_key: Vector2i = blackboard.get_var(
			BrainBlackboard.TARGET_PATH_ORIGIN, Vector2i.ZERO, false)
	if (absi(key.x - failed_key.x) > MAX_TARGET_DRIFT
			or absi(key.y - failed_key.y) > MAX_TARGET_DRIFT):
		return false
	if decrement:
		blackboard.set_var(BrainBlackboard.TARGET_PATH_FAIL_TICKS, ticks - 1)
	return true


func _clear_cached_path() -> void:
	blackboard.set_var(BrainBlackboard.TARGET_PATH, [])
	blackboard.set_var(BrainBlackboard.TARGET_PATH_TARGET, null)
	blackboard.set_var(BrainBlackboard.TARGET_PATH_FAIL_TICKS, 0)


func _clear_last_known() -> void:
	blackboard.set_var(BrainBlackboard.HAS_LAST_KNOWN_TARGET_POS, false)
