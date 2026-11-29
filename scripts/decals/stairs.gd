@tool
class_name Stairs
extends Base

@export var direction: Helper.StairsDirection = Helper.StairsDirection.DOWN
@export var stairs_id: StringName = &""
@export var target_level: LevelData = null
@export var target_stairs_id: StringName = &""


func _ready() -> void:
	super._ready()
