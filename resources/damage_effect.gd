class_name DamageEffect
extends TerrainEffect

@export var damage_type: ResistanceData = null
@export var dice_count: int = 1
@export var dice_sides: int = 6
@export var bonus: int = 0


func apply(entity: Entity, board: Board, cell: Vector2i) -> void:
	apply_reporting(entity, board, cell, true)


## Applies the damage and returns the amount actually dealt. With
## [param report] false no journal line is written; the caller (see
## [VolatileSystem]) aggregates several instances into one line.
func apply_reporting(entity: Entity, board: Board, cell: Vector2i,
		report: bool) -> int:
	if not entity or not damage_type:
		return 0
	if not can_affect(entity):
		return 0
	var amount: int = Dice.roll(dice_count, dice_sides, bonus)
	var dealt: int = entity.take_typed_damage(amount, damage_type.id, null)
	if board:
		for element: Base in board.get_elements_at(cell):
			if (is_instance_valid(element) and element.is_breakable()
					and not (element is Entity)):
				element.damage_object_typed(amount, damage_type.id, null)
	if dealt <= 0 or not report:
		return dealt
	Journal.terrain_damage(entity, journal_source_name(board, cell), dealt)
	return dealt


## The name damage from this effect is journalled under: the authored
## [member TerrainEffect.source_name] when set, otherwise the terrain
## at [param cell], otherwise "Hazard".
func journal_source_name(board: Board, cell: Vector2i) -> String:
	if not source_name.is_empty():
		return source_name
	var terrain: TerrainData = board.get_terrain(cell) if board else null
	return terrain.name if terrain else "Hazard"


func is_harmful_to(entity: Entity) -> bool:
	if not entity or not damage_type:
		return false
	if not can_affect(entity):
		return false
	return not entity.is_immune_to(damage_type.id)
