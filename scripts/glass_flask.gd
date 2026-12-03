@tool
class_name GlassFlask
extends Item

const LIQUID_TRANSPARENCY: int = 204

@export var container_data: ItemData = null
## Flasks currently support only empty and full states.
@export_range(0, 100) var liquid_amount: int = 0:
	set(value):
		if value <= 0:
			if data:
				data = null
			liquid_amount = 0
		else:
			liquid_amount = 100 if data else 0
		_refresh_liquid_visual()
## The color of the liquid present in this flask.
@export var liquid_color: Color = Color.from_string("3380ffcc", Color.WHITE):
	set(v):
		liquid_color = v
		_refresh_liquid_visual()

@onready var liquid: Polygon2D = %Liquid


func _ready() -> void:
	super._ready()
	liquid_amount = 100 if data else 0
	_refresh_liquid_visual()


func _on_data_changed() -> void:
	liquid_amount = 100 if data else 0


func get_item_data() -> ItemData:
	return container_data


func get_display_name() -> String:
	if data and not data.name.is_empty():
		return data.name
	return super.get_display_name()


func is_same_stack_as(other: Item) -> bool:
	if not other is GlassFlask:
		return false
	if data != other.data:
		return false
	return super.is_same_stack_as(other)


## Replaces the liquid and keeps the exported amount in sync.
func set_liquid(liquid_data: ConsumableData) -> void:
	data = liquid_data


func _refresh_liquid_visual() -> void:
	if not liquid:
		return
	liquid.visible = liquid_amount > 0
	if not liquid.material:
		return
	if not liquid.material is ShaderMaterial:
		return
	var liquid_material: ShaderMaterial = (liquid.material as ShaderMaterial)
	liquid_material.set_shader_parameter("liquid_color", liquid_color)
