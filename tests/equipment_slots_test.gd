extends Node

var failures: PackedStringArray = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	var main_hand: AnatomyData = load(
			"res://resources/bodyparts/main_hand.tres")
	var offhand: AnatomyData = load(
			"res://resources/bodyparts/offhand.tres")
	var quiver: AnatomyData = load("res://resources/bodyparts/quiver.tres")
	var bow_data: WeaponData = load("res://resources/items/weapons/bow.tres")
	var arrow_data: WeaponData = load("res://resources/items/weapons/arrow.tres")
	var explosive_arrow_data: WeaponData = load(
			"res://resources/items/weapons/explosive_arrow.tres")
	var race: RaceData = RaceData.new()
	race.body = [main_hand, offhand, quiver]
	var entity_data: EntityData = EntityData.new()
	entity_data.race = race
	var entity: Entity = _make_entity(entity_data)
	add_child(entity)
	await get_tree().process_frame

	var bow: Item = _make_item(bow_data)
	var arrow_a: Item = _make_item(arrow_data)
	var arrow_b: Item = _make_item(arrow_data)
	var explosive_a: Item = _make_item(explosive_arrow_data)
	var explosive_b: Item = _make_item(explosive_arrow_data)
	entity.inventory = [bow, arrow_a, arrow_b, explosive_a, explosive_b]

	_expect(entity.equip(bow) == Entity.EquipResult.EQUIPPED,
			"Bow should equip into both hands.")
	_expect(bow.polygon.visible,
			"Slots that draw equipped items should keep their visuals visible.")
	_expect(not Ranged.can_use(entity),
			"Launcher should not fire while no ammo is equipped.")
	_expect(entity.equip(arrow_a) == Entity.EquipResult.EQUIPPED,
			"Equipping one arrow should equip the matching inventory row.")
	var quiver_items: Array[Item] = entity.get_equipped_items_in_slot(quiver)
	_expect(quiver_items.size() == 2,
			"Both identical arrows should equip in the multiple-item quiver.")
	quiver.holds_projectiles = false
	_expect(not Ranged.can_use(entity),
			"Equipped compatible ammo outside a projectile-holding slot is unusable.")
	quiver.holds_projectiles = true
	_expect(Ranged.can_use(entity),
			"Equipped compatible ammo in the quiver should enable the bow.")
	_expect(not arrow_a.polygon.visible and arrow_a.visible,
			"Quiver should hide the item visual without hiding its root.")

	var hud_scene: PackedScene = load("res://scenes/hud/hud.tscn")
	var hud: Hud = hud_scene.instantiate() as Hud
	add_child(hud)
	await get_tree().process_frame
	hud.set_inventory(entity.inventory, arrow_a, entity)
	var found_group: bool = false
	for row: Dictionary in hud.inventory_panel.get_rows():
		var row_items: Variant = row.get("items")
		if row_items is Array and (row_items as Array).has(arrow_a):
			found_group = (row_items as Array).size() == 2
			_expect(row.get("suffix") == "×2",
					"Equipped stack row should display its item count.")
			break
	_expect(found_group,
			"Identical equipped projectiles should share a HUD row.")
	_expect(hud.get_selected_inventory_item() == arrow_a,
			"Selecting an equipped stack row should return one representative.")

	_expect(entity.equip(hud.get_selected_inventory_item())
			== Entity.EquipResult.UNEQUIPPED,
			"Activating the equipped stack row should unequip one item.")
	_expect(entity.get_equipped_items_in_slot(quiver) == [arrow_b],
			"Unequipping one stack member should leave the other equipped.")
	_expect(arrow_a.polygon.visible,
			"Unequipped item visual should become visible again.")
	_expect(entity.equip(arrow_a) == Entity.EquipResult.EQUIPPED,
			"Equipping one matching item into an occupied slot should substitute.")
	_expect(entity.get_equipped_items_in_slot(quiver) == [arrow_a],
			"Substitution must equip only the inventory row, not displaced matches.")
	_expect(not arrow_b.is_equipped,
			"The prior slot item should return to inventory during substitution.")

	arrow_a.mystic_modifier = Helper.MysticModifier.CURSED
	_expect(entity.equip(explosive_a) == Entity.EquipResult.REFUSED_CURSED,
			"Cursed contents should prevent slot substitution.")
	_expect(entity.get_equipped_items_in_slot(quiver) == [arrow_a],
			"Refused substitution should not partially change the slot.")
	_expect(not explosive_a.is_equipped and not explosive_b.is_equipped,
			"Refused substitution should leave replacement items unequipped.")

	arrow_a.mystic_modifier = Helper.MysticModifier.NONE
	_expect(entity.equip(explosive_a) == Entity.EquipResult.EQUIPPED,
			"Substitution should equip the selected matching inventory row.")
	_expect(entity.get_equipped_items_in_slot(quiver) == [
			explosive_a, explosive_b],
			"Substitution should replace all slot contents with the full row.")
	_expect(not arrow_a.is_equipped,
			"Substituted projectiles should return to inventory unequipped.")
	_expect(not Ranged.can_use(entity),
			"Non-compatible equipped projectiles should not enable the bow.")

	await get_tree().process_frame
	await get_tree().process_frame
	hud.free()
	for item: Item in [bow, arrow_a, arrow_b, explosive_a, explosive_b]:
		if is_instance_valid(item):
			item.free()
	entity.free()
	if failures.is_empty():
		print("Equipment slot tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _make_entity(entity_data: EntityData) -> Entity:
	var entity: Entity = Entity.new()
	entity.data = entity_data
	var visual: Polygon2D = Polygon2D.new()
	visual.polygon = PackedVector2Array([
		Vector2(-8, -8), Vector2(8, -8), Vector2(8, 8), Vector2(-8, 8),
	])
	entity.add_child(visual)
	return entity


func _make_item(item_data: WeaponData) -> Item:
	var item: Item = Item.new()
	item.data = item_data
	var visual: Polygon2D = Polygon2D.new()
	visual.polygon = PackedVector2Array([
		Vector2(-4, -4), Vector2(4, -4), Vector2(4, 4), Vector2(-4, 4),
	])
	item.add_child(visual)
	return item


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)
