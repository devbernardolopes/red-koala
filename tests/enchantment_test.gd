extends Node

## Enchantment: failure table, level clamp/signal, seeded batch failures
## with summed explosion damage and one Journal entry, equipped-boots
## speed/AC scaling and refresh on destruction, melee/ranged bonuses,
## disenchant clamping, and refusal of non-enchantable items. Expectations
## derive from the authored resources loaded here.

var failures: PackedStringArray = []
var _enchant_emits: int = 0

var _human_race: RaceData = null
var _boots_data: ArmorData = null
var _sword_data: WeaponData = null
var _bow_data: WeaponData = null
var _arrow_data: WeaponData = null
var _potion_data: ItemData = null
var _level: Level = null
var _created_entities: Array[Entity] = []
var _created_items: Array[Item] = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_human_race = load("res://resources/races/human.tres") as RaceData
	_boots_data = load(
			"res://resources/items/armors/speed_boots.tres") as ArmorData
	_sword_data = load(
			"res://resources/items/weapons/long_sword.tres") as WeaponData
	_bow_data = load(
			"res://resources/items/weapons/bow.tres") as WeaponData
	_arrow_data = load(
			"res://resources/items/weapons/arrow.tres") as WeaponData
	_potion_data = load(
			"res://resources/items/potions/potion_of_recovery.tres") as ItemData
	_expect(_human_race != null and _boots_data != null
			and _sword_data != null and _bow_data != null
			and _arrow_data != null and _potion_data != null,
			"Authored race and item data should load.")
	if not (_human_race and _boots_data and _sword_data and _bow_data
			and _arrow_data and _potion_data):
		_report_and_finish()
		return
	_expect(_boots_data.can_be_enchanted
			and _sword_data.can_be_enchanted
			and _bow_data.can_be_enchanted
			and _arrow_data.can_be_enchanted
			and not _potion_data.can_be_enchanted,
			"Weapons and boots should be enchantable; potions should not.")
	Journal.speaker = null

	_level = Level.new()
	add_child(_level)

	_test_failure_chance_table()
	_test_setter_clamp_and_signal()
	_test_batch_forced_failures()
	_test_destroyed_equipped_boots_refresh()
	_test_speed_boots_example()
	_test_melee_and_ranged_bonuses()
	_test_disenchant_clamps_cursed()
	_test_non_enchantable_refused()
	_test_stack_identity_tracks_level()

	for item: Item in _created_items:
		if is_instance_valid(item):
			item.free()
	for entity: Entity in _created_entities:
		if is_instance_valid(entity):
			entity.free()
	_level.free()
	_report_and_finish()


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _report_and_finish() -> void:
	if failures.is_empty():
		print("Enchantment tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _test_failure_chance_table() -> void:
	var boots: Item = _make_item(_boots_data)
	var limit: int = _boots_data.max_enchantment
	_expect(Enchanting.failure_chance(boots, limit) == 0.0,
			"Reaching the authored limit should never fail.")
	_expect(Enchanting.failure_chance(boots, limit - 1) == 0.0,
			"Below the authored limit should never fail.")
	_expect(
			is_equal_approx(
					Enchanting.failure_chance(boots, limit + 1), 0.1),
			"One level over the limit should be 10%.")
	_expect(
			is_equal_approx(
					Enchanting.failure_chance(boots, limit + 2), 0.2),
			"Two levels over the limit should be 20%.")
	_expect(
			is_equal_approx(
					Enchanting.failure_chance(boots, limit + 6), 0.6),
			"Six levels over the limit should be 60%.")
	_expect(
			is_equal_approx(
					Enchanting.failure_chance(boots, limit + 12), 1.0),
			"Twelve levels over the limit should cap at always fail.")


func _test_setter_clamp_and_signal() -> void:
	var item: Item = _make_item(_sword_data)
	item.enchantment_changed.connect(_on_enchant_emitted)
	_enchant_emits = 0
	item.enchantment_level = -3
	_expect(item.enchantment_level == 0 and _enchant_emits == 0,
			"Setting a negative level should clamp to 0 silently.")
	item.enchantment_level = 2
	_expect(item.enchantment_level == 2 and _enchant_emits == 1,
			"Raising the level should emit enchantment_changed once.")
	item.enchantment_level = 2
	_expect(_enchant_emits == 1,
			"Re-setting the same level should not emit.")
	item.enchantment_level = -1
	_expect(item.enchantment_level == 0 and _enchant_emits == 2,
			"Clamping back to 0 from 2 should emit once more.")


func _on_enchant_emitted() -> void:
	_enchant_emits += 1


func _test_batch_forced_failures() -> void:
	var entity: Entity = _make_entity("Aria")
	var start_level: int = _arrow_data.max_enchantment
	var items: Array[Item] = []
	for _index: int in 3:
		var arrow: Item = _make_item(_arrow_data, start_level)
		items.append(arrow)
		entity.inventory.append(arrow)
	entity._update_properties()
	# Find a seed whose batch both destroys and enchants something, by
	# replaying the same rolls and dice apply will make.
	var chosen_seed: int = 0
	var expected_damage: int = 0
	var expected_finals: Dictionary[Item, int] = {}
	for seed_value: int in range(1, 1000):
		var reference: RandomNumberGenerator = RandomNumberGenerator.new()
		reference.seed = seed_value
		var sim_damage: int = 0
		var sim_finals: Dictionary[Item, int] = {}
		var sim_destroyed: int = 0
		for item: Item in items:
			var level: int = start_level
			var destroyed_here: bool = false
			for _step: int in 2:
				var target: int = level + 1
				var chance: float = Enchanting.failure_chance(item, target)
				if chance > 0.0 and reference.randf() < chance:
					for _die: int in level:
						sim_damage += reference.randi_range(
								1, Enchanting.EXPLOSION_SIDES)
					sim_finals[item] = level
					sim_destroyed += 1
					destroyed_here = true
					break
				level = target
				sim_finals[item] = level
			if destroyed_here:
				continue
		if sim_destroyed > 0 and sim_destroyed < items.size():
			chosen_seed = seed_value
			expected_damage = sim_damage
			expected_finals = sim_finals
			break
	_expect(chosen_seed != 0,
			"A seed with mixed batch outcomes should exist.")
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = chosen_seed
	Journal.clear()
	var result: Enchanting.EnchantResult = Enchanting.apply(
			entity, items, 2, rng)
	_expect(result.destroyed.size() > 0
			and result.destroyed.size() < items.size(),
			"The seeded batch should destroy some items and spare others.")
	_expect(result.damage == expected_damage,
			"Batch damage should equal the summed per-item rolls "
			+ "(got %d, expected %d)." % [result.damage, expected_damage])
	_expect(entity.hit_points == 500 - expected_damage,
			"The holder should take the summed damage exactly once.")
	for item: Item in result.enchanted:
		_expect(
				item.enchantment_level
						== int(expected_finals.get(item, -1))
				and entity.inventory.has(item),
				"Survivors should hold their expected enchanted level.")
	for item: Item in result.destroyed:
		_expect(
				not entity.inventory.has(item)
				and is_instance_valid(item),
				"Destroyed items should leave the inventory cleanly.")
	_expect(Journal.entries.size() == 1,
			"A batch attempt should produce exactly one Journal entry "
			+ "(got %d)." % Journal.entries.size())
	if Journal.entries.size() == 1 and expected_damage > 0:
		_expect(
				Journal.entries[0].contains("takes %d damage" % expected_damage),
				"The batch Journal entry should report the damage taken.")


func _test_destroyed_equipped_boots_refresh() -> void:
	var entity: Entity = _make_entity("Aria")
	var boots: Item = _make_item(_boots_data, _boots_data.max_enchantment)
	boots.mystic_modifier = Helper.MysticModifier.CURSED
	entity.inventory.append(boots)
	_equip(entity, boots)
	var speed_before: float = entity.total_speed
	# Enchantment adds exactly its level to AC with the equipment state
	# held constant (armor skill terms are the fixture's, not the boots').
	boots.enchantment_level = 0
	var ac_at_zero: int = Combat.armor_class(entity)
	boots.enchantment_level = _boots_data.max_enchantment
	_expect(
			Combat.armor_class(entity)
					== ac_at_zero + _boots_data.max_enchantment,
			"Raising the boots to their limit should add exactly that "
			+ "much to armor class.")
	_expect(speed_before > _human_race.base_speed,
			"Equipped boots should raise speed before destruction.")
	# Seed whose first roll (10% at one over the limit) fails the boots.
	var chosen_seed: int = 0
	var expected_damage: int = 0
	for seed_value: int in range(1, 1000):
		var reference: RandomNumberGenerator = RandomNumberGenerator.new()
		reference.seed = seed_value
		if reference.randf() >= Enchanting.failure_chance(
				boots, _boots_data.max_enchantment + 1):
			continue
		var sim_damage: int = 0
		for _die: int in _boots_data.max_enchantment:
			sim_damage += reference.randi_range(1, Enchanting.EXPLOSION_SIDES)
		chosen_seed = seed_value
		expected_damage = sim_damage
		break
	_expect(chosen_seed != 0, "A failing seed for the boots should exist.")
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = chosen_seed
	var result: Enchanting.EnchantResult = Enchanting.apply(
			entity, [boots], 1, rng)
	_expect(
			result.destroyed == [boots] and result.damage == expected_damage
			and entity.hit_points == 500 - expected_damage,
			"The cursed equipped boots should be destroyed despite the curse.")
	_expect(
			not entity.get_equipped_items().has(boots)
			and not entity.inventory.has(boots),
			"Destroyed boots should leave equipment and inventory.")
	_expect(
			is_equal_approx(entity.total_speed, _human_race.base_speed),
			"Speed should fall back to the race base after destruction.")
	var bare: Entity = _make_entity("Bare")
	_expect(
			Combat.armor_class(entity) == Combat.armor_class(bare),
			"Armor class should fall back to bare after destruction "
			+ "(got %d vs bare %d)."
			% [Combat.armor_class(entity), Combat.armor_class(bare)])


func _test_speed_boots_example() -> void:
	var entity: Entity = _make_entity("Aria")
	var base_speed: float = entity.total_speed
	var boots: Item = _make_item(_boots_data, 0)
	entity.inventory.append(boots)
	_equip(entity, boots)
	var ac_at_zero: int = Combat.armor_class(entity)
	boots.enchantment_level = 3
	var expected_speed: float = (
			base_speed + 2.5 + _boots_data.speed_per_enchantment * 3.0)
	_expect(
			is_equal_approx(entity.total_speed, expected_speed),
			"Speed should be base + quickness 2.5 + 3 x "
			+ "speed_per_enchantment (got %f, expected %f)."
			% [entity.total_speed, expected_speed])
	_expect(
			Combat.armor_class(entity) == ac_at_zero + 3,
			"Armor class should gain exactly +3 from enchantment level 3 "
			+ "(got %d vs level-0 %d)."
			% [Combat.armor_class(entity), ac_at_zero])


func _test_melee_and_ranged_bonuses() -> void:
	var entity: Entity = _make_entity("Aria")
	var sword: Item = _make_item(_sword_data, 2)
	entity.inventory.append(sword)
	_equip(entity, sword)
	var melee_profile: AttackProfile = Combat.attack_profile(entity)
	_expect(
			melee_profile.damage_bonus
					== _sword_data.damage_bonus + 2,
			"Melee damage bonus should add the weapon's enchantment.")

	var archer: Entity = _make_entity("Robin")
	var bow: Item = _make_item(_bow_data, 2)
	var arrow: Item = _make_item(_arrow_data, 1)
	archer.inventory.append(bow)
	archer.inventory.append(arrow)
	_equip(archer, bow)
	_equip(archer, arrow)
	var ranged_profile: AttackProfile = Ranged.build_profile(
			archer, Ranged.get_loadout(archer))
	_expect(
			ranged_profile.damage_bonus
					== _arrow_data.damage_bonus + 1
							+ _bow_data.damage_bonus + 2,
			"Ranged damage bonus should add projectile and launcher "
			+ "enchantments.")


func _test_disenchant_clamps_cursed() -> void:
	var entity: Entity = _make_entity("Aria")
	var sword: Item = _make_item(
			_sword_data, 1, Helper.MysticModifier.CURSED)
	entity.inventory.append(sword)
	Journal.clear()
	var result: Enchanting.EnchantResult = Enchanting.apply(entity, [sword], -5)
	_expect(
			sword.enchantment_level == 0
			and result.destroyed.is_empty()
			and entity.inventory.has(sword),
			"Disenchanting a cursed sword should clamp at 0 and keep it.")
	_expect(
			Journal.entries.size() == 1
			and Journal.entries[0].contains("disenchants"),
			"A real disenchant should journal its own line.")
	Journal.clear()
	var again: Enchanting.EnchantResult = Enchanting.apply(entity, [sword], -1)
	_expect(
			sword.enchantment_level == 0 and not again.changed,
			"Disenchanting at level 0 should change nothing.")
	_expect(
			Journal.entries.size() == 1
			and Journal.entries[0].contains("Nothing happens"),
			"A no-change disenchant should read as nothing happening.")


func _test_non_enchantable_refused() -> void:
	var entity: Entity = _make_entity("Aria")
	var potion: Item = _make_item(_potion_data)
	entity.inventory.append(potion)
	Journal.clear()
	var result: Enchanting.EnchantResult = Enchanting.apply(entity, [potion], 1)
	_expect(
			result.enchanted.is_empty() and result.destroyed.is_empty()
			and result.damage == 0 and potion.enchantment_level == 0
			and entity.inventory.has(potion),
			"A non-enchantable item should be refused wholesale.")
	_expect(Journal.entries.is_empty(),
			"A refused enchantment should journal nothing.")


func _test_stack_identity_tracks_level() -> void:
	var entity: Entity = _make_entity("Aria")
	var sword: Item = _make_item(_sword_data, 1)
	entity.inventory.append(sword)
	var identity: Dictionary = entity.make_item_stack_identity(sword)
	_expect(entity.item_matches_stack_identity(sword, identity),
			"An item should match its own stack identity.")
	sword.enchantment_level = 2
	_expect(not entity.item_matches_stack_identity(sword, identity),
			"Enchanting should move the item to a new stack identity.")
	var fresh_identity: Dictionary = entity.make_item_stack_identity(sword)
	_expect(entity.item_matches_stack_identity(sword, fresh_identity),
			"The new identity should match at the new level.")
	var quiver: AnatomyData = _find_part(&"quiver")
	if quiver:
		var arrow: Item = _make_item(_arrow_data, 2)
		entity.inventory.append(arrow)
		_equip(entity, arrow)
		var identities: Array[Dictionary] = (
				entity.get_auto_take_identities(quiver))
		_expect(
				identities.size() == 1
				and int(identities[0].get("enchantment_level", -1)) == 2,
				"Live auto-take identities should track the equipped level.")


func _make_entity(entity_display_name: String) -> Entity:
	var entity_data: EntityData = EntityData.new()
	entity_data.race = _human_race
	var entity: Entity = Entity.new()
	entity.data = entity_data
	entity.display_name = entity_display_name
	entity.is_playable = true
	entity.walkable = false
	_level.add_child(entity)
	# _ready recomputes pools from abilities, so set the test pool after it.
	entity.max_hit_points = 500
	entity.hit_points = 500
	_created_entities.append(entity)
	return entity


func _make_item(item_data: ItemData, level: int = 0,
		modifier: Helper.MysticModifier = Helper.MysticModifier.NONE) -> Item:
	var item: Item = Item.new()
	item.data = item_data
	item.mystic_modifier = modifier
	item.enchantment_level = level
	_created_items.append(item)
	return item


## Equips through the entity's equipment slots, mirroring how the other
## suites stage worn items without a physics polygon in the tree.
func _equip(entity: Entity, item: Item) -> void:
	var item_data: ItemData = item.get_item_data()
	for part: AnatomyData in item_data.equipped_on:
		var slot_items: Array = entity.equipment.get(part, [])
		if not slot_items.has(item):
			slot_items.append(item)
		entity.equipment[part] = slot_items
	item.is_equipped = true
	entity._update_properties()


func _find_part(part_id: StringName) -> AnatomyData:
	var body: BodyData = _human_race.body
	if not body:
		return null
	for part: AnatomyData in body.anatomy:
		if part and part.id == part_id:
			return part
	return null


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
