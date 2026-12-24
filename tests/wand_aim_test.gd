extends Node

var failures: PackedStringArray = []
var _main_hand: AnatomyData = null
var _offhand: AnatomyData = null
var _quiver: AnatomyData = null
var _entity_data: EntityData = null
var _created_entities: Array[Entity] = []
var _created_items: Array[Item] = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_main_hand = load(
			"res://resources/bodyparts/shared/main_hand.tres") as AnatomyData
	_offhand = load(
			"res://resources/bodyparts/shared/offhand.tres") as AnatomyData
	_quiver = load(
			"res://resources/bodyparts/shared/quiver.tres") as AnatomyData
	var bow_data: WeaponData = load(
			"res://resources/items/weapons/bow.tres") as WeaponData
	var arrow_data: WeaponData = load(
			"res://resources/items/weapons/arrow.tres") as WeaponData
	var healing_data: WandData = load(
			"res://resources/items/wands/wand_of_healing.tres") as WandData
	var fireball_data: WandData = load(
			"res://resources/items/wands/wand_of_fireball.tres") as WandData
	_expect(_main_hand != null and _offhand != null and _quiver != null,
			"Body part data should load.")
	_expect(bow_data != null and arrow_data != null,
			"Bow and arrow data should load.")
	_expect(healing_data != null and fireball_data != null,
			"Wand data should load.")
	if (_main_hand and _offhand and _quiver and bow_data and arrow_data
			and healing_data and fireball_data):
		var race: RaceData = RaceData.new()
		race.body = BodyData.new()
		var anatomy: Array[AnatomyData] = [_main_hand, _offhand, _quiver]
		race.body.anatomy = anatomy
		_entity_data = EntityData.new()
		_entity_data.race = race
		_test_resolve_wand(bow_data, arrow_data, healing_data, fireball_data)
		_test_get_effect(healing_data)
		_test_zap_wand(healing_data, fireball_data)

	for entity: Entity in _created_entities:
		if is_instance_valid(entity):
			entity.free()
	for item: Item in _created_items:
		if is_instance_valid(item):
			item.free()
	if failures.is_empty():
		print("Wand aim tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _test_resolve_wand(bow_data: WeaponData, arrow_data: WeaponData,
		healing_data: WandData, fireball_data: WandData) -> void:
	var selected_entity: Entity = _make_entity("Selected")
	_equip(selected_entity, _main_hand, _make_item(bow_data))
	_equip(selected_entity, _quiver, _make_item(arrow_data))
	var selected_wand: Wand = _make_wand(fireball_data, 3)
	_equip(selected_entity, _offhand, selected_wand)
	selected_entity.current_inventory_item = selected_wand
	_expect(Ranged.can_use(selected_entity),
			"Bow and equipped arrow should enable the ranged loadout.")
	_expect(Wands.resolve_wand(selected_entity) == selected_wand,
			"A selected equipped wand should beat the ranged loadout.")
	_expect(Wands.can_use(selected_entity),
			"A selected equipped wand should be usable.")

	var loadout_entity: Entity = _make_entity("Loadout")
	var loadout_bow: Item = _make_item(bow_data)
	_equip(loadout_entity, _main_hand, loadout_bow)
	_equip(loadout_entity, _quiver, _make_item(arrow_data))
	_equip(loadout_entity, _offhand, _make_wand(healing_data, 3))
	loadout_entity.current_inventory_item = loadout_bow
	_expect(Ranged.can_use(loadout_entity),
			"Loadout setup should enable ranged use.")
	_expect(Wands.resolve_wand(loadout_entity) == null,
			"The ranged loadout should beat an unselected wand.")
	loadout_entity.current_inventory_item = null
	_expect(Wands.resolve_wand(loadout_entity) == null,
			"The ranged loadout should beat a wand when nothing is selected.")

	var charged_entity: Entity = _make_entity("Charged")
	var empty_wand: Wand = _make_wand(healing_data, 0)
	var charged_wand: Wand = _make_wand(fireball_data, 2)
	_equip(charged_entity, _main_hand, empty_wand)
	_equip(charged_entity, _offhand, charged_wand)
	var equipped_wands: Array[Wand] = Wands.get_equipped_wands(charged_entity)
	_expect(equipped_wands.size() == 2
			and equipped_wands[0] == empty_wand
			and equipped_wands[1] == charged_wand,
			"Equipped wands should follow body order.")
	_expect(Wands.resolve_wand(charged_entity) == charged_wand,
			"A wand with charges should beat an empty wand.")

	var both_charged_entity: Entity = _make_entity("BothCharged")
	var first_charged: Wand = _make_wand(fireball_data, 1)
	_equip(both_charged_entity, _main_hand, first_charged)
	_equip(both_charged_entity, _offhand, _make_wand(healing_data, 1))
	_expect(Wands.resolve_wand(both_charged_entity) == first_charged,
			"The first charged wand should be resolved.")

	var empty_only_entity: Entity = _make_entity("EmptyOnly")
	var only_empty_wand: Wand = _make_wand(healing_data, 0)
	_equip(empty_only_entity, _main_hand, only_empty_wand)
	_expect(Wands.resolve_wand(empty_only_entity) == only_empty_wand,
			"An empty wand should be resolved when it is the only one.")
	_expect(Wands.can_use(empty_only_entity),
			"An empty wand should still be usable.")

	var bare_entity: Entity = _make_entity("Bare")
	_expect(Wands.resolve_wand(bare_entity) == null,
			"An entity with no wand or loadout should resolve no wand.")
	_expect(not Wands.can_use(bare_entity),
			"An entity with no wand or loadout should not be usable.")

	var unselected_entity: Entity = _make_entity("NotEquipped")
	unselected_entity.current_inventory_item = _make_wand(healing_data, 3)
	_expect(Wands.resolve_wand(unselected_entity) == null,
			"A wand that is only selected should not resolve.")

	var big_entity: Entity = _make_entity("Big")
	_equip(big_entity, _main_hand, _make_wand(healing_data, 3))
	big_entity.tile_size = 2
	_expect(Wands.get_equipped_wands(big_entity).is_empty(),
			"A multi-tile entity should have no equipped wands.")
	_expect(Wands.resolve_wand(big_entity) == null,
			"A multi-tile entity should resolve no wand.")
	_expect(Wands.get_equipped_wands(null).is_empty(),
			"An invalid entity should have no equipped wands.")
	_expect(Wands.resolve_wand(null) == null,
			"An invalid entity should resolve no wand.")


