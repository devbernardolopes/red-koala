@tool
class_name Projectile
extends Base
## All visuals are drawn facing east (right).

@export var element: ResistanceData = null:
	set(v):
		element = v
		_update_color()


func _ready() -> void:
	super._ready()
	_update_color()


signal arrived


## Flies to [param to_world] in the parent's local space and frees itself on
## arrival. Visual only; callers commit the shot at cast time and resolve
## the hit when [signal arrived] fires.
func fly(from_world: Vector2, to_world: Vector2, direction: Vector2i) -> void:
	position = from_world
	rotation = Vector2(direction).angle()
	var distance: float = from_world.distance_to(to_world) / Helper.LENGTH
	var duration: float = clampf(distance * 0.05, 0.08, 0.4)
	var tween: Tween = create_tween()
	tween.tween_property(self, "position", to_world, duration)
	tween.finished.connect(_on_flight_finished)


func _on_flight_finished() -> void:
	arrived.emit()
	queue_free()


func _update_color() -> void:
	if element:
		var _polygon: Polygon2D = Helper.find_control(self, "Polygon2D")
		if _polygon:
			_polygon.color = element.label_color
