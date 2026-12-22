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
		await _test_choice_and_quantity_range()
		await _test_class_loadout_and_spells()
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

	var gold_entry: LoadoutEntry = _make_range_entry(_gold_scene, 3, 3)
	gold_entry.equipped = true
	gold_entry.slots = [_purse]

	var potion_entry: LoadoutEntry = _make_entry(_flask_scene)
	potion_entry.item_data = _healing_data
	potion_entry.min_quantity = 2
	potion_entry.max_quantity = 2
	potion_entry.mystic_modifier = Helper.MysticModifier.BLESSED

	var mail_entry: LoadoutEntry = _make_entry(_ring_mail_scene)
	mail_entry.equipped = true
	mail_entry.slots = [_front_torso]

	entity.loadout = [ax_entry, sword_entry, gold_entry, potion_entry,
		mail_entry]
	var created: Array[Item] = entity.materialize_loadout()

	# Now that every item stacks (wands excepted), each entry materializes
	# as one node carrying its rolled quantity.
	_expect(created.size() == 5 and entity.inventory.size() == 5,
			"Materializing should grant every entry as one stack node.")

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
	_expect(gold_items.size() == 1 and gold_items[0].quantity == 3
			and entity.get_equipped_items_in_slot(_purse).size() == 1,
			"Stackable gold should equip into the purse as one stack node.")
	_expect(gold_items.all(func(gold_item: Item) -> bool:
			return gold_item.is_equipped and gold_item.mystic_known),
			"Every equipped gold copy should be equipped and revealed.")

	var potions: Array[Item] = []
	for item: Item in entity.inventory:
		if item is GlassFlask:
			potions.append(item)
	_expect(potions.size() == 1 and potions[0].quantity == 2,
			"The potion entry should grant its full quantity as one stack.")
	var potions_ok: bool = potions.size() == 1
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
			and entity.inventory.size() == 5,
			"Materializing twice should not duplicate the loadout.")

	entity.free()
	await get_tree().process_frame
	for item: Item in created:
		if is_instance_valid(item) and item.get_parent() == null:
			item.free()


