@tool
extends EntityActionTask

## Keep steps within [member radius] tiles of home when set.
@export var bounded: bool = false
@export_range(0, 64, 1) var radius: int = 3

## Takes a random legal step. Useful for idle creatures and for brains that
## should search an area instead of standing still.
##
## When [member bounded] is set, only steps landing within [member radius]
## Chebyshev tiles of home ([constant BrainBlackboard.HOME_ORIGIN]) are
## considered, so an idle creature drifts around its post instead of
## wandering off across the level. Unbounded keeps the original behaviour,
## which is what every pre-existing tree serialises.


func _generate_name() -> String:
	return "Wander step"


func _tick(_delta: float) -> Status:
	var entity: Entity = _entity()
	var board: Board = _board()
	var actions: EntityActions = _actions()
	if not entity or not board or not actions:
		return FAILURE
	if entity.is_paralyzed():
		return FAILURE
	var origin: Vector2i = board.get_origin(entity)
	var home: Vector2i = blackboard.get_var(
			BrainBlackboard.HOME_ORIGIN, origin, false)
	var directions: Array[Vector2i] = Board.NEIGHBOURS.duplicate()
	directions.shuffle()
	for direction: Vector2i in directions:
		if bounded:
			var landing: Vector2i = origin + direction
			var delta: Vector2i = landing - home
			if maxi(absi(delta.x), absi(delta.y)) > radius:
				continue
		if not board.can_step(entity, direction, entity.get_move_mode()):
			continue
		return SUCCESS if actions.move(entity, direction) else FAILURE
	return FAILURE
