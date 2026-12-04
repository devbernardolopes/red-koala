@tool
class_name ResistanceParticles
extends CPUParticles2D


func _ready() -> void:
	emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	emission_rect_extents = Vector2(6.0, 1.0)
	gravity = Vector2(0.0, -32.0)
