class_name Wands
extends RefCounted


static func get_equipped_wands(entity: Entity) -> Array[Wand]:
	var result: Array[Wand] = []
	if not is_instance_valid(entity) or entity.tile_size != 1:
		return result
	if not (entity.data is EntityData):
		return result
	var race: RaceData = (entity.data as EntityData).race
	if not race:
		return result
	var body: BodyData = entity.get_body()
	if not body:
		return result
	for part: AnatomyData in body.anatomy:
		for equipped: Item in entity.get_equipped_items_in_slot(part):
			if equipped is Wand and not result.has(equipped as Wand):
				result.append(equipped as Wand)
	return result


static func resolve_wand(entity: Entity) -> Wand:
	if not is_instance_valid(entity):
		return null
	var equipped_wands: Array[Wand] = get_equipped_wands(entity)
	if equipped_wands.is_empty():
		return null
	var selected: Item = entity.current_inventory_item
	if (is_instance_valid(selected) and selected is Wand
			and equipped_wands.has(selected as Wand)):
		return selected as Wand
	if Ranged.can_use(entity):
		return null
	for wand: Wand in equipped_wands:
		if wand.has_charges():
			return wand
	return equipped_wands[0]


static func get_effect(wand: Wand) -> MysticEffectData:
	if not is_instance_valid(wand) or not (wand.data is WandData):
		return null
	return (wand.data as WandData).get_effect_for(wand.mystic_modifier)


static func can_use(entity: Entity) -> bool:
	return resolve_wand(entity) != null