func _test_get_effect(healing_data: WandData) -> void:
	var wand: Wand = _make_wand(healing_data, 3)
	var effect: MysticEffectData = Wands.get_effect(wand)
	_expect(effect != null and effect.dice == 2 and effect.sides == 4,
			"A neutral healing wand should use the neutral effect.")
	wand.mystic_modifier = Helper.MysticModifier.BLESSED
	effect = Wands.get_effect(wand)
	_expect(effect != null and effect.dice == 3 and effect.sides == 6,
			"A blessed healing wand should use the blessed effect.")
	var plain_wand: Wand = Wand.new()
	_created_items.append(plain_wand)
	plain_wand.data = ItemData.new()
	_expect(Wands.get_effect(plain_wand) == null,
			"A wand without WandData should have no effect.")
	_expect(Wands.get_effect(null) == null,
			"An invalid wand should have no effect.")


func _test_zap_wand(healing_data: WandData, fireball_data: WandData) -> void:
	var board: Board = Board.new()
	var actions: EntityActions = EntityActions.new()
	add_child(board)
	add_child(actions)
	var entity: Entity = _make_entity("Aria")
	var empty_wand: Wand = _make_wand(healing_data, 0)
	var charged_wand: Wand = _make_wand(fireball_data, 2)
	_equip(entity, _main_hand, empty_wand)
	_equip(entity, _offhand, charged_wand)
	board.register(entity)

	var unequipped_wand: Wand = _make_wand(fireball_data, 1)
	_begin_action(actions, entity, board)
	_expect(not actions.zap_wand(entity, unequipped_wand, Vector2i.RIGHT),
			"Zapping a wand that is not equipped should fail.")
	_expect(not actions.has_acted(),
			"A refused zap should not spend the turn.")
	_expect(not unequipped_wand.has_been_used,
			"A refused zap should not mark the wand used.")

	_begin_action(actions, entity, board)
	Journal.clear()
	_expect(actions.zap_wand(entity, empty_wand, Vector2i.RIGHT),
			"Zapping an empty wand should succeed as an action.")
	_expect(actions.has_acted(),
			"Zapping an empty wand should spend the turn.")
	_expect(actions.last_cost == TurnManager.ACTION_COST,
			"Zapping an empty wand should cost one action.")
	_expect(empty_wand.has_been_used,
			"Zapping an empty wand should mark it used.")
	_expect(empty_wand.get_charges() == 0,
			"Zapping an empty wand should keep zero charges.")
	_expect(empty_wand.get_panel_name().ends_with("(0)"),
			"Zapping an empty wand should reveal \"(0)\" in the panel name.")
	_expect(Journal.entries.has(
			"Aria zapped the Wand of Healing, but it has no charges left."),
			"Zapping an empty wand should journal the empty wand.")

	_begin_action(actions, entity, board)
	Journal.clear()
	# The Wand of Fireball is an AREA effect now: it zaps by centre, not
	# direction (zap_wand_at). Centre on the wielder's own tile.
	_expect(actions.zap_wand_at(entity, charged_wand, board.get_origin(entity)),
			"A charged area wand should zap successfully at a centre.")
	_expect(actions.has_acted(),
			"A charged zap should spend the turn.")
	_expect(charged_wand.get_charges() == 1 and charged_wand.has_been_used,
			"A charged zap should consume one charge.")

	actions.free()
	board.free()


func _begin_action(actions: EntityActions, actor: Entity, board: Board) -> void:
	actions.begin_turn(actor)
	actions.board = board


func _make_entity(entity_display_name: String) -> Entity:
	var entity: Entity = Entity.new()
	entity.data = _entity_data
	entity.display_name = entity_display_name
	_created_entities.append(entity)
	return entity


func _make_item(item_data: ItemData) -> Item:
	var item: Item = Item.new()
	item.data = item_data
	_created_items.append(item)
	return item


func _make_wand(wand_data: WandData, initial_charges: int) -> Wand:
	var wand: Wand = Wand.new()
	wand.data = wand_data
	wand.charges = initial_charges
	_created_items.append(wand)
	return wand


func _equip(entity: Entity, part: AnatomyData, item: Item) -> void:
	var slot_items: Array = entity.equipment.get(part, [])
	slot_items.append(item)
	entity.equipment[part] = slot_items
	item.is_equipped = true


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
