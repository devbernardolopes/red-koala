@tool
class_name WoodenChest
extends Base

var _is_broken: bool = false


func _ready() -> void:
	super._ready()


## Whether this chest has been smashed open and stays as debris.
func is_broken() -> bool:
	return _is_broken


func _on_object_destroyed(source: Entity = null) -> void:
	if _is_broken:
		return
	Journal.object_broken(self, source)
	destroy_object()
	if lock_data and lock_data.trap:
		detonate_trap(source)


## Destroying a chest spills its contents and leaves the broken chest in
## place (walkable debris) instead of freeing it. Idempotent, so a trap
## that destroys its owner cannot drop the contents twice.
func destroy_object() -> void:
	if _is_broken:
		return
	_is_broken = true
	_spawn_drops()
	walkable = true
	set_visual_state(&"Broken")
