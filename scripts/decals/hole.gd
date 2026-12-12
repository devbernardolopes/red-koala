@tool
class_name Hole
extends Base

## A hole in the floor. It never blocks its tile: small enough ground-bound
## entities that arrive on it fall in and are trapped until they climb out;
## larger entities stride across (revealing it if it was concealed). A
## filled hole (see later phases) is harmless ground. `deep_hole.tscn` is
## only a visual variant of this hole.

signal filled_changed

## Dice check total needed to climb out and move in the same action.
@export var escape_dc: int = 10
## Reserved for fall damage in a later phase; currently unused.
@export var fall_damage: int = 0
## Whether this hole has been filled in (for example by a crate). Filled
## holes never trap and never block.
@export var filled: bool = false:
	set(v):
		if v == filled:
			return
		filled = v
		filled_changed.emit()
		_apply_filled_visual()
		if filled:
			_release_trapped_entities()

func _ready() -> void:
	super._ready()
	walkable = true
	_apply_filled_visual()


## Pathfinding routes around a known hole that would trap the mover.
## Concealed holes are avoided only for non-playable movers by the board's
## own rule; flyers, levitators and oversized movers cross freely.
func is_avoided_by_pathing(mover: Entity) -> bool:
	return not concealed and would_trap(mover)


## Shows the filled look: the "Filled" visual state when the scene carries
## one, otherwise a flat darker tint over the hole polygon.
func _apply_filled_visual() -> void:
	if _visual_state_nodes.has(&"Filled"):
		if filled:
			set_visual_state(&"Filled")
		return
	if is_instance_valid(polygon):
		polygon.modulate = Color(0.5, 0.45, 0.4) if filled else Color.WHITE


## Frees any entity still trapped here once the hole is filled solid under
## it. Entities are found through the board index under this footprint.
func _release_trapped_entities() -> void:
	var level: Level = Level.of(self)
	if not level or not level.board:
		return
	for cell: Vector2i in Board.footprint_cells(
			level.board.get_origin(self), tile_size):
		for element: Base in level.board.get_elements_at(cell):
			if element is Entity and (element as Entity).trapped_in == self:
				release(element as Entity)


## Whether [param entity] would fall into this hole: it is unfilled, the
## entity fits through it, and it is neither flying nor levitating.
## Phasing alone does not save an entity.
func would_trap(entity: Entity) -> bool:
	if not is_instance_valid(entity) or entity.is_dead or filled:
		return false
	if entity.tile_size > tile_size:
		return false
	return not entity.is_flying and not entity.is_levitating


## Drops [param entity] into this hole: reveals the hole, traps the entity,
## and makes its next action pass automatically. Already trapped here is a
## no-op, so arrival checks can run freely.
func trap(entity: Entity) -> void:
	if not is_instance_valid(entity) or entity.trapped_in == self:
		return
	if entity.trapped_in:
		entity.trapped_in.release(entity)
	reveal()
	entity.trapped_in = self
	entity.trapped_skip_actions = 1
	Journal.fell_in_hole(entity, self)


## Frees [param entity] from this hole (climbed out, took flight, died, or
## changed level). The entity stays on its tile, hovering if it can fly.
func release(entity: Entity) -> void:
	if is_instance_valid(entity) and entity.trapped_in == self:
		entity.trapped_in = null
		entity.trapped_skip_actions = 0
