@tool
class_name GlassFlask
extends Item

const LIQUID_TRANSPARENCY: int = 204

@export var container_data: ItemData = null
## The amount of liquid present in this flask where 0 is empty and 100 is full.
## This should update the sahder parameter [param liquid_level] such as 0% = 
## 0.35 and 100% = 0.7.
@export_range(0, 100) var liquid_amount: int = 100
## The color of the liquid present in this flask.
@export var liquid_color: Color = Color.from_string("3380ffcc", Color.WHITE):
	set(v):
		liquid_color = v
		_refresh_liquid_visual()

@onready var liquid: Polygon2D = %Liquid


func _ready() -> void:
	super._ready()
	_refresh_liquid_visual()


func _refresh_liquid_visual() -> void:
	if not liquid:
		return
	if not liquid.material:
		return
	if not liquid.material is ShaderMaterial:
		return
	var liquid_material: ShaderMaterial = (liquid.material as ShaderMaterial)
	liquid_material.set_shader_parameter("liquid_color", liquid_color)
	#liquid_material.set_shader_parameter("liquid_level", liquid_amount)
