extends Node

## Phase 2 panel accuracy: the centralized unskilled-skill check and its
## "(unskilled)" row suffix, plus character-panel attack damage ranges
## (unarmed, weapon and enchantment bonus, multiple natural attacks,
## melee | ranged formatting, per-strike ranges, minimum-zero clamp).

var failures: PackedStringArray = []

var _main_hand: AnatomyData = null
var _offhand: AnatomyData = null
var _quiver: AnatomyData = null
var _front_torso: AnatomyData = null
var _ax_skill: SkillData = null
var _medium_armor_skill: SkillData = null
var _ax_data: WeaponData = null
var _ring_mail_data: ArmorData = null
var _ring_data: ItemData = null
var _ax_scene: PackedScene = null
var _chakram_scene: PackedScene = null
var _bow_scene: PackedScene = null
var _arrow_scene: PackedScene = null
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
	_front_torso = load(
			"res://resources/bodyparts/flesh/front_torso.tres") as AnatomyData
	_ax_skill = load("res://resources/skills/ax.tres") as SkillData
	_medium_armor_skill = load(
			"res://resources/skills/medium_armor.tres") as SkillData
	_ax_data = load("res://resources/items/weapons/ax.tres") as WeaponData
	_ring_mail_data = load(
			"res://resources/items/armors/ring_mail.tres") as ArmorData
	_ring_data = load(
			"res://resources/items/rings/ring_of_might.tres") as ItemData
	_ax_scene = load("res://scenes/items/weapons/ax.tscn") as PackedScene
	_chakram_scene = load(
			"res://scenes/items/weapons/chakram.tscn") as PackedScene
	_bow_scene = load("res://scenes/items/weapons/bow.tscn") as PackedScene
	_arrow_scene = load("res://scenes/items/weapons/arrow.tscn") as PackedScene
	_expect(_main_hand != null and _offhand != null and _quiver != null
			and _front_torso != null and _ax_skill != null
			and _medium_armor_skill != null and _ax_data != null
			and _ring_mail_data != null and _ring_data != null
			and _ax_scene != null and _chakram_scene != null
			and _bow_scene != null and _arrow_scene != null,
			"Panel preview test content should load.")
	if (_main_hand and _offhand and _quiver and _front_torso
			and _ax_skill and _medium_armor_skill and _ax_data
			and _ring_mail_data and _ring_data and _ax_scene
			and _chakram_scene and _bow_scene and _arrow_scene):
		await _test_skill_check_and_labels()
		await _test_unarmed_preview()
		await _test_weapon_preview_and_panel()
		await _test_multiple_natural_preview()
		await _test_melee_and_ranged_preview()
		await _test_bow_loadout_preview()
		await _test_natural_ranged_preview()
		await _test_negative_clamp_preview()

	for entity: Entity in _created_entities:
		if is_instance_valid(entity):
			entity.free()
	await get_tree().process_frame
	for item: Item in _created_items:
		if is_instance_valid(item) and item.get_parent() == null:
			item.free()
	if failures.is_empty():
		print("Panel preview tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _test_skill_check_and_labels() -> void:
	var viewer: Entity = _make_entity(10, 10, [])
	add_child(viewer)
	await get_tree().process_frame

	var ax_item: Item = _make_plain_item(_ax_data)
	var mail_item: Item = _make_plain_item(_ring_mail_data)
	var ring_item: Item = _make_plain_item(_ring_data)
	var bare_item: Item = Item.new()
	_created_items.append(bare_item)

	_expect(not viewer.can_use_item_skill(ax_item),
			"An absent weapon skill should be unskilled.")
	viewer.skills[_ax_skill] = -1
	_expect(not viewer.can_use_item_skill(ax_item),
			"A negative weapon skill level should be unskilled.")
	viewer.skills[_ax_skill] = 0
	_expect(viewer.can_use_item_skill(ax_item),
			"A weapon skill level of 0 should be skilled.")
	_expect(not viewer.can_use_item_skill(mail_item),
			"An absent armor skill should be unskilled.")
	viewer.skills[_medium_armor_skill] = 0
	_expect(viewer.can_use_item_skill(mail_item),
			"An armor skill level of 0 should be skilled.")
	_expect(viewer.can_use_item_skill(ring_item),
			"An item with no skill category should always be usable.")
	_expect(viewer.can_use_item_skill(bare_item),
			"An item with no data should always be usable.")

	# Row labels: suffix only in the label, only with an unskilled viewer.
	viewer.skills[_ax_skill] = -1
	var groups: Array[Dictionary] = HudItemRows.group_items(
			[ax_item, ax_item], [], false)
	_expect(groups.size() == 1 and (groups[0].get("items") as Array).size() == 2,
			"Two identical axes should still stack as one group.")
	var unskilled_row: Dictionary = HudItemRows.make_group_row(groups[0], viewer)
	_expect(String(unskilled_row.get("text", "")).ends_with(" (unskilled)"),
			"Inventory rows should append the unskilled suffix.")
	_expect(String(unskilled_row.get("suffix", "")) == "×2",
			"Stack count suffix should be unaffected by the skill suffix.")
	viewer.skills[_ax_skill] = 0
	var skilled_row: Dictionary = HudItemRows.make_group_row(groups[0], viewer)
	_expect(String(skilled_row.get("text", "")) == ax_item.get_panel_name(),
			"Skilled viewers should see the plain panel name.")
	_expect(String(HudItemRows.make_group_row(groups[0]).get("text", ""))
			== ax_item.get_panel_name(),
			"Without a viewer no suffix should appear.")
	_expect(not ax_item.get_display_name().contains("unskilled")
			and not ax_item.get_panel_name().contains("unskilled"),
			"The suffix must not leak into the item's own names.")

	var equipped_row: Dictionary = HudItemRows.make_equipped_row(
			ax_item, "Main Hand", [ax_item], viewer)
	_expect(String(equipped_row.get("text", "")) == "Main Hand"
			and String(equipped_row.get("subtitle", ""))
			== ax_item.get_panel_name(),
			"A skilled equipped row should show the plain item name.")
	viewer.skills[_ax_skill] = -1
	equipped_row = HudItemRows.make_equipped_row(
			ax_item, "Main Hand", [ax_item], viewer)
	_expect(String(equipped_row.get("subtitle", "")).ends_with(" (unskilled)"),
			"An unskilled equipped row should suffix the item subtitle.")

	# Threading through the HUD panels themselves.
	var hud_scene: PackedScene = load("res://scenes/hud/hud.tscn")
	var hud: Hud = hud_scene.instantiate() as Hud
	add_child(hud)
	await get_tree().process_frame
	hud.set_inventory([ax_item], ax_item, viewer)
	_expect(String(hud.inventory_panel.get_rows()[0].get("text", ""))
			.ends_with(" (unskilled)"),
			"The inventory panel should label unskilled items.")
	hud.set_ground([ax_item], viewer)
	_expect(String(hud.ground_panel.get_rows()[0].get("text", ""))
			.ends_with(" (unskilled)"),
			"The ground panel should label unskilled items.")
	hud.set_ground([ax_item])
	_expect(not String(hud.ground_panel.get_rows()[0].get("text", ""))
			.ends_with(" (unskilled)"),
			"Ground rows without a viewer should carry no suffix.")
	hud.free()


func _test_unarmed_preview() -> void:
	var entity: Entity = _make_entity(10, 10, [])
	add_child(entity)
	await get_tree().process_frame
	_expect(Combat.format_attack_preview(entity) == "1-1",
			"An unarmed STR 10 entity should preview 1-1.")
	var profiles: Dictionary = Combat.preview_profiles(entity)
	var melee_profiles: Array = profiles.get("melee", [])
	_expect(melee_profiles.size() == 1
			and Combat.damage_range(entity, melee_profiles[0])
			== Vector2i(1, 1),
			"The unarmed fallback should be a single 1d1 STR profile.")


func _test_weapon_preview_and_panel() -> void:
	var entity: Entity = _make_entity(16, 10, [])
	add_child(entity)
	await get_tree().process_frame
	var ax_item: Item = _make_scene_item(_ax_scene)
	ax_item.enchantment_level = 2
	entity.inventory = [ax_item]
	_expect(entity.equip(ax_item) == Entity.EquipResult.EQUIPPED,
			"The preview fixture ax should equip.")
	# STR 16 (+3), unskilled ax (-1), enchantment +2: 1d7 + 4.
	_expect(Combat.format_attack_preview(entity) == "5-11",
			"Weapon preview should include ability, skill and enchantment.")
	entity.skills[_ax_skill] = 0
	_expect(Combat.format_attack_preview(entity) == "6-12",
			"A proficient skill level should raise the weapon preview.")

	var panel_scene: PackedScene = load(
			"res://scenes/hud/character_panel.tscn")
	var panel: HudCharacterPanel = panel_scene.instantiate() as HudCharacterPanel
	add_child(panel)
	await get_tree().process_frame
	panel.set_entity(entity)
	_expect(panel._attack_label.text == "ATK: 6-12",
			"The character panel should show the damage range preview.")
	panel.free()


func _test_multiple_natural_preview() -> void:
	var claw: NaturalAttackData = _make_natural(1, 6, 1, "STR", false)
	claw.strikes = 3
	var bite: NaturalAttackData = _make_natural(2, 4, 0, "STR", false)
	var entity: Entity = _make_entity(12, 10, [claw, bite])
	add_child(entity)
	await get_tree().process_frame
	# STR 12 (+1): claw 1d6+1 -> 3-8 (per strike, strikes not multiplied),
	# bite 2d4 -> 3-9.
	_expect(Combat.format_attack_preview(entity) == "3-8/3-9",
			"Multiple natural attacks should join with '/' per strike.")


func _test_melee_and_ranged_preview() -> void:
	var entity: Entity = _make_entity(16, 14, [])
	add_child(entity)
	await get_tree().process_frame
	entity.skills[_ax_skill] = 0
	var ax_item: Item = _make_scene_item(_ax_scene)
	var chakram_item: Item = _make_scene_item(_chakram_scene)
	entity.inventory = [ax_item, chakram_item]
	_expect(entity.equip(ax_item) == Entity.EquipResult.EQUIPPED
			and entity.equip(chakram_item) == Entity.EquipResult.EQUIPPED,
			"Ax and chakram fixtures should both equip.")
	# Melee ax: 1d7 +3 = 4-10. Ranged chakram: 1d8, DEX 14 (+2),
	# disc unskilled (-1) = 2-9.
	_expect(Combat.format_attack_preview(entity) == "4-10 | 2-9",
			"Melee and ranged entries should join with ' | '.")


func _test_bow_loadout_preview() -> void:
	var entity: Entity = _make_entity(10, 16, [])
	add_child(entity)
	await get_tree().process_frame
	var bow_item: Item = _make_scene_item(_bow_scene)
	var arrow_item: Item = _make_scene_item(_arrow_scene)
	entity.inventory = [bow_item, arrow_item]
	_expect(entity.equip(bow_item) == Entity.EquipResult.EQUIPPED
			and entity.equip(arrow_item) == Entity.EquipResult.EQUIPPED
			and Ranged.can_use(entity),
			"Bow and arrow fixtures should form a ranged loadout.")
	# Melee falls back to unarmed (1-1); arrow 1d6, DEX 16 (+3),
	# bow unskilled (-1) = 3-8.
	_expect(Combat.format_attack_preview(entity) == "1-1 | 3-8",
			"A bow loadout should preview the arrow's range as ranged.")


func _test_natural_ranged_preview() -> void:
	var claw: NaturalAttackData = _make_natural(1, 6, 0, "STR", false)
	var spit: NaturalAttackData = _make_natural(1, 4, 1, "DEX", true)
	var entity: Entity = _make_entity(10, 16, [claw, spit])
	add_child(entity)
	await get_tree().process_frame
	_expect(Combat.format_attack_preview(entity) == "1-6 | 5-8",
			"Natural ranged attacks should preview when no item loadout "
			+ "applies.")


func _test_negative_clamp_preview() -> void:
	var sting: NaturalAttackData = _make_natural(1, 4, -3, "STR", false)
	var entity: Entity = _make_entity(8, 10, [sting])
	add_child(entity)
	await get_tree().process_frame
	# STR 8 (-1) and bonus -3: both bounds clamp at zero.
	_expect(Combat.format_attack_preview(entity) == "0-0",
			"Damage bounds should clamp at the minimum-zero rule.")


func _make_entity(strength: int, dexterity: int,
		naturals: Array[NaturalAttackData]) -> Entity:
	var race: RaceData = RaceData.new()
	var body: BodyData = BodyData.new()
	body.anatomy = [_main_hand, _offhand, _quiver, _front_torso]
	race.body = body
	var abilities: AbilityScores = AbilityScores.new()
	for code: StringName in AbilityScores.CODES:
		abilities.set_score(code, 10)
	abilities.set_score(&"STR", strength)
	abilities.set_score(&"DEX", dexterity)
	var entity_data: EntityData = EntityData.new()
	entity_data.race = race
	entity_data.base_abilities = abilities
	entity_data.natural_attacks = naturals
	var entity: Entity = Entity.new()
	entity.data = entity_data
	var visual: Polygon2D = Polygon2D.new()
	visual.polygon = PackedVector2Array([
		Vector2(-8, -8), Vector2(8, -8), Vector2(8, 8), Vector2(-8, 8),
	])
	entity.add_child(visual)
	_created_entities.append(entity)
	return entity


func _make_plain_item(data: ItemData) -> Item:
	var item: Item = Item.new()
	item.data = data
	_created_items.append(item)
	return item


func _make_scene_item(item_scene: PackedScene) -> Item:
	var item: Item = item_scene.instantiate() as Item
	_created_items.append(item)
	return item


func _make_natural(dice: int, sides: int, bonus: int, ability: String,
		is_ranged: bool) -> NaturalAttackData:
	var natural: NaturalAttackData = NaturalAttackData.new()
	natural.damage_dice = dice
	natural.damage_sides = sides
	natural.damage_bonus = bonus
	natural.ability = ability
	natural.ranged = is_ranged
	return natural


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)
