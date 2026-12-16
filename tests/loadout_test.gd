extends Node

## Authored entity loadouts: per-copy overrides, identified defaults,
## selected equipment slots, stack quantities, the legacy scene-inventory
## path through level loading, and Neela's starting kit in level_01
## (expectations derived from the authored entries, not hardcoded).

var failures: PackedStringArray = []

var _front_torso: AnatomyData = null
var _main_hand: AnatomyData = null
var _offhand: AnatomyData = null
var _purse: AnatomyData = null
var _fire: ResistanceData = null
var _healing_data: ConsumableData = null
var _ax_scene: PackedScene = null
var _ring_mail_scene: PackedScene = null
var _sword_scene: PackedScene = null
var _gold_scene: PackedScene = null
var _flask_scene: PackedScene = null


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_front_torso = load(
			"res://resources/bodyparts/flesh/front_torso.tres") as AnatomyData
	_main_hand = load(
			"res://resources/bodyparts/shared/main_hand.tres") as AnatomyData
	_offhand = load(
			"res://resources/bodyparts/shared/offhand.tres") as AnatomyData
	_purse = load(
			"res://resources/bodyparts/shared/purse.tres") as AnatomyData
	_fire = load(
			"res://resources/resistances/fire.tres") as ResistanceData
	_healing_data = load(
			"res://resources/items/potions/potion_of_healing.tres"
			) as ConsumableData
	_ax_scene = load("res://scenes/items/weapons/ax.tscn") as PackedScene
	_ring_mail_scene = load(
			"res://scenes/items/armors/ring_mail.tscn") as PackedScene
	_sword_scene = load(
			"res://scenes/items/weapons/two_handed_sword.tscn") as PackedScene
	_gold_scene = load(
			"res://scenes/items/currencies/gold_piece.tscn") as PackedScene
	_flask_scene = load(
			"res://scenes/items/tools/glass_flask.tscn") as PackedScene
	_expect(_front_torso != null and _main_hand != null
			and _offhand != null and _purse != null and _fire != null
			and _healing_data != null and _ax_scene != null
			and _ring_mail_scene != null and _sword_scene != null
			and _gold_scene != null and _flask_scene != null,
			"Loadout test content should load.")
	if (_front_torso and _main_hand and _offhand and _purse and _fire
			and _healing_data and _ax_scene and _ring_mail_scene
			and _sword_scene and _gold_scene and _flask_scene):
		await _test_materialize_overrides()
		await _test_level01_player_kit()

	if failures.is_empty():
		print("Loadout tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _test_materialize_overrides() -> void:
	var entity: Entity = _make_entity()
	add_child(entity)
	await get_tree().process_frame

	var ax_entry: LoadoutEntry = _make_entry(_ax_scene)
	ax_entry.mystic_modifier = Helper.MysticModifier.CURSED
	ax_entry.enchantment_level = 2
	ax_entry.damage_element_override = _fire
	ax_entry.equipped = true
	ax_entry.slots = [_main_hand]

	var sword_entry: LoadoutEntry = _make_entry(_sword_scene)
	sword_entry.identified = true

	var gold_entry: LoadoutEntry = _make_entry(_gold_scene)
	gold_entry.quantity = 3
	gold_entry.equipped = true
	gold_entry.slots = [_purse]

	var potion_entry: LoadoutEntry = _make_entry(_flask_scene)
	potion_entry.item_data = _healing_data
	potion_entry.quantity = 2
	potion_entry.mystic_modifier = Helper.MysticModifier.BLESSED

	var mail_entry: LoadoutEntry = _make_entry(_ring_mail_scene)
	mail_entry.equipped = true
	mail_entry.slots = [_front_torso]

	entity.loadout = [ax_entry, sword_entry, gold_entry, potion_entry,
		mail_entry]
	var created: Array[Item] = entity.materialize_loadout()

	_expect(created.size() == 8 and entity.inventory.size() == 8,
			"Materializing should instantiate every copy into inventory.")

	var ax_items: Array[Item] = _items_with_data_id(entity, &"ax")
	_expect(ax_items.size() == 1 and ax_items[0].is_equipped
			and entity.get_equipped_items_in_slot(_main_hand).has(ax_items[0]),
			"The equipped ax should land in its selected main-hand slot.")
	_expect(ax_items.size() == 1 and ax_items[0].enchantment_level == 2
			and ax_items[0].damage_element_override == _fire
			and ax_items[0].mystic_modifier == Helper.MysticModifier.CURSED,
			"Entry overrides should be written onto the instance.")
	_expect(ax_items.size() == 1 and ax_items[0].mystic_known,
			"An equipped item should be revealed even when not identified.")

	var sword_items: Array[Item] = _items_with_data_id(
			entity, &"two_handed_sword")
	_expect(sword_items.size() == 1 and not sword_items[0].is_equipped,
			"A non-equipped entry should stay carried.")
	_expect(sword_items.size() == 1 and sword_items[0].mystic_known,
			"An identified carried item should start revealed.")

	var gold_items: Array[Item] = _items_with_data_id(entity, &"gold_piece")
	_expect(gold_items.size() == 3
			and entity.get_equipped_items_in_slot(_purse).size() == 3,
			"Equipped gold copies should all equip into the purse.")
	_expect(gold_items.all(func(gold_item: Item) -> bool:
			return gold_item.is_equipped and gold_item.mystic_known),
			"Every equipped gold copy should be equipped and revealed.")

	var potions: Array[Item] = []
	for item: Item in entity.inventory:
		if item is GlassFlask:
			potions.append(item)
	_expect(potions.size() == 2,
			"The potion entry should instantiate its full quantity.")
	var potions_ok: bool = potions.size() == 2
	for potion_item: Item in potions:
		var flask: GlassFlask = potion_item as GlassFlask
		potions_ok = potions_ok and (flask.data == _healing_data
				and flask.liquid_amount == 100
				and flask.mystic_modifier == Helper.MysticModifier.BLESSED
				and not flask.is_equipped and not flask.mystic_known)
	_expect(potions_ok,
			"Carried unidentified potions should hold their liquid, stay "
			+ "carried and stay unrevealed.")

	var mail_items: Array[Item] = _items_with_data_id(entity, &"ring_mail")
	_expect(mail_items.size() == 1 and mail_items[0].is_equipped
			and entity.get_equipped_items_in_slot(
					_front_torso).has(mail_items[0]),
			"The equipped ring mail should land on the front torso.")

	_expect(entity.materialize_loadout().is_empty()
			and entity.inventory.size() == 8,
			"Materializing twice should not duplicate the loadout.")

	entity.free()
	await get_tree().process_frame
	for item: Item in created:
		if is_instance_valid(item) and item.get_parent() == null:
			item.free()


func _test_level01_player_kit() -> void:
	var scene: PackedScene = load(
			"res://scenes/levels/level_01.tscn") as PackedScene
	_expect(scene != null, "Level 01 should load for the loadout test.")
	if not scene:
		return
	var level: Level = scene.instantiate() as Level
	add_child(level)
	await get_tree().process_frame
	var player: Entity = level.get_node_or_null(
			"Entities/HumanFemaleLight") as Entity
	_expect(player != null, "Level 01 should have the Neela player.")
	if not player:
		level.free()
		return

	# Expectations are derived from the authored entries themselves.
	var expected_total: int = 0
	for entry: LoadoutEntry in player.loadout:
		if entry:
			expected_total += maxi(entry.quantity, 1)
	var gold_entry: LoadoutEntry = _entry_for_scene(player, "gold_piece")
	var potion_entry: LoadoutEntry = _entry_for_scene(player, "glass_flask")
	_expect(gold_entry != null and potion_entry != null
			and potion_entry.item_data != null,
			"Neela's loadout should author gold and potion entries.")

	level.load_elements()
	var authored_inventory: Array[Item] = player.inventory.duplicate()

	_expect(player.inventory.size() == expected_total,
			"Neela should carry exactly the authored loadout quantities.")

	var gold_items: Array[Item] = _items_with_data_id(player, &"gold_piece")
	_expect(gold_entry != null
			and gold_items.size() == gold_entry.quantity,
			"Neela's gold count should match her authored entry.")
	_expect(gold_entry != null and player.get_equipped_items_in_slot(
			_purse).size() == gold_entry.quantity
			and gold_items.all(func(gold_item: Item) -> bool:
				return gold_item.is_equipped and gold_item.mystic_known),
			"Neela's gold should be equipped in her purse and revealed.")

	var mail_items: Array[Item] = _items_with_data_id(player, &"ring_mail")
	_expect(mail_items.size() == 1 and mail_items[0].is_equipped
			and player.get_equipped_items_in_slot(
					_front_torso).has(mail_items[0]),
			"Neela's ring mail should be equipped on the front torso.")

	var ax_items: Array[Item] = _items_with_data_id(player, &"ax")
	_expect(ax_items.size() == 1 and ax_items[0].is_equipped
			and player.get_equipped_items_in_slot(
					_main_hand).has(ax_items[0]),
			"Neela's ax should be equipped in her main hand.")

	var sword_items: Array[Item] = _items_with_data_id(
			player, &"two_handed_sword")
	_expect(sword_items.size() == 1 and not sword_items[0].is_equipped,
			"Neela's two-handed sword should be carried, not equipped.")

	var potions: Array[Item] = []
	for item: Item in player.inventory:
		if item is GlassFlask:
			potions.append(item)
	var potions_ok: bool = potion_entry != null and potions.size() == 2
	for potion_item: Item in potions:
		var flask: GlassFlask = potion_item as GlassFlask
		potions_ok = potions_ok and (not flask.is_equipped
				and flask.data == potion_entry.item_data
				and flask.liquid_amount == 100
				and flask.mystic_modifier == potion_entry.mystic_modifier)
	_expect(potions_ok,
			"Neela's potions should be carried, full, and carry the "
			+ "authored liquid and modifier.")

	level.free()
	await get_tree().process_frame
	for item: Item in authored_inventory:
		if is_instance_valid(item) and item.get_parent() == null:
			item.free()


func _make_entity() -> Entity:
	var race: RaceData = RaceData.new()
	var body: BodyData = BodyData.new()
	body.anatomy = [_front_torso, _main_hand, _offhand, _purse]
	race.body = body
	var abilities: AbilityScores = AbilityScores.new()
	for code: StringName in AbilityScores.CODES:
		abilities.set_score(code, 10)
	var entity_data: EntityData = EntityData.new()
	entity_data.race = race
	entity_data.base_abilities = abilities
	var entity: Entity = Entity.new()
	entity.data = entity_data
	var visual: Polygon2D = Polygon2D.new()
	visual.polygon = PackedVector2Array([
		Vector2(-8, -8), Vector2(8, -8), Vector2(8, 8), Vector2(-8, 8),
	])
	entity.add_child(visual)
	return entity


func _make_entry(item_scene: PackedScene) -> LoadoutEntry:
	var entry: LoadoutEntry = LoadoutEntry.new()
	entry.scene = item_scene
	return entry


func _items_with_data_id(entity: Entity, data_id: StringName) -> Array[Item]:
	var result: Array[Item] = []
	for item: Item in entity.inventory:
		if item and item.data and item.data.id == data_id:
			result.append(item)
	return result


func _entry_for_scene(entity: Entity, path_fragment: String) -> LoadoutEntry:
	for entry: LoadoutEntry in entity.loadout:
		if (entry and entry.scene
				and entry.scene.resource_path.contains(path_fragment)):
			return entry
	return null


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)
