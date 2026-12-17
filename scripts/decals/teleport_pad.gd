@tool
class_name TeleportPad
extends Base

@export var active: bool = true:
	set(v):
		active = v
		toggle_light(v)
@export var destination: TeleportPad = null
@export var dispels: TileMapLayer = null


func _ready() -> void:
	super._ready()


## Whether using this pad would teleport an element: it is active and has a
## destination. An inactive or dangling pad is ordinary floor. Pads never
## trigger on their own: only an explicit use ([method
## EntityActions.use_teleport_pad]) teleports, so pathfinding treats pads as
## plain floor like any other decal.
func would_teleport() -> bool:
	return active and is_instance_valid(destination)


## Whether using this pad would actually arrive for [param element]: the
## pad would teleport, and the destination footprint is free for the element
## under its own move mode ([method Entity.get_move_mode] for entities,
## WALK otherwise). Walkable elements (items, decals, pads) never block;
## non-walkable ones (entities, crates, barriers) do. When no board can be
## resolved for the destination, only [method would_teleport] decides, as
## before this check existed.
func can_teleport(element: Node2D) -> bool:
	if not would_teleport() or not is_instance_valid(element):
		return false
	if not element is Base:
		return true
	var mover: Base = element as Base
	var resolved_board: Board = _destination_board(mover)
	if not resolved_board:
		return true
	var mode: Helper.MoveMode = Helper.MoveMode.WALK
	if mover is Entity:
		mode = (mover as Entity).get_move_mode()
	# The origin the board will register after the teleport: syncing from
	# the destination position derives exactly this tile for the mover's
	# footprint size, so multi-tile movers are checked where they land.
	var dest_origin: Vector2i = Board.world_to_origin(
			destination.position, mover.tile_size)
	return resolved_board.can_occupy(mover, dest_origin, mode)


## The board that decides destination occupancy: the destination pad's own
## level first (pads are same-level), then the mover's, then this pad's.
func _destination_board(mover: Base) -> Board:
	var destination_level: Level = Level.of(destination)
	if destination_level and destination_level.board:
		return destination_level.board
	var mover_level: Level = Level.of(mover)
	if mover_level and mover_level.board:
		return mover_level.board
	var own_level: Level = Level.of(self)
	if own_level and own_level.board:
		return own_level.board
	return null


## Teleports [param element] to the destination pad. Returns false and does
## nothing when this pad would not teleport or the destination is blocked;
## an entity refused that way is told with a BLOCKED label and a journal
## line, while crates and items simply stay put. Callers re-read the
## element's origin afterwards either way. Nothing calls this on arrival
## any more; the player-facing entry point is [method
## EntityActions.use_teleport_pad], which validates the actor first.
func teleport(element: Node2D) -> bool:
	if not element:
		return false
	if not would_teleport():
		return false
	if not can_teleport(element):
		if element is Entity:
			var entity: Entity = element as Entity
			entity.show_floating_label("BLOCKED")
			Journal.teleport_blocked(entity)
		return false
	element.position = destination.position
	if element == Journal.speaker:
		Journal.teleported()
	if destination.dispels:
		destination.dispels.visible = false
	AudioManager.play(Helper.LASER_LARGE_004)
	return true
