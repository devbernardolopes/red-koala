class_name TerrainEffect
extends Resource

## Any listed property prevents this effect from affecting the entity.
@export var contact_immunity_properties: Array[PropertyData] = []
@export var on_enter: bool = true
@export var each_round: bool = true
## Name used in damage journal lines ("... took N damage from X").
## Empty falls back to the terrain's name at the cell, or "Hazard".
## Volatile effects set this so floor tiles are never blamed.
@export var source_name: String = ""


func apply(_entity: Entity, _board: Board, _cell: Vector2i) -> void:
	pass


func can_affect(entity: Entity) -> bool:
	if not entity:
		return false
	for property: PropertyData in contact_immunity_properties:
		if property and entity.has_property_id(property.id):
			return false
	return true


func is_blocked_by_property_ids(property_ids: Array[StringName]) -> bool:
	for property: PropertyData in contact_immunity_properties:
		if property and property_ids.has(property.id):
			return true
	return false


func is_harmful_to(_entity: Entity) -> bool:
	return false
