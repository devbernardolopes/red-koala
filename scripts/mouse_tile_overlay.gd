class_name MouseTileOverlay
extends Node2D

var tile_size: float = Helper.LENGTH
@export var overlay_color: Color = Color(0.9, 0.9, 0.9, 0.8)


func _draw() -> void:
	var half_size: float = tile_size * 0.5
	draw_rect(
			Rect2(Vector2(-half_size, -half_size), Vector2.ONE * tile_size),
			overlay_color, false, 2.0)
