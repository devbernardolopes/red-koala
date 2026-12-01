class_name DamageEffect
extends TerrainEffect

@export var damage_type: ResistanceData = null
@export var dice_count: int = 1
@export var dice_sides: int = 6
@export var bonus: int = 0


func apply(entity: Entity, board: Board, cell: Vector2i) -> void:
	if not entity or not damage_type:
		return
	if not ((affects & entity.get_contact_flags()) != 0):
		return
	var amount: int = Dice.roll(dice_count, dice_sides, bonus)
	var dealt: int = entity.take_typed_damage(amount, damage_type.id, null)
	if damage_type.id == &"fire" and board:
		for element: Base in board.get_elements_at(cell):
			if element is Door and (element as Door).flammable:
				(element as Door).destroy_object()
	if dealt <= 0:
		return
	var terrain: TerrainData = board.get_terrain(cell)
	var terrain_name: String = terrain.name if terrain else "Hazard"
	Journal.terrain_damage(entity, terrain_name, dealt)


func is_harmful_to(entity: Entity) -> bool:
	if not entity or not damage_type:
		return false
	if (affects & entity.get_contact_flags()) == 0:
		return false
	return not entity.is_immune_to(damage_type.id)
