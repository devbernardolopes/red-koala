class_name TerrainEffect
extends Resource

@export_flags("Walking", "Flying", "Phasing") var affects: int = 1
@export var on_enter: bool = true
@export var each_round: bool = true


func apply(_entity: Entity, _board: Board, _cell: Vector2i) -> void:
	pass


func is_harmful_to(_entity: Entity) -> bool:
	return false