func _test_choice_and_quantity_range() -> void:
	var ax_entry: LoadoutEntry = _make_entry(_ax_scene)
	ax_entry.equipped = true
	ax_entry.slots = [_main_hand]
	var sword_entry: LoadoutEntry = _make_entry(_sword_scene)
	var choice_entry: LoadoutEntry = LoadoutEntry.new()
	choice_entry.alternatives = [ax_entry, sword_entry]
	var gold_entry: LoadoutEntry = _make_range_entry(_gold_scene, 2, 4)
	gold_entry.equipped = true
	gold_entry.slots = [_purse]

	# Replicate the expected draws on a reference RNG with the same seed:
	# the choice pick first, then the gold quantity roll.
	var reference: RandomNumberGenerator = RandomNumberGenerator.new()
	reference.seed = 12345
	var expected_pick: int = reference.randi_range(0, 1)
	var expected_gold: int = reference.randi_range(2, 4)

	var first_entity: Entity = _make_entity()
	add_child(first_entity)
	await get_tree().process_frame
	first_entity.loadout = [choice_entry, gold_entry]
	var first_rng: RandomNumberGenerator = RandomNumberGenerator.new()
	first_rng.seed = 12345
	var first_created: Array[Item] = first_entity.materialize_loadout(
			first_rng)

	var first_ax: Array[Item] = _items_with_data_id(first_entity, &"ax")
	var first_sword: Array[Item] = _items_with_data_id(
			first_entity, &"two_handed_sword")
	_expect(first_ax.size() + first_sword.size() == 1,
			"A choice group should grant exactly one alternative.")
	_expect((first_ax.size() == 1) == (expected_pick == 0),
			"The choice pick should follow the seeded draw.")
	_expect(first_ax.is_empty() or (
			first_ax[0].is_equipped and first_entity.get_equipped_items_in_slot(
					_main_hand).has(first_ax[0])),
			"A picked equipped alternative should land in its slot.")
	var first_gold: Array[Item] = _items_with_data_id(
			first_entity, &"gold_piece")
	_expect(first_gold.size() == 1 and first_gold[0].quantity == expected_gold
			and first_gold[0].quantity >= 2 and first_gold[0].quantity <= 4,
			"The ranged quantity should follow the seeded roll.")
	_expect(first_entity.get_equipped_items_in_slot(
			_purse).size() == 1,
			"Equipped ranged gold should equip as one stack in the purse.")
	_expect(choice_entry.alternatives.size() == 2
			and gold_entry.min_quantity == 2
			and gold_entry.max_quantity == 4,
			"Materializing should never mutate the authored entries.")

	# The same shared entries on a second entity roll independently and,
	# with the same seed, reproduce the same outcome.
	var second_entity: Entity = _make_entity()
	add_child(second_entity)
	await get_tree().process_frame
	second_entity.loadout = [choice_entry, gold_entry]
	var second_rng: RandomNumberGenerator = RandomNumberGenerator.new()
	second_rng.seed = 12345
	var second_created: Array[Item] = second_entity.materialize_loadout(
			second_rng)
	_expect(_items_with_data_id(second_entity, &"ax").size()
				== first_ax.size()
			and _items_with_data_id(second_entity,
					"two_handed_sword").size() == first_sword.size()
			and _items_with_data_id(second_entity,
					&"gold_piece").size() == 1
			and _items_with_data_id(second_entity,
					&"gold_piece")[0].quantity == expected_gold,
			"A second entity should roll the same seeded outcome from "
			+ "the shared entries.")

	# Alternatives with no scene are skipped; nested groups resolve, and
	# single-candidate choices consume no draws.
	var nested_sword: LoadoutEntry = _make_entry(_sword_scene)
	var nested_group: LoadoutEntry = LoadoutEntry.new()
	nested_group.alternatives = [LoadoutEntry.new(), nested_sword]
	var outer_choice: LoadoutEntry = LoadoutEntry.new()
	outer_choice.alternatives = [LoadoutEntry.new(), nested_group]
	var third_entity: Entity = _make_entity()
	add_child(third_entity)
	await get_tree().process_frame
	third_entity.loadout = [outer_choice]
	var third_rng: RandomNumberGenerator = RandomNumberGenerator.new()
	third_rng.seed = 777
	var third_created: Array[Item] = third_entity.materialize_loadout(
			third_rng)
	_expect(_items_with_data_id(third_entity,
					&"two_handed_sword").size() == 1,
			"A nested choice should resolve through invalid alternatives "
			+ "to the one usable entry.")
	var third_reference: RandomNumberGenerator = RandomNumberGenerator.new()
	third_reference.seed = 777
	_expect(third_rng.randi_range(0, 1000000)
			== third_reference.randi_range(0, 1000000),
			"Single-candidate choices should consume no RNG draws.")

	# A fixed quantity consumes no draw either.
	var fixed_gold: LoadoutEntry = _make_range_entry(_gold_scene, 3, 3)
	var fourth_entity: Entity = _make_entity()
	add_child(fourth_entity)
	await get_tree().process_frame
	fourth_entity.loadout = [fixed_gold]
	var fourth_rng: RandomNumberGenerator = RandomNumberGenerator.new()
	fourth_rng.seed = 999
	var fourth_created: Array[Item] = fourth_entity.materialize_loadout(
			fourth_rng)
	_expect(_items_with_data_id(fourth_entity,
					&"gold_piece").size() == 1
			and _items_with_data_id(fourth_entity,
					&"gold_piece")[0].quantity == 3,
			"A fixed quantity should grant exactly its copies in one stack.")
	var fourth_reference: RandomNumberGenerator = RandomNumberGenerator.new()
	fourth_reference.seed = 999
	_expect(fourth_rng.randi_range(0, 1000000)
			== fourth_reference.randi_range(0, 1000000),
			"A fixed quantity should consume no RNG draws.")

	await _cleanup_entity(first_entity, first_created)
	await _cleanup_entity(second_entity, second_created)
	await _cleanup_entity(third_entity, third_created)
	await _cleanup_entity(fourth_entity, fourth_created)


