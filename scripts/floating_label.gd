class_name FloatingLabel
extends Node2D

@export_range(0.1, 10.0, 0.1) var duration: float = 1.5
@export_range(0.0, 128.0, 1.0) var rise_distance: float = 24.0

@onready var _label: Label = %Label


func present(text: String, label_color: Color) -> void:
	_label.text = text
	_label.add_theme_color_override("font_color", label_color)
	_animate()


func _animate() -> void:
	var starting_y: float = position.y
	var tween: Tween = create_tween()
	tween.set_parallel()
	tween.tween_property(self, "position:y", starting_y - rise_distance, duration)
	tween.tween_property(self, "modulate:a", 0.0, duration)
	await tween.finished
	queue_free()
