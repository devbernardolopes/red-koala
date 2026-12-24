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


## Flies through every point of [param waypoints] (parent-local space,
## in order) and frees itself on arrival at the last one. The total
## duration matches [method fly] for the whole route; each segment turns
## the visual to that segment's direction, so a reflected flight (which
## revisits cells in reverse) shows the reversal. Visual only, like
## [method fly]. [param waypoints] must contain at least two points.
func fly_along(waypoints: Array) -> void:
	if waypoints.size() < 2:
		return
	position = waypoints[0]
	var segment_lengths: Array[float] = []
	var total_length: float = 0.0
	for index: int in range(waypoints.size() - 1):
		var segment_length: float = (
				waypoints[index] as Vector2).distance_to(waypoints[index + 1])
		segment_lengths.append(segment_length)
		total_length += segment_length
	if total_length <= 0.0:
		return
	var total_distance: float = total_length / Helper.LENGTH
	var total_duration: float = clampf(total_distance * 0.05, 0.08, 0.4)
	var tween: Tween = create_tween()
	for index: int in range(segment_lengths.size()):
		var delta: Vector2 = (
				waypoints[index + 1] as Vector2) - (waypoints[index] as Vector2)
		if index > 0:
			tween.tween_callback(_face_along.bind(delta))
		else:
			_face_along(delta)
		var segment_duration: float = (
				total_duration * segment_lengths[index] / total_length)
		tween.tween_property(self, "position", waypoints[index + 1],
				segment_duration)
	tween.finished.connect(_on_flight_finished)


## Turns the visual to face along [param delta]; a zero delta (a repeated
## waypoint at a reflection joint) leaves the current facing unchanged.
func _face_along(delta: Vector2) -> void:
	if delta != Vector2.ZERO:
		rotation = delta.angle()


func _on_flight_finished() -> void:
	arrived.emit()
	queue_free()


func _update_color() -> void:
	if element:
		var _polygon: Polygon2D = Helper.find_control(self, "Polygon2D")
		if _polygon:
			_polygon.color = element.label_color
