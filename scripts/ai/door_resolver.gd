class_name DoorResolver
extends RefCounted

## Shared door lookup and entry-side geometry for the routine door tasks.
##
## The routine door is authored by name: the brain carries
## [member BrainComponent.routine_door_name] and the level holds a [Door]
## node with that name. “Entry side” is the unit axis direction from the
## door toward wherever the agent first stood when the door tasks engaged
## (captured once onto the blackboard); “beyond” is the opposite side —
## through the door from the approach. Door tiles are assumed passages
## along one axis, which the approach position identifies.


## The routine door for [param entity], or null when the brain names none
## or the level holds no [Door] by that name.
static func resolve(entity: Entity) -> Door:
	if not is_instance_valid(entity):
		return null
	var brain: BrainComponent = entity.brain as BrainComponent
	if not brain or brain.routine_door_name.is_empty():
		return null
	var level: Level = Level.of(entity)
	if not level:
		return null
	return level.find_child(String(brain.routine_door_name), true, false) as Door


## The captured entry side (unit axis vector from door toward the first
## approach side), capturing it from the agent's current side when unset.
## Stored on the brain component, not the blackboard: door tasks run both
## at root scope and inside the door subtree, and subtree writes do not
## reach the parent scope.
static func entry_side(entity: Entity, board: Board, door: Door) -> Vector2i:
	var brain: BrainComponent = entity.brain as BrainComponent
	if not brain:
		return Vector2i.RIGHT
	if brain.door_entry_side != Vector2i.ZERO:
		return brain.door_entry_side
	var offset: Vector2i = board.get_origin(entity) - board.get_origin(door)
	var side: Vector2i = Vector2i.RIGHT
	if absi(offset.x) >= absi(offset.y):
		side = Vector2i(signi(offset.x) if offset.x != 0 else 1, 0)
	else:
		side = Vector2i(0, signi(offset.y) if offset.y != 0 else 1)
	brain.door_entry_side = side
	return side


## The origin [param tiles_beyond] tiles past the door on the far side
## from the entry side: 1 is the first tile through the door, 2 the next.
static func beyond_origin(board: Board, door: Door, side: Vector2i,
		tiles_beyond: int) -> Vector2i:
	return board.get_origin(door) - side * maxi(tiles_beyond, 1)


## Whether the agent is on the far side of the door from its entry side.
## Standing on the door tile itself counts as neither side.
static func is_beyond(entity: Entity, board: Board, door: Door) -> bool:
	var side: Vector2i = entry_side(entity, board, door)
	var relative: Vector2i = board.get_origin(entity) - board.get_origin(door)
	return relative.x * side.x + relative.y * side.y < 0
