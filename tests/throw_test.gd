extends Node

## Throwing: range formula, refusal gates, sources (ground, inventory,
## equipped), landing rules, never-an-attack guarantees, thrown-flight
## visuals, and the universe aim mode entered from the item menu.


class BonusEntity:
	extends Entity

	var strength_bonus_value: int = 0

	func get_strength_bonus() -> int:
		return strength_bonus_value


class CountingTurnManager:
	extends TurnManager

	var spent_actions: int = 0

	func on_player_action() -> void:
		if state == State.PLAYER and actions and actions.has_acted():
			spent_actions += 1


var failures: PackedStringArray = []
var _level: Level = null
var _board: Board = null
var _actions: EntityActions = null
var _thrower_data: EntityData = null
var _no_throw_data: EntityData = null
var _dagger_data: WeaponData = null
var _arrow_data: WeaponData = null
var _sword_data: WeaponData = null
var _gold_data: ItemData = null
var _main_hand: AnatomyData = null
var _offhand: AnatomyData = null
var _created_entities: Array[Entity] = []
var _created_items: Array[Item] = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_main_hand = load(
			"res://resources/bodyparts/shared/main_hand.tres") as AnatomyData
	_offhand = load(
			"res://resources/bodyparts/shared/offhand.tres") as AnatomyData
	var quiver: AnatomyData = load(
			"res://resources/bodyparts/shared/quiver.tres") as AnatomyData
	var right_hand: AnatomyData = load(
			"res://resources/bodyparts/flesh/right_hand.tres") as AnatomyData
	_dagger_data = load(
			"res://resources/items/weapons/dagger.tres") as WeaponData
	_arrow_data = load(
			"res://resources/items/weapons/arrow.tres") as WeaponData
	_sword_data = load(
			"res://resources/items/weapons/long_sword.tres") as WeaponData
	_gold_data = load(
			"res://resources/items/currencies/gold_piece.tres") as ItemData
	_expect(_main_hand != null and _offhand != null and quiver != null
			and right_hand != null and _dagger_data != null
			and _arrow_data != null and _sword_data != null
			and _gold_data != null,
			"Throw test content should load.")
	if (_main_hand and _offhand and quiver and right_hand and _dagger_data
			and _arrow_data and _sword_data and _gold_data):
		_thrower_data = _make_entity_data([_main_hand, _offhand, quiver,
			right_hand])
		_no_throw_data = _make_entity_data([_main_hand])
		_level = Level.new()
		_board = Board.new()
		_board.name = "Board"
		_level.add_child(_board)
		var items_node: Node2D = Node2D.new()
		items_node.name = "Items"
		_level.add_child(items_node)
		add_child(_level)
		_level.ensure_references()
		_actions = EntityActions.new()
		add_child(_actions)
		_test_range_table()
		_test_inventory_throw()
		_test_ground_throw()
		_test_equipped_throw()
		_test_entity_hit()
		_test_dead_entity_passed()
		_test_multi_tile_landing()
		_test_blockers_and_corners()
		_test_off_line_and_out_of_range()
		_test_refusals()
		await _test_arrow_flight_survival()
		_test_teleport_pad_landing()
		await _test_throw_aim()

	if is_instance_valid(_actions):
		_actions.free()
	if is_instance_valid(_level):
		_level.free()
	for entity: Entity in _created_entities:
		if is_instance_valid(entity):
			entity.free()
	for item: Item in _created_items:
		if is_instance_valid(item):
			item.free()
	Journal.speaker = null
	if failures.is_empty():
		print("Throw tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _label_universe() -> Universe:
	var universe: Universe = Universe.new()
	universe.active_level = _level
	return universe


func _test_range_table() -> void:
	var actor: Entity = _make_thrower("Aria", Vector2i(0, 0))
	_expect(Throwing.get_range(actor, _weighted_item(_dagger_data, 10.0)) == 10,
			"STR 10 with 10 kg should reach 10.")
	_expect(Throwing.get_range(actor, _weighted_item(_dagger_data, 50.0)) == 2,
			"STR 10 with 50 kg should reach 2.")
	_expect(Throwing.get_range(actor, _weighted_item(_dagger_data, 100.0)) == 1,
			"STR 10 with 100 kg should reach 1.")
	_expect(Throwing.get_range(actor, _weighted_item(_dagger_data, 1.0)) == 20,
			"STR 10 with 1 kg should clamp to 20.")
	_expect(Throwing.get_range(actor, _weighted_item(_dagger_data, 0.0)) == 20,
			"A weightless item should reach 20.")
	_expect(Throwing.get_range(actor, _weighted_item(_dagger_data, 1000.0)) == 1,
			"Range should clamp at the minimum of 1.")
	var bonus_actor: BonusEntity = _make_thrower("Bruno", Vector2i(2, 0),
			false, true, 1, true) as BonusEntity
	bonus_actor.strength_bonus_value = 5
	_expect(Throwing.get_range(bonus_actor,
				_weighted_item(_dagger_data, 10.0)) == 15,
			"Effective STR 15 with 10 kg should reach 15.")
	_expect(Throwing.item_weight(_weighted_item(_dagger_data, 3.5)) == 3.5
			and Throwing.item_weight(Item.new()) == 0.0,
			"Item weight should come from item data, else 0.")


func _test_inventory_throw() -> void:
	var actor: Entity = _make_thrower("Aria", Vector2i(0, 20))
	var dagger: Item = _make_item(_dagger_data)
	actor.inventory = [dagger]
	_begin(actor)
	Journal.clear()
	_expect(_actions.throw_item(actor, dagger, Vector2i(3, 20)),
			"Throwing a carried dagger should succeed.")
	_expect(_actions.has_acted()
			and _actions.last_cost == TurnManager.ACTION_COST,
			"A throw should spend exactly one action.")
	_expect(not actor.inventory.has(dagger)
			and _board.get_origin(dagger) == Vector2i(3, 20),
			"The thrown dagger should leave the inventory and land on "
			+ "the target tile.")
	_expect(Journal.entries == ["Aria threw the Dagger."],
			"A throw should journal only the throw.")
	_expect(_actions.last_throw.get("landing") == Vector2i(3, 20)
			and _actions.last_throw.get("hit") == null
			and _actions.last_throw.get("item") == dagger,
			"Last throw should record item, no hit and landing.")


func _test_ground_throw() -> void:
	var actor: Entity = _make_thrower("Aria", Vector2i(0, 40))
	var first: Item = _make_item(_dagger_data)
	var second: Item = _make_item(_dagger_data)
	_board.place(first, Vector2i(0, 40))
	_board.place(second, Vector2i(0, 40))
	_begin(actor)
	Journal.clear()
	_expect(_actions.throw_item(actor, first, Vector2i(2, 40)),
			"Throwing a ground item should succeed.")
	_expect(_actions.has_acted()
			and _board.get_origin(first) == Vector2i(2, 40)
			and _board.get_elements_at(Vector2i(0, 40)).has(second)
			and not actor.inventory.has(second),
			"Only the thrown unit should move; its stack mate stays.")


func _test_equipped_throw() -> void:
	var actor: Entity = _make_thrower("Aria", Vector2i(0, 60))
	var sword: Item = _make_item(_sword_data)
	actor.inventory = [sword]
	_equip_direct(actor, _main_hand, sword)
	_equip_direct(actor, _offhand, sword)
	_begin(actor)
	Journal.clear()
	_expect(_actions.throw_item(actor, sword, Vector2i(2, 60)),
			"Throwing an equipped item should succeed.")
	_expect(_actions.has_acted()
			and not sword.is_equipped
			and actor.get_equipped_items_in_slot(_main_hand).is_empty()
			and actor.get_equipped_items_in_slot(_offhand).is_empty()
			and not actor.inventory.has(sword)
			and _board.get_origin(sword) == Vector2i(2, 60),
			"A thrown equipped item should unequip every slot and land "
			+ "on the target tile.")


func _test_entity_hit() -> void:
	var actor: Entity = _make_thrower("Aria", Vector2i(0, 80))
	var target: Entity = _make_thrower("Goblin", Vector2i(2, 80), false, false)
	target.max_hit_points = 50
	target.hit_points = 50
	var dagger: Item = _make_item(_dagger_data)
	actor.inventory = [dagger]
	var team_before: Helper.EntityTeam = target.team
	var xp_before: int = actor.xp
	_begin(actor)
	Journal.clear()
	_expect(_actions.throw_item(actor, dagger, Vector2i(4, 80)),
			"Throwing past a creature should succeed.")
	_expect(_board.get_origin(dagger) == Vector2i(2, 80)
			and _actions.last_throw.get("hit") == target
			and _actions.last_throw.get("landing") == Vector2i(2, 80),
			"The item should land on the first living entity hit.")
	_expect(target.hit_points == 50 and target.team == team_before
			and actor.xp == xp_before and target.xp == 0
			and not target.is_dead and not _actions.last_attack_killed,
			"A throw is never an attack: no damage, aggro, death or XP.")


func _test_dead_entity_passed() -> void:
	var actor: Entity = _make_thrower("Aria", Vector2i(0, 100))
	var corpse_like: Entity = _make_thrower("Casualty", Vector2i(2, 100),
			false, false)
	corpse_like.is_dead = true
	var dagger: Item = _make_item(_dagger_data)
	actor.inventory = [dagger]
	_begin(actor)
	Journal.clear()
	_expect(_actions.throw_item(actor, dagger, Vector2i(4, 100)),
			"Throwing over a dead entity should succeed.")
	_expect(_board.get_origin(dagger) == Vector2i(4, 100)
			and _actions.last_throw.get("hit") == null,
			"A dead entity is not hit; the item lands on the target tile.")


func _test_multi_tile_landing() -> void:
	var actor: Entity = _make_thrower("Aria", Vector2i(6, 120))
	var big: Entity = _make_thrower("Big", Vector2i(3, 120), false, false, 2)
	var dagger: Item = _make_item(_dagger_data)
	actor.inventory = [dagger]
	_begin(actor)
	Journal.clear()
	_expect(_actions.throw_item(actor, dagger, Vector2i(0, 120)),
			"Throwing at a multi-tile entity should succeed.")
	_expect(_board.get_origin(dagger) == Vector2i(4, 120)
			and _actions.last_throw.get("hit") == big,
			"The item should land on the footprint cell first met.")


func _test_blockers_and_corners() -> void:
	# Adjacent blocker: lands back on the thrower's tile.
	var actor_a: Entity = _make_thrower("Aria", Vector2i(0, 140))
	_make_crate(Vector2i(1, 140))
	var dagger_a: Item = _make_item(_dagger_data)
	actor_a.inventory = [dagger_a]
	_begin(actor_a)
	_expect(_actions.throw_item(actor_a, dagger_a, Vector2i(3, 140)),
			"Throwing at an adjacent block should succeed.")
	_expect(_board.get_origin(dagger_a) == Vector2i(0, 140),
			"An adjacent block should land the item at the thrower's feet.")
	# Far blocker: lands on the tile before it.
	var actor_b: Entity = _make_thrower("Bruno", Vector2i(0, 160))
	_make_crate(Vector2i(3, 160))
	var dagger_b: Item = _make_item(_dagger_data)
	actor_b.inventory = [dagger_b]
	_begin(actor_b)
	_expect(_actions.throw_item(actor_b, dagger_b, Vector2i(6, 160)),
			"Throwing past a far block should succeed.")
	_expect(_board.get_origin(dagger_b) == Vector2i(2, 160),
			"A far block should land the item on the tile before it.")
	# Diagonal corner cutting: blocked orthogonal tile stops the trace.
	var actor_c: Entity = _make_thrower("Cato", Vector2i(0, 180))
	_make_crate(Vector2i(1, 180))
	var dagger_c: Item = _make_item(_dagger_data)
	actor_c.inventory = [dagger_c]
	_begin(actor_c)
	_expect(_actions.throw_item(actor_c, dagger_c, Vector2i(3, 183)),
			"A diagonal throw into a blocked corner should succeed.")
	_expect(_board.get_origin(dagger_c) == Vector2i(0, 180),
			"Diagonal corner cutting should stop the throw at the feet.")


func _test_off_line_and_out_of_range() -> void:
	var actor: Entity = _make_thrower("Aria", Vector2i(0, 200))
	var dagger: Item = _make_item(_dagger_data)
	actor.inventory = [dagger]
	_begin(actor)
	Journal.clear()
	_expect(not _actions.throw_item(actor, dagger, Vector2i(2, 201)),
			"An off-line target should be rejected.")
	_expect(not _actions.has_acted() and actor.inventory.has(dagger)
			and Journal.entries.is_empty(),
			"An off-line rejection should spend nothing and journal nothing.")
	var heavy: Item = _weighted_item(_dagger_data, 100.0)
	actor.inventory.append(heavy)
	_begin(actor)
	Journal.clear()
	_expect(Throwing.get_range(actor, heavy) == 1
			and not _actions.throw_item(actor, heavy, Vector2i(2, 200)),
			"An out-of-range target should be rejected.")
	_expect(not _actions.has_acted() and actor.inventory.has(heavy),
			"An out-of-range rejection should spend nothing.")


func _test_refusals() -> void:
	var label_universe: Universe = _label_universe()
	# No throw-capable part.
	var no_throw_actor: Entity = _make_thrower("Clumsy", Vector2i(0, 220),
			true)
	var dagger_a: Item = _make_item(_dagger_data)
	no_throw_actor.inventory = [dagger_a]
	_begin(no_throw_actor)
	Journal.clear()
	var labels_before: int = _label_count(_level)
	_expect(not _actions.throw_item(no_throw_actor, dagger_a, Vector2i(2, 220)),
			"An entity without a throw part should be refused.")
	_expect(not _actions.has_acted()
			and no_throw_actor.inventory.has(dagger_a)
			and _label_count(_level) == labels_before + 1
			and _last_label_text(_level) == "CAN'T THROW"
			and _journal_has("can't throw"),
			"CAN'T THROW should label and journal without spending a turn.")
	# Levitating: ground refused with CAN'T REACH, inventory allowed.
	var levitator: Entity = _make_thrower("Hoverer", Vector2i(0, 240))
	levitator.add_property(_make_property(&"levitation"))
	var ground_dagger: Item = _make_item(_dagger_data)
	_board.place(ground_dagger, Vector2i(0, 240))
	var carried_dagger: Item = _make_item(_dagger_data)
	levitator.inventory = [carried_dagger]
	_begin(levitator)
	Journal.clear()
	labels_before = _label_count(_level)
	_expect(not _actions.throw_item(levitator, ground_dagger, Vector2i(2, 240)),
			"A levitator throwing from the ground should be refused.")
	_expect(not _actions.has_acted()
			and _last_label_text(_level) == "CAN'T REACH"
			and _journal_has("can't reach"),
			"A levitating ground throw should label CAN'T REACH.")
	_begin(levitator)
	_expect(_actions.throw_item(levitator, carried_dagger, Vector2i(2, 240)),
			"A levitator should still throw from its inventory.")
	# Too heavy, plus silent validation.
	var heavy_actor: Entity = _make_thrower("Weakling", Vector2i(0, 260))
	var threshold: float = (
			Encumbrance.TOO_HEAVY_RATIO * heavy_actor.get_carry_capacity())
	var heavy: Item = _weighted_item(_dagger_data, threshold + 1.0)
	heavy_actor.inventory = [heavy]
	_begin(heavy_actor)
	Journal.clear()
	labels_before = _label_count(_level)
	_expect(not _actions.throw_item(heavy_actor, heavy, Vector2i(1, 260)),
			"A too-heavy item should be refused even at range 1.")
	_expect(not _actions.has_acted()
			and heavy_actor.inventory.has(heavy)
			and _last_label_text(_level) == "TOO HEAVY"
			and _journal_has("too heavy"),
			"TOO HEAVY should label and journal without spending a turn.")
	_begin(heavy_actor)
	Journal.clear()
	labels_before = _label_count(_level)
	_expect(not _actions.validate_throw(heavy_actor, heavy, false)
			and _label_count(_level) == labels_before
			and Journal.entries.is_empty(),
			"Silent validation should refuse without label or journal.")
	# Cursed equipped item: refused at removal, journal only, no label.
	var cursed_actor: Entity = _make_thrower("Bound", Vector2i(0, 280))
	var cursed_sword: Item = _make_item(_sword_data)
	cursed_sword.mystic_modifier = Helper.MysticModifier.CURSED
	cursed_actor.inventory = [cursed_sword]
	_equip_direct(cursed_actor, _main_hand, cursed_sword)
	_equip_direct(cursed_actor, _offhand, cursed_sword)
	_begin(cursed_actor)
	Journal.clear()
	labels_before = _label_count(_level)
	_expect(not _actions.throw_item(cursed_actor, cursed_sword, Vector2i(2, 280)),
			"Throwing a cursed equipped item should be refused.")
	_expect(not _actions.has_acted()
			and cursed_sword.is_equipped
			and cursed_actor.inventory.has(cursed_sword)
			and _label_count(_level) == labels_before
			and _journal_has("could not remove"),
			"A cursed refusal should journal removal refusal, label "
			+ "nothing and spend no turn.")
	# Invalid source: another tile's ground item.
	var far_actor: Entity = _make_thrower("Far", Vector2i(0, 300))
	var far_item: Item = _make_item(_dagger_data)
	_board.place(far_item, Vector2i(5, 300))
	_begin(far_actor)
	Journal.clear()
	labels_before = _label_count(_level)
	_expect(not _actions.validate_throw(far_actor, far_item)
			and _label_count(_level) == labels_before
			and Journal.entries.is_empty(),
			"An item on another tile should validate false silently.")
	# Multi-tile throwers are not supported yet.
	var big_actor: Entity = _make_thrower("Huge", Vector2i(0, 320), false,
			true, 2)
	var big_dagger: Item = _make_item(_dagger_data)
	big_actor.inventory = [big_dagger]
	_begin(big_actor)
	Journal.clear()
	labels_before = _label_count(_level)
	_expect(not _actions.throw_item(big_actor, big_dagger, Vector2i(3, 320))
			and not _actions.has_acted()
			and _label_count(_level) == labels_before,
			"A multi-tile thrower should be refused silently for now.")
	label_universe.free()


func _test_arrow_flight_survival() -> void:
	var actor: Entity = _make_thrower("Archer", Vector2i(0, 340))
	var arrow: Item = _weighted_item(_arrow_data, _arrow_data.weight)
	(arrow.data as WeaponData).gets_destroyed = true
	actor.inventory = [arrow]
	_begin(actor)
	Journal.clear()
	_expect(_actions.throw_item(actor, arrow, Vector2i(2, 340)),
			"Throwing an arrow should succeed.")
	_expect(is_instance_valid(arrow)
			and _board.get_origin(arrow) == Vector2i(2, 340),
			"A thrown arrow should land on the floor.")
	var visual: Polygon2D = arrow.polygon
	var from_world: Vector2 = _level.to_global(Board.tile_to_world(Vector2i(0, 340)))
	var to_world: Vector2 = _level.to_global(Board.tile_to_world(Vector2i(2, 340)))
	arrow.play_thrown_flight(from_world, to_world)
	await get_tree().create_timer(0.3).timeout
	_expect(is_instance_valid(arrow)
			and _board.get_origin(arrow) == Vector2i(2, 340)
			and visual != null and visual.position == Vector2.ZERO,
			"A thrown arrow must survive its flight finishing intact, "
			+ "with board position and visuals restored.")


func _test_teleport_pad_landing() -> void:
	var actor: Entity = _make_thrower("Aria", Vector2i(0, 360))
	var pad_a: TeleportPad = TeleportPad.new()
	_level.add_child(pad_a)
	_board.place(pad_a, Vector2i(3, 360))
	var pad_b: TeleportPad = TeleportPad.new()
	_level.add_child(pad_b)
	_board.place(pad_b, Vector2i(8, 360))
	pad_a.destination = pad_b
	var dagger: Item = _make_item(_dagger_data)
	actor.inventory = [dagger]
	_begin(actor)
	Journal.clear()
	_expect(_actions.throw_item(actor, dagger, Vector2i(3, 360)),
			"Throwing onto a teleport pad should succeed.")
	_expect(_board.get_origin(dagger) == Vector2i(3, 360),
			"A thrown item landing on a pad should rest on it: pads no "
			+ "longer teleport items on arrival.")


func _test_throw_aim() -> void:
	var hud_scene: PackedScene = load("res://scenes/hud/hud.tscn")
	var hud: Hud = hud_scene.instantiate() as Hud
	_expect(hud != null, "HUD scene should instantiate for aim tests.")
	if not hud:
		return
	add_child(hud)
	await get_tree().process_frame
	await get_tree().process_frame

	var universe: Universe = Universe.new()
	var turn_manager: CountingTurnManager = CountingTurnManager.new()
	turn_manager.actions = _actions
	var actor: Entity = _make_thrower("AimArcher", Vector2i(0, 400))
	universe.hud = hud
	universe.turn_manager = turn_manager
	universe.active_level = _level
	universe.current_player_entity = actor
	hud.item_menu_requested.connect(universe._on_item_menu_requested)
	hud.choice_activated.connect(universe._on_choice_activated)

	var sword: Item = _weighted_item(_sword_data, 10.0)
	var dagger_a: Item = _make_item(_dagger_data)
	var dagger_b: Item = _make_item(_dagger_data)
	actor.inventory = [sword, dagger_a, dagger_b]
	hud.inventory_panel.set_collapsed(false)
	hud.ground_panel.set_collapsed(false)
	hud.set_inventory(actor.inventory, sword, actor)
	hud.set_ground([])
	await _wait_for_layout()

	# Menu Throw enters aim with the full trace highlighted.
	_begin_aim_turn(turn_manager, actor)
	_right_click(hud, _row_center(hud.inventory_panel, sword))
	_expect(_panel_metas(hud.action_panel)
			== [&"equip", &"drop", &"throw", &"info", &"cancel"],
			"The sword menu should append Throw and Info before Cancel.")
	universe._on_choice_activated(&"throw")
	var expected_tiles: int = Throwing.get_range(actor, sword) * 8
	_expect(universe.aim_controller.is_active()
			and universe.aim_controller.get_kind() == AimController.Kind.THROW
			and universe.aim_controller.get_throw_item() == sword
			and universe.aim_controller.get_valid_tiles().size()
					== expected_tiles
			and _visible_overlay_count(universe) == expected_tiles,
			"Menu Throw should enter aim highlighting every trace tile.")
	# Clicking a highlighted tile throws there and spends the turn.
	var spent_before: int = turn_manager.spent_actions
	universe.aim_controller.handle_click(Vector2i(3, 400))
	_expect(turn_manager.spent_actions == spent_before + 1
			and _board.get_origin(sword) == Vector2i(3, 400)
			and not actor.inventory.has(sword)
			and not universe.aim_controller.is_active()
			and universe.aim_controller.get_throw_item() == null,
			"Clicking a highlighted tile should throw there, spend the "
			+ "turn and leave aim.")
	# Keyboard direction throws at full trace distance.
	_begin_aim_turn(turn_manager, actor)
	universe.aim_controller.start_throw(actor, dagger_a, &"inventory")
	_expect(universe.aim_controller.is_active()
			and bool(universe.aim_controller.resolve_direction(
					Vector2i.RIGHT)[0]),
			"Throw aim should register the eight directions for keyboard.")
	spent_before = turn_manager.spent_actions
	universe.aim_controller.fire_direction(Vector2i.RIGHT)
	var full_range: int = Throwing.get_range(actor, dagger_a)
	_expect(_board.get_origin(dagger_a) == Vector2i(full_range, 400)
			and turn_manager.spent_actions == spent_before + 1
			and not universe.aim_controller.is_active(),
			"A direction input should throw at full reachable distance.")
	# Clicking outside the highlights cancels aim doing nothing.
	_begin_aim_turn(turn_manager, actor)
	universe.aim_controller.start_throw(actor, dagger_b, &"inventory")
	spent_before = turn_manager.spent_actions
	universe.aim_controller.handle_click(Vector2i(9, 401))
	_expect(not universe.aim_controller.is_active()
			and actor.inventory.has(dagger_b)
			and turn_manager.spent_actions == spent_before,
			"Clicking a non-highlighted tile should cancel aim doing "
			+ "nothing.")
	# Ground stack menu throws exactly one item.
	var gold_a: Item = _make_item(_gold_data)
	var gold_b: Item = _make_item(_gold_data)
	_board.place(gold_a, Vector2i(0, 400))
	_board.place(gold_b, Vector2i(0, 400))
	hud.set_ground([gold_a, gold_b])
	await _wait_for_layout()
	_begin_aim_turn(turn_manager, actor)
	_right_click(hud, _row_center(hud.ground_panel, gold_a))
	_expect(_panel_metas(hud.action_panel)
			== [&"take", &"throw", &"info", &"cancel"],
			"The ground menu should list Take, Throw, Info, Cancel.")
	universe._on_choice_activated(&"throw")
	var thrown_gold: Item = universe.aim_controller.get_throw_item()
	var kept_gold: Item = gold_b if thrown_gold == gold_a else gold_a
	spent_before = turn_manager.spent_actions
	universe.aim_controller.handle_click(Vector2i(0, 402))
	_expect(_board.get_origin(thrown_gold) == Vector2i(0, 402)
			and _board.get_origin(kept_gold) == Vector2i(0, 400)
			and turn_manager.spent_actions == spent_before + 1,
			"Ground-menu Throw should throw exactly one stack item.")
	# A refused menu Throw labels immediately and never enters aim.
	var no_throw_actor: Entity = _make_thrower("Clumsy", Vector2i(30, 400),
			true)
	var dagger_c: Item = _make_item(_dagger_data)
	no_throw_actor.inventory = [dagger_c]
	universe.current_player_entity = no_throw_actor
	hud.set_inventory(no_throw_actor.inventory, dagger_c, no_throw_actor)
	await _wait_for_layout()
	_begin_aim_turn(turn_manager, no_throw_actor)
	Journal.clear()
	var labels_before: int = _label_count(_level)
	spent_before = turn_manager.spent_actions
	_right_click(hud, _row_center(hud.inventory_panel, dagger_c))
	universe._on_choice_activated(&"throw")
	_expect(not universe.aim_controller.is_active()
			and turn_manager.spent_actions == spent_before
			and no_throw_actor.inventory.has(dagger_c)
			and _label_count(_level) == labels_before + 1
			and _last_label_text(_level) == "CAN'T THROW",
			"A refused menu Throw should label CAN'T THROW and not aim.")

	hud.free()
	universe.free()
	turn_manager.free()


func _make_entity_data(body_parts: Array[AnatomyData]) -> EntityData:
	var race: RaceData = RaceData.new()
	race.body = BodyData.new()
	race.body.anatomy = body_parts
	var abilities: AbilityScores = AbilityScores.new()
	abilities.strength = 10
	var entity_data: EntityData = EntityData.new()
	entity_data.race = race
	entity_data.base_abilities = abilities
	return entity_data


func _make_thrower(entity_name: String, origin: Vector2i,
		no_throw: bool = false, playable: bool = true,
		tile_size_value: int = 1, use_bonus: bool = false) -> Entity:
	var entity: Entity = BonusEntity.new() if use_bonus else Entity.new()
	entity.data = _no_throw_data if no_throw else _thrower_data
	entity.display_name = entity_name
	entity.is_playable = playable
	entity.walkable = false
	entity.tile_size = tile_size_value
	_level.add_child(entity)
	_board.place(entity, origin)
	_created_entities.append(entity)
	return entity


func _make_item(item_data: ItemData) -> Item:
	var item: Item = Item.new()
	item.data = item_data
	_level.items_node.add_child(item)
	_created_items.append(item)
	return item


func _weighted_item(source_data: ItemData, weight_kg: float) -> Item:
	var duplicate_data: ItemData = source_data.duplicate() as ItemData
	duplicate_data.weight = weight_kg
	return _make_item(duplicate_data)


func _make_crate(at_tile: Vector2i) -> Crate:
	var crate: Crate = Crate.new()
	crate.pushable = true
	crate.walkable = false
	_level.add_child(crate)
	_board.place(crate, at_tile)
	return crate


func _equip_direct(entity: Entity, part: AnatomyData, item: Item) -> void:
	var slot_items: Array = entity.equipment.get(part, [])
	slot_items.append(item)
	entity.equipment[part] = slot_items
	item.is_equipped = true
	if not entity.inventory.has(item):
		entity.inventory.append(item)


func _begin(actor: Entity) -> void:
	_actions.begin_turn(actor)
	_actions.board = _board


func _begin_aim_turn(turn_manager: CountingTurnManager, actor: Entity) -> void:
	_actions.begin_turn(actor)
	_actions.board = _board
	turn_manager.state = TurnManager.State.PLAYER
	turn_manager.current_actor = actor


func _right_click(hud: Hud, position: Vector2) -> void:
	var event: InputEventMouseButton = InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_RIGHT
	event.pressed = true
	event.position = position
	hud._input(event)


func _row_center(panel: HudPanel, item: Item) -> Vector2:
	var rows: Array[Dictionary] = panel.get_rows()
	for index: int in rows.size():
		var row_items: Variant = rows[index].get("items")
		if (rows[index].get("meta") == item
				or (row_items is Array and (row_items as Array).has(item))):
			return panel._row_nodes[index].get_global_rect().get_center()
	return Vector2(-9999, -9999)


func _panel_metas(panel: HudPanel) -> Array[StringName]:
	var result: Array[StringName] = []
	for row: Dictionary in panel.get_rows():
		result.append(row.get("meta"))
	return result


func _visible_overlay_count(universe: Universe) -> int:
	var result: int = 0
	for overlay: MouseTileOverlay in universe.aim_controller._throw_overlays:
		if overlay.visible:
			result += 1
	return result


func _make_property(property_id: StringName) -> PropertyData:
	var property: PropertyData = PropertyData.new()
	property.id = property_id
	property.name = String(property_id).capitalize()
	return property


func _label_count(the_level: Level) -> int:
	var result: int = 0
	for child: Node in the_level.get_children():
		if child is FloatingLabel:
			result += 1
	return result


func _last_label_text(the_level: Level) -> String:
	var result: String = ""
	for child: Node in the_level.get_children():
		if child is FloatingLabel:
			var label: Label = child.get_node_or_null("Label") as Label
			if label:
				result = label.text
	return result


func _journal_has(text: String) -> bool:
	for entry: String in Journal.entries:
		if entry.to_lower().contains(text.to_lower()):
			return true
	return false


func _wait_for_layout() -> void:
	for _frame: int in 4:
		await get_tree().process_frame


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
