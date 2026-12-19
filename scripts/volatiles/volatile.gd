@tool
class_name Volatile
extends Base

## One live instance of a [VolatileData] on a board cell (fire, steam,
## acid). It never blocks movement, sight or projectiles, is not
## teleportable, pushable or selectable, and is hidden by fog exactly
## like ground items. Lifetime is driven by [VolatileSystem]: a
## non-perennial volatile starts with [member remaining_turns] rounds
## and is removed when they run out.

## Rounds left before expiry; 0 for perennial volatiles. Set by
## [VolatileSystem.spawn] (authored instances roll their data's
## duration in [_ready] when this was left at 0).
var remaining_turns: int = 0


func _ready() -> void:
	super._ready()
	walkable = true
	blocks_sight = false
	pushable = false
	collision_layer = 0
	collision_mask = 0
	monitoring = false
	monitorable = false
	_apply_layer_z()
	var volatile_data: VolatileData = get_volatile_data()
	if (remaining_turns <= 0 and volatile_data
			and not volatile_data.perennial):
		remaining_turns = volatile_data.roll_duration()


## The authored definition behind [member Base.data].
func get_volatile_data() -> VolatileData:
	return data as VolatileData


## Whether this volatile never expires.
func is_perennial() -> bool:
	var volatile_data: VolatileData = get_volatile_data()
	return volatile_data.perennial if volatile_data else false


## Pathfinding usually routes around a harmful volatile unless the
## mover cannot be harmed by any of its effects. Concealed volatiles
## are known only to non-playable movers (the board's own rule).
func is_avoided_by_pathing(mover: Entity) -> bool:
	if concealed or not is_instance_valid(mover):
		return false
	var volatile_data: VolatileData = get_volatile_data()
	if not volatile_data or not volatile_data.avoid_in_pathing:
		return false
	for effect: TerrainEffect in volatile_data.effects:
		if effect and effect.is_harmful_to(mover):
			return true
	return false


func _on_data_changed() -> void:
	_apply_layer_z()


## Draw order comes from the data's layer, never from child order
## inside the level's Volatiles container.
func _apply_layer_z() -> void:
	var volatile_data: VolatileData = get_volatile_data()
	if volatile_data:
		z_index = volatile_data.z_index_for_layer()


## Fog owns this element's visibility like ground items; concealment
## only suppresses its light here.
func _apply_concealment() -> void:
	_apply_concealment_light()
