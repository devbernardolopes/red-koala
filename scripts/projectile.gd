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


func _update_color() -> void:
	if element:
		var _polygon: Polygon2D = Helper.find_control(self, "Polygon2D")
		if _polygon:
			_polygon.color = element.label_color
