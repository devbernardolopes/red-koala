extends Node

var failures: PackedStringArray = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	var main_hand: AnatomyData = load(
			"res://resources/bodyparts/shared/main_hand.tres")
	var offhand: AnatomyData = load(
			"res://resources/bodyparts/shared/offhand.tres")
	var quiver: AnatomyData = load(
			"res://resources/bodyparts/shared/quiver.tres")
	var bow_data: WeaponData = load("res://resources/items/weapons/bow.tres")
	var arrow_data: WeaponData = load("res://resources/items/weapons/arrow.tres")
	var explosive_arrow_data: WeaponData = load(
			"res://resources/items/weapons/explosive_arrow.tres")
	var race: RaceData = RaceData.new()
	race.body = BodyData.new()
	race.body.anatomy = [main_hand, offhand, quiver]
	# The CAN'T TAKE gate needs a take-capable part in this body. This slot
	# is in no item's equipped_on list, so equip choices stay unchanged.
	var take_slot: AnatomyData = AnatomyData.new()
	take_slot.id = &"test_take_slot"
	take_slot.can_take_items = true
	race.body.anatomy.append(take_slot)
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
	hud.set_ground([arrow_a])
	_expect(_panel_draws_item(hud.inventory_panel, arrow_a),
			"Inventory panel item visuals should ignore equipped-world visibility.")
	_expect(_panel_draws_item(hud.ground_panel, arrow_a),
			"Ground panel item visuals should ignore equipped-world visibility.")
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
	_expect(Ranged.can_use(entity),
			"Equipped explosive arrows should remain compatible with the bow.")

	var board: Board = Board.new()
	var actions: EntityActions = EntityActions.new()
	var ground: Node2D = Node2D.new()
	add_child(board)
	add_child(actions)
	add_child(ground)
	board.place(entity, Vector2i.ZERO)
	var auto_item_a: Item = _make_item(explosive_arrow_data)
	var auto_item_b: Item = _make_item(explosive_arrow_data)
	ground.add_child(auto_item_a)
	ground.add_child(auto_item_b)
	board.place(auto_item_a, Vector2i.RIGHT)
	board.place(auto_item_b, Vector2i.RIGHT)
	actions.begin_turn(entity)
	actions.board = board
	Journal.clear()
	_expect(actions.move(entity, Vector2i.RIGHT),
			"Moving onto a remembered item stack should succeed.")
	_expect(entity.pending_auto_slot_actions.size() == 1,
			"Entering a tile with matching items should schedule auto-take.")
	_expect(board.get_elements_at(Vector2i.RIGHT).has(auto_item_a),
			"Auto-take should not happen as part of the movement action.")
	actions.end_turn()
	actions.begin_turn(entity)
	actions.board = board
	_expect(actions.perform_pending_auto_slot_action(entity),
			"Auto-take should consume its own action.")
	_expect(actions.has_acted(),
			"Auto-take should use the current action opportunity.")
	_expect(entity.pending_auto_slot_actions[0].get("phase") == &"equip",
			"Auto-equip should remain queued after the separate take action.")
	_expect(entity.inventory.has(auto_item_a) and auto_item_a.quantity == 2
			and not auto_item_a.is_equipped,
			"Auto-take should transfer the full matching stack as one node.")
	_expect(Journal.entries.size() == 1 and Journal.entries[0].contains("x 2"),
			"Auto-taking a matching stack should produce one quantity journal entry.")
	actions.end_turn()
	actions.begin_turn(entity)
	actions.board = board
	Journal.clear()
	_expect(actions.perform_pending_auto_slot_action(entity),
			"Auto-equip should consume a separate action.")
	var equipped_projectiles: Array[Item] = (
			entity.get_equipped_items_in_slot(quiver))
	_expect(equipped_projectiles.size() == 3
			and equipped_projectiles.has(explosive_a)
			and equipped_projectiles.has(explosive_b)
			and equipped_projectiles.has(auto_item_a)
			and auto_item_a.quantity == 2,
			"Auto-equip should merge recovered items with the existing slot stack.")
	_expect(Journal.entries.size() == 1 and Journal.entries[0].contains("x 2"),
			"Equipping an identical inventory stack should create one journal entry.")
	_expect(Ranged.can_use(entity),
			"Recovered equipped projectiles should remain usable by the launcher.")

	actions.end_turn()
	actions.begin_turn(entity)
	actions.board = board
	_expect(actions.fire_ranged(entity, Vector2i.RIGHT),
			"Ranged fire should work on the next action opportunity after auto-equip.")
	_expect(actions.has_acted(),
			"Successful ranged fire should consume its action opportunity.")
	var equipped_after_shot: Array[Item] = (
			entity.get_equipped_items_in_slot(quiver).duplicate())
	actions.end_turn()
	for item: Item in equipped_after_shot:
		actions.begin_turn(entity)
		actions.board = board
		_expect(actions.equip(entity, item) == Entity.EquipResult.UNEQUIPPED,
				"Manually unequipping a stack member should succeed.")
		actions.end_turn()
	_expect(entity.get_auto_take_identities(quiver).is_empty(),
			"Manually emptying the slot should clear its remembered identity.")

	var empty_entity: Entity = _make_entity(entity_data)
	add_child(empty_entity)
	board.place(empty_entity, Vector2i(9, 0))
	_expect(empty_entity.get_auto_take_identities(quiver).is_empty(),
			"An entity that starts without an item should have no remembered identity.")

	var single_slot: AnatomyData = main_hand.duplicate() as AnatomyData
	single_slot.can_take_items = true
	single_slot.auto_take_and_equip_last_equipped = true
	single_slot.allow_multiple_of_the_same = false
	var single_slot_race: RaceData = RaceData.new()
	single_slot_race.body = BodyData.new()
	single_slot_race.body.anatomy = [single_slot]
	var single_slot_entity_data: EntityData = EntityData.new()
	single_slot_entity_data.race = single_slot_race
	var single_slot_entity: Entity = _make_entity(single_slot_entity_data)
	add_child(single_slot_entity)
	board.place(single_slot_entity, Vector2i(5, 0))
	var single_slot_weapon_data: WeaponData = (
			explosive_arrow_data.duplicate() as WeaponData)
	single_slot_weapon_data.equipped_on = [single_slot]
	var single_slot_item: Item = _make_item(single_slot_weapon_data)
	single_slot_entity.inventory = [single_slot_item]
	_expect(single_slot_entity.equip(single_slot_item)
			== Entity.EquipResult.EQUIPPED,
			"Single-slot test item should equip and establish remembered identity.")
	var single_ground_items: Array[Item] = []
	for item_index: int in 3:
		var ground_item: Item = _make_item(single_slot_weapon_data)
		ground.add_child(ground_item)
		board.place(ground_item, Vector2i(6, 0))
		single_ground_items.append(ground_item)
	actions.begin_turn(single_slot_entity)
	actions.board = board
	_expect(actions.move(single_slot_entity, Vector2i.RIGHT),
			"Moving onto a matching single-slot stack should succeed.")
	_expect(single_slot_entity.pending_auto_slot_actions.size() == 1,
			"A matching stack should schedule recovery for a single-item slot.")
	actions.end_turn()
	actions.begin_turn(single_slot_entity)
	actions.board = board
	_expect(actions.perform_pending_auto_slot_action(single_slot_entity),
			"Single-slot recovery should take one item as its own action.")
	var remaining_single_slot_items: int = 0
	for element: Base in board.get_elements_at(Vector2i(6, 0)):
		if element is Item and (element as Item).data == single_slot_weapon_data:
			remaining_single_slot_items += 1
	_expect(remaining_single_slot_items == 2,
			"Single-slot recovery should leave the rest of the stack on the ground.")
	actions.end_turn()
	actions.begin_turn(single_slot_entity)
	actions.board = board
	_expect(actions.perform_pending_auto_slot_action(single_slot_entity),
			"Single-slot recovery should equip its selected item as another action.")
	_expect(single_slot_entity.get_equipped_items_in_slot(single_slot) == [
			single_ground_items[0]],
			"Single-item slots should equip one recovered item.")
	_expect(not single_slot_item.is_equipped,
			"Equipping into an occupied single-item slot should substitute its prior item.")

	var item_after_clear: Item = _make_item(explosive_arrow_data)
	ground.add_child(item_after_clear)
	board.place(item_after_clear, Vector2i(2, 0))
	actions.end_turn()
	actions.begin_turn(entity)
	actions.board = board
	_expect(actions.move(entity, Vector2i.RIGHT),
			"Moving onto a ground item after clearing memory should succeed.")
	_expect(entity.pending_auto_slot_actions.is_empty(),
			"An empty slot with cleared memory should not auto-take an item.")
	_expect(board.get_elements_at(Vector2i(2, 0)).has(item_after_clear),
			"The unmatched ground item should remain on its tile.")

	# Launcher-required projectiles must not be selected as melee weapons,
	# even when their slot comes first in body order.
	var sword_data: WeaponData = load(
			"res://resources/items/weapons/long_sword.tres")
	var chakram_data: WeaponData = load(
			"res://resources/items/weapons/chakram.tres")
	var projectile_first_race: RaceData = RaceData.new()
	projectile_first_race.body = BodyData.new()
	projectile_first_race.body.anatomy = [quiver, main_hand, offhand]
	var projectile_first_entity_data: EntityData = EntityData.new()
	projectile_first_entity_data.race = projectile_first_race
	var projectile_first_entity: Entity = _make_entity(
			projectile_first_entity_data)
	add_child(projectile_first_entity)
	var melee_item: Item = _make_item(sword_data)
	var projectile_item: Item = _make_item(arrow_data)
	projectile_first_entity.inventory = [melee_item, projectile_item]
	_expect(projectile_first_entity.equip(projectile_item)
			== Entity.EquipResult.EQUIPPED,
			"Projectile-first test arrow should equip into the quiver.")
	_expect(projectile_first_entity.equip(melee_item)
			== Entity.EquipResult.EQUIPPED,
			"Projectile-first test sword should equip into the main hand.")
	var melee_profile: AttackProfile = Combat.attack_profile(
			projectile_first_entity)
	_expect(melee_profile.weapon == melee_item,
			("Launcher-required projectile ahead of a melee weapon "
					+ "in body order should not be selected."))
	_expect(not melee_profile.is_ranged,
			"Melee profile selected past a projectile should not be ranged.")

	var projectile_only_entity: Entity = _make_entity(
			projectile_first_entity_data)
	add_child(projectile_only_entity)
	var lone_projectile_item: Item = _make_item(arrow_data)
	projectile_only_entity.inventory = [lone_projectile_item]
	_expect(projectile_only_entity.equip(lone_projectile_item)
			== Entity.EquipResult.EQUIPPED,
			"Projectile-only test arrow should equip into the quiver.")
	var unarmed_profile: AttackProfile = Combat.attack_profile(
			projectile_only_entity)
	_expect(unarmed_profile.weapon == null,
			"Launcher-required projectile alone should fall back to unarmed.")
	_expect(unarmed_profile.damage_sides == 1
			and not unarmed_profile.is_ranged,
			"Unarmed fallback past a projectile should use the unarmed profile.")

	var thrown_entity: Entity = _make_entity(projectile_first_entity_data)
	add_child(thrown_entity)
	var thrown_item: Item = _make_item(chakram_data)
	thrown_entity.inventory = [thrown_item]
	_expect(thrown_entity.equip(thrown_item)
			== Entity.EquipResult.EQUIPPED,
			"Thrown test chakram should equip into the offhand.")
	var thrown_profile: AttackProfile = Combat.attack_profile(thrown_entity)
	_expect(thrown_profile.weapon == thrown_item,
			"Thrown ranged weapon without a launcher should remain selected.")
	_expect(thrown_profile.is_ranged,
			"Thrown ranged weapon profile should remain ranged.")

	# Items with several compatible slots fill a free one before displacing
	# anything already equipped.
	var left_finger: AnatomyData = load(
			"res://resources/bodyparts/flesh/left_finger.tres")
	var right_finger: AnatomyData = load(
			"res://resources/bodyparts/flesh/right_finger.tres")
	var fingers_race: RaceData = RaceData.new()
	fingers_race.body = BodyData.new()
	fingers_race.body.anatomy = [left_finger, right_finger, main_hand, offhand]
	var fingers_entity_data: EntityData = EntityData.new()
	fingers_entity_data.race = fingers_race
	var ring_data: ItemData = load(
			"res://resources/items/rings/ring_of_might.tres")
	var wand_data: ItemData = load(
			"res://resources/items/wands/wand_of_healing.tres")
	var fingers_entity: Entity = _make_entity(fingers_entity_data)
	add_child(fingers_entity)
	var ring_a: Item = _make_item(ring_data)
	var ring_b: Item = _make_item(ring_data)
	fingers_entity.inventory = [ring_a, ring_b]
	_expect(fingers_entity.get_equip_slot_choices(ring_a) == [
			left_finger, right_finger],
			"A ring should offer each compatible finger as an equip slot choice.")
	_expect(fingers_entity.equip(ring_a) == Entity.EquipResult.EQUIPPED,
			"The first ring should equip into a finger.")
	_expect(fingers_entity.get_equipped_items_in_slot(left_finger) == [ring_a],
			"The first ring should use the first free finger.")
	_expect(fingers_entity.equip(ring_b) == Entity.EquipResult.EQUIPPED,
			"The second ring should equip into the other free finger.")
	_expect(fingers_entity.get_equipped_items_in_slot(left_finger) == [ring_a]
			and fingers_entity.get_equipped_items_in_slot(right_finger) == [
					ring_b],
			"A second ring must use the free finger instead of displacing the "
			+ "first.")

	var preferred_entity: Entity = _make_entity(fingers_entity_data)
	add_child(preferred_entity)
	var ring_c: Item = _make_item(ring_data)
	var ring_d: Item = _make_item(ring_data)
	preferred_entity.inventory = [ring_c, ring_d]
	_expect(preferred_entity.equip(ring_c) == Entity.EquipResult.EQUIPPED,
			"The preferred-slot test ring should equip into a finger.")
	_expect(preferred_entity.equip(ring_d, false, right_finger)
			== Entity.EquipResult.EQUIPPED,
			"An explicit preferred slot should be used even when another "
			+ "finger is free.")
	_expect(preferred_entity.get_equipped_items_in_slot(right_finger) == [
			ring_d],
			"An explicit preferred slot should receive the item.")
	var ring_f: Item = _make_item(ring_data)
	preferred_entity.inventory.append(ring_f)
	_expect(preferred_entity.equip(ring_f, false, left_finger)
			== Entity.EquipResult.EQUIPPED
			and preferred_entity.get_equipped_items_in_slot(left_finger) == [
					ring_f]
			and not ring_c.is_equipped,
			"Choosing an occupied slot should displace its item.")

	var ring_e: Item = _make_item(ring_data)
	fingers_entity.inventory.append(ring_e)
	_expect(fingers_entity.equip(ring_e) == Entity.EquipResult.EQUIPPED,
			"A ring should still equip when every finger is taken.")
	_expect(fingers_entity.get_equipped_items_in_slot(left_finger) == [ring_e]
			and fingers_entity.get_equipped_items_in_slot(right_finger) == [
					ring_b]
			and not ring_a.is_equipped,
			"With every finger taken the new ring should displace the first "
			+ "candidate slot only.")

	var cursed_entity: Entity = _make_entity(fingers_entity_data)
	add_child(cursed_entity)
	var cursed_ring: Item = _make_item(ring_data)
	cursed_ring.mystic_modifier = Helper.MysticModifier.CURSED
	cursed_entity.inventory = [cursed_ring]
	_expect(cursed_entity.equip(cursed_ring) == Entity.EquipResult.EQUIPPED,
			"The cursed test ring should equip into the first finger.")
	var free_ring: Item = _make_item(ring_data)
	cursed_entity.inventory.append(free_ring)
	_expect(cursed_entity.equip(free_ring) == Entity.EquipResult.EQUIPPED,
			"A free finger should be chosen ahead of a cursed occupied one.")
	_expect(cursed_entity.get_equipped_items_in_slot(right_finger) == [
			free_ring],
			"The new ring should land on the free finger beside a cursed one.")

	var wand_entity: Entity = _make_entity(entity_data)
	add_child(wand_entity)
	var wand_a: Item = _make_item(wand_data)
	var wand_b: Item = _make_item(wand_data)
	wand_entity.inventory = [wand_a, wand_b]
	_expect(wand_entity.get_equip_slot_choices(wand_a).size() == 2,
			"A wand should offer both hands as equip slot choices.")
	_expect(wand_entity.equip(wand_a) == Entity.EquipResult.EQUIPPED
			and wand_entity.get_equipped_items_in_slot(main_hand) == [wand_a],
			"The first wand should equip into the first compatible hand.")
	_expect(wand_entity.equip(wand_b) == Entity.EquipResult.EQUIPPED
			and wand_entity.get_equipped_items_in_slot(offhand) == [wand_b],
			"A second wand should use the free hand instead of displacing the "
			+ "first.")

	var choice_entity: Entity = _make_entity(entity_data)
	add_child(choice_entity)
	var choice_bow: Item = _make_item(bow_data)
	var choice_sword: Item = _make_item(sword_data)
	choice_entity.inventory = [choice_bow, choice_sword]
	_expect(choice_entity.get_equip_slot_choices(choice_bow).is_empty(),
			"Items that require all of their slots should not offer a choice.")
	_expect(choice_entity.get_equip_slot_choices(choice_sword).is_empty(),
			"A single-slot item should not offer a slot choice.")
	_expect(fingers_entity.get_equip_slot_choices(ring_b).is_empty(),
			"An already equipped item should not offer a slot choice.")

	# Items with a separate EquippedVisual set swap polygon sets on equip:
	# the regular set shows everywhere except on a drawing slot, the
	# equipped set only on a drawing slot, and neither in the quiver.
	var visual_entity: Entity = _make_entity(entity_data)
	add_child(visual_entity)
	await get_tree().process_frame
	var gauntlet_like: Item = _make_item_with_equipped_visual(sword_data, true)
	var gauntlet_equipped_visual: Node2D = (
			gauntlet_like.get_node("EquippedVisual") as Node2D)
	var gauntlet_equipped_polygon: Polygon2D = (
			gauntlet_equipped_visual.get_child(0) as Polygon2D)
	add_child(gauntlet_like)
	await get_tree().process_frame
	_expect(gauntlet_like.polygon != null
			and gauntlet_like.polygon != gauntlet_equipped_polygon
			and gauntlet_like.polygon.visible,
			"Base.polygon should resolve to the regular visual, never into "
			+ "EquippedVisual, even when it is the first child.")
	_expect(not gauntlet_equipped_visual.visible,
			"EquippedVisual should be hidden while not equipped, regardless "
			+ "of its authored visibility.")
	remove_child(gauntlet_like)
	visual_entity.inventory = [gauntlet_like]
	_expect(visual_entity.equip(gauntlet_like) == Entity.EquipResult.EQUIPPED,
			"Item with EquippedVisual should equip into a drawing slot.")
	_expect(gauntlet_equipped_visual.visible
			and not gauntlet_like.polygon.visible,
			"Equipped in a drawing slot should show EquippedVisual and hide "
			+ "the regular visual.")
	var hud_visual: HudItemVisual = HudItemVisual.new()
	add_child(hud_visual)
	hud_visual.setup(gauntlet_like)
	var preview: Node2D = hud_visual.get_child(0) as Node2D
	_expect(preview != null and preview.get_child_count() == 1
			and (preview.get_child(0) as Polygon2D).visible,
			"HUD preview should contain only the regular polygons.")
	_expect(preview.scale.is_equal_approx(Vector2.ONE * 2.25),
			"HUD preview scale should be computed from the regular "
			+ "geometry alone.")
	_expect(preview.position.is_equal_approx(Vector2(12, 12)),
			"HUD preview should be centered on the regular geometry alone.")
	hud_visual.free()
	_expect(visual_entity.equip(gauntlet_like)
			== Entity.EquipResult.UNEQUIPPED,
			"Item with EquippedVisual should unequip from a drawing slot.")
	_expect(gauntlet_like.polygon.visible
			and not gauntlet_equipped_visual.visible,
			"Unequipping should restore the regular visual and hide "
			+ "EquippedVisual.")
	var quiver_ev_item: Item = _make_item_with_equipped_visual(arrow_data)
	var quiver_equipped_visual: Node2D = (
			quiver_ev_item.get_node("EquippedVisual") as Node2D)
	visual_entity.inventory.append(quiver_ev_item)
	_expect(visual_entity.equip(quiver_ev_item)
			== Entity.EquipResult.EQUIPPED,
			"Item with EquippedVisual should equip into the quiver.")
	_expect(not quiver_ev_item.polygon.visible
			and not quiver_equipped_visual.visible
			and quiver_ev_item.visible,
			"Equipped in a non-drawing slot should hide both visual sets "
			+ "without hiding the item root.")
	_expect(visual_entity.equip(quiver_ev_item)
			== Entity.EquipResult.UNEQUIPPED,
			"Item with EquippedVisual should unequip from the quiver.")
	_expect(quiver_ev_item.polygon.visible
			and not quiver_equipped_visual.visible,
			"Unequipping from the quiver should restore the regular visual.")

	# An entity kind with its own body replaces the race body entirely:
	# race-only slots stop accepting items, kind slots work everywhere.
	var overriding_body: BodyData = BodyData.new()
	overriding_body.anatomy = [offhand]
	var overriding_data: EntityData = EntityData.new()
	overriding_data.race = race
	overriding_data.body = overriding_body
	var overriding_entity: Entity = _make_entity(overriding_data)
	add_child(overriding_entity)
	_expect(overriding_entity.get_body() == overriding_body,
			"Entity body should replace the race body.")
	_expect(entity.get_body() == race.body,
			"Entity without its own body should inherit the race body.")
	var bodiless_race: RaceData = RaceData.new()
	var bodiless_data: EntityData = EntityData.new()
	bodiless_data.race = bodiless_race
	var bodiless_entity: Entity = _make_entity(bodiless_data)
	add_child(bodiless_entity)
	_expect(bodiless_entity.get_body() == null,
			"Entity with no body on kind or race should have no body.")
	var race_slot_data: WeaponData = arrow_data.duplicate() as WeaponData
	race_slot_data.equipped_on = [main_hand]
	var race_slot_item: Item = _make_item(race_slot_data)
	var kind_slot_data: WeaponData = sword_data.duplicate() as WeaponData
	kind_slot_data.equipped_on = [offhand]
	var kind_slot_item: Item = _make_item(kind_slot_data)
	overriding_entity.inventory = [race_slot_item, kind_slot_item]
	_expect(overriding_entity.equip(race_slot_item)
			== Entity.EquipResult.NO_BODY_PART,
			"Race-only slot should not accept items under an entity body.")
	_expect(overriding_entity.equip(kind_slot_item)
			== Entity.EquipResult.EQUIPPED,
			"Entity body slot should accept a matching item.")
	_expect(overriding_entity.get_equipped_items_in_slot(offhand) == [
			kind_slot_item],
			"Item should equip into the entity body's slot.")
	_expect(Combat.attack_profile(overriding_entity).weapon == kind_slot_item,
			"Combat should find the weapon through the entity body.")

	await get_tree().process_frame
	await get_tree().process_frame
	hud.free()
	for item: Item in [
			bow, arrow_a, arrow_b, explosive_a, explosive_b,
			auto_item_a, item_after_clear, single_slot_item,
			melee_item, projectile_item, lone_projectile_item, thrown_item,
			gauntlet_like, quiver_ev_item, ring_a, ring_b, ring_c, ring_d,
			ring_e, ring_f, cursed_ring, free_ring, wand_a, wand_b, choice_bow,
			choice_sword, race_slot_item, kind_slot_item]:
		if is_instance_valid(item):
			item.free()
	for item: Item in single_ground_items:
		if is_instance_valid(item):
			item.free()
	empty_entity.free()
	single_slot_entity.free()
	projectile_first_entity.free()
	projectile_only_entity.free()
	thrown_entity.free()
	visual_entity.free()
	fingers_entity.free()
	preferred_entity.free()
	cursed_entity.free()
	wand_entity.free()
	choice_entity.free()
	overriding_entity.free()
	bodiless_entity.free()
	ground.free()
	actions.free()
	board.free()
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