func _cleanup_entity(entity: Entity, created: Array[Item]) -> void:
	entity.free()
	await get_tree().process_frame
	for item: Item in created:
		if is_instance_valid(item) and item.get_parent() == null:
			item.free()


func _test_class_loadout_and_spells() -> void:
	var healing_spell: SpellData = load(
			"res://resources/spells/clerical/healing.tres") as SpellData
	var acid_spell: SpellData = load(
			"res://resources/spells/evocation/acid_stream.tres") as SpellData
	var missile_spell: SpellData = load(
			"res://resources/spells/evocation/magic_missile.tres") as SpellData
	_expect(healing_spell != null and acid_spell != null
			and missile_spell != null
			and healing_spell.school != null,
			"Class-kit spell fixtures should load with their schools.")
	if not (healing_spell and acid_spell and missile_spell):
		return

	# The class kit: an ax competing for the main hand (auto-slotted; the
	# class kit materializes first, so the entity's later sword entry
	# takes the slot), a ranged gold grant, one spell also authored on
	# the entity, one class-only spell.
	var class_ax_entry: LoadoutEntry = _make_entry(_ax_scene)
	class_ax_entry.equipped = true
	var class_gold_entry: LoadoutEntry = _make_range_entry(
			_gold_scene, 2, 4)
	class_gold_entry.equipped = true
	class_gold_entry.slots = [_purse]
	var class_data: ClassData = ClassData.new()
	class_data.loadout = [class_ax_entry, class_gold_entry]
	class_data.known_spells = [acid_spell, healing_spell]

	var sword_entry: LoadoutEntry = _make_entry(_sword_scene)
	sword_entry.equipped = true
	sword_entry.slots = [_main_hand]

	var entity: Entity = _make_entity()
	entity.entity_class = class_data
	entity.loadout = [sword_entry]
	entity.known_spells = [missile_spell, acid_spell]
	add_child(entity)
	await get_tree().process_frame

	# Entity entries are fixed, so the class gold roll is the first draw.
	var reference: RandomNumberGenerator = RandomNumberGenerator.new()
	reference.seed = 4242
	var expected_gold: int = reference.randi_range(2, 4)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 4242
	var created: Array[Item] = entity.materialize_loadout(rng)

	var sword_items: Array[Item] = _items_with_data_id(
			entity, &"two_handed_sword")
	var ax_items: Array[Item] = _items_with_data_id(entity, &"ax")
	_expect(sword_items.size() == 1 and sword_items[0].is_equipped
			and entity.get_equipped_items_in_slot(
					_main_hand).has(sword_items[0]),
			"The entity's own entry should win the contested main hand.")
	_expect(ax_items.size() == 1
			and not entity.get_equipped_items_in_slot(
					_main_hand).has(ax_items[0]),
			"The class entry should still be granted, losing only the "
			+ "contested slot.")
	var gold_items: Array[Item] = _items_with_data_id(entity, &"gold_piece")
	_expect(gold_items.size() == 1
			and gold_items[0].quantity == expected_gold
			and entity.get_equipped_items_in_slot(
					_purse).size() == 1,
			"The class gold quantity should roll inside its range.")
	_expect(class_gold_entry.min_quantity == 2
			and class_gold_entry.max_quantity == 4,
			"Materializing a class kit should not mutate its entries.")

	# Effective spells: the entity's own first, then class-only additions,
	# with the shared spell appearing exactly once.
	var effective: Array[SpellData] = entity.get_effective_known_spells()
	_expect(effective.size() == 3 and effective[0] == missile_spell
			and effective[1] == acid_spell
			and effective[2] == healing_spell,
			"Effective spells should union entity and class spells "
			+ "without duplicates.")
	_expect(entity.knows_spell(healing_spell)
			and entity.knows_spell(acid_spell)
			and entity.knows_spell(missile_spell)
			and Spells.knows(healing_spell, entity)
			and not entity.knows_spell(null),
			"Class-only spells should count as known everywhere.")
	_expect(not entity.known_spells.has(healing_spell),
			"Class spells should stay out of the entity's base list.")

	# Reading a book for a class-known spell exercises the school instead
	# of appending a duplicate to the base list.
	var school_level_before: int = entity.get_skill_level(
			healing_spell.school)
	var book_data: BookData = BookData.new()
	book_data.name = "Healing Tome"
	book_data.grants = healing_spell
	book_data.min_mana_points_increase = 0
	book_data.max_mana_points_increase = 0
	book_data.min_mana_points_recovery = 0
	book_data.max_mana_points_recovery = 0
	var book_item: Item = Item.new()
	book_item.data = book_data
	entity.commit_read(book_item)
	book_item.free()
	_expect(not entity.known_spells.has(healing_spell),
			"Reading a class-known spell's book should not append it.")
	_expect(entity.get_skill_level(healing_spell.school)
			== mini(school_level_before + 200,
					SkillProgression.max_value()),
			"Reading a class-known spell's book should exercise its "
			+ "school by 200.")
	_expect(entity.get_effective_known_spells().size() == 3,
			"The class-known spell should still appear exactly once.")

	# Even if the base list later gains the same spell, the effective
	# list keeps it once.
	entity.known_spells.append(healing_spell)
	_expect(entity.get_effective_known_spells().size() == 3,
			"Effective spells should dedupe a spell held by both lists.")

	# Classless entities see only their own spells and loadout.
	var classless: Entity = _make_entity()
	classless.known_spells = [missile_spell]
	add_child(classless)
	await get_tree().process_frame
	var classless_effective: Array[SpellData] = (
			classless.get_effective_known_spells())
	_expect(classless_effective.size() == 1
			and classless_effective[0] == missile_spell
			and not classless.knows_spell(acid_spell),
			"A classless entity's effective spells should be its own.")

	var no_items: Array[Item] = []
	await _cleanup_entity(classless, no_items)
	await _cleanup_entity(entity, created)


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
	var expected_total_min: int = 0
	var expected_total_max: int = 0
	for entry: LoadoutEntry in player.loadout:
		if entry:
			var entry_min: int = maxi(entry.min_quantity, 1)
			expected_total_min += entry_min
			expected_total_max += maxi(entry.max_quantity, entry_min)
	var gold_entry: LoadoutEntry = _entry_for_scene(player, "gold_piece")
	var potion_entry: LoadoutEntry = _entry_for_scene(player, "glass_flask")
	_expect(gold_entry != null and potion_entry != null
			and potion_entry.item_data != null,
			"Neela's loadout should author gold and potion entries.")

	level.load_elements()
	var authored_inventory: Array[Item] = player.inventory.duplicate()

	_expect(player.inventory.size() >= expected_total_min
			and player.inventory.size() <= expected_total_max,
			"Neela should carry the authored loadout quantities.")

	var gold_items: Array[Item] = _items_with_data_id(player, &"gold_piece")
	_expect(gold_entry != null
			and gold_items.size() >= gold_entry.min_quantity
			and gold_items.size() <= gold_entry.max_quantity,
			"Neela's gold count should match her authored entry.")
	_expect(gold_entry != null and player.get_equipped_items_in_slot(
			_purse).size() == gold_items.size()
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
	var potions_ok: bool = potion_entry != null and (
			potions.size() >= potion_entry.min_quantity
			and potions.size() <= potion_entry.max_quantity)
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


func _make_range_entry(item_scene: PackedScene, min_q: int,
		max_q: int) -> LoadoutEntry:
	var entry: LoadoutEntry = _make_entry(item_scene)
	entry.min_quantity = min_q
	entry.max_quantity = max_q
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
