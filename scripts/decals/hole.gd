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

func _ready() -> void:
	super._ready()
	walkable = true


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