func _make_item(item_data: ItemData) -> Item:
	var item: Item = Item.new()
	item.data = item_data
	var visual: Polygon2D = Polygon2D.new()
	visual.polygon = PackedVector2Array([
		Vector2(-4, -4), Vector2(4, -4), Vector2(4, 4), Vector2(-4, 4),
	])
	item.add_child(visual)
	return item


## Like [_make_item], plus an `EquippedVisual` set authored far away from the
## regular one, so any leak of equipped geometry into bounds or previews is
## detectable. The equipped set is left at its default (visible) state.
func _make_item_with_equipped_visual(
		item_data: WeaponData,
		equipped_first: bool = false) -> Item:
	var item: Item = Item.new()
	item.data = item_data
	var equipped_visual: Node2D = Node2D.new()
	equipped_visual.name = "EquippedVisual"
	var equipped_polygon: Polygon2D = Polygon2D.new()
	equipped_polygon.polygon = PackedVector2Array([
		Vector2(100, 100), Vector2(116, 100), Vector2(116, 116),
		Vector2(100, 116),
	])
	equipped_visual.add_child(equipped_polygon)
	var visual: Polygon2D = Polygon2D.new()
	visual.polygon = PackedVector2Array([
		Vector2(-4, -4), Vector2(4, -4), Vector2(4, 4), Vector2(-4, 4),
	])
	item.add_child(equipped_visual if equipped_first else visual)
	item.add_child(visual if equipped_first else equipped_visual)
	return item


func _panel_draws_item(panel: HudPanel, item: Item) -> bool:
	var row_data: Array[Dictionary] = panel.get_rows()
	var rows_container: VBoxContainer = panel.get_node("%Body/%Rows")
	for index: int in row_data.size():
		var row_items: Variant = row_data[index].get("items")
		if (row_data[index].get("meta") != item
				and not (row_items is Array
						and (row_items as Array).has(item))):
			continue
		var row: HudItemRow = rows_container.get_child(index) as HudItemRow
		if not row:
			return false
		var visual: HudItemVisual = row.get_node("%Visual") as HudItemVisual
		if not visual or visual.get_child_count() == 0:
			return false
		var preview: Node2D = visual.get_child(0) as Node2D
		if not preview or preview.get_child_count() == 0:
			return false
		var polygon: Polygon2D = preview.get_child(0) as Polygon2D
		return is_instance_valid(polygon) and polygon.visible
	return false


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)
