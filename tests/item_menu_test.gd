extends Node

## Right-click item Action menu: choices come from ItemActions per source
## and context, HUD right-clicks open the menu through the universe, and
## resolving a choice dispatches to the existing actions, spending a turn
## only when the action actually acted.

class MenuActionRecorder:
	extends EntityActions

	var calls: Array[StringName] = []
	var equip_items: Array[Item] = []
	var equip_slots: Array[AnatomyData] = []
	var take_item_lists: Array[Array] = []
	var take_amount_items: Array[Item] = []
	var take_amounts: Array[int] = []
	var drop_amounts: Array[int] = []
	var succeeds: bool = true
	var acted: bool = false

	func take_stack(_actor: Entity, items: Array[Item]) -> bool:
		calls.append(&"take")
		take_item_lists.append(items.duplicate())
		acted = succeeds
		return succeeds

	func take_amount(_actor: Entity, item: Item, amount: int) -> bool:
		calls.append(&"take_amount")
		take_amount_items.append(item)
		take_amounts.append(amount)
		acted = succeeds
		return succeeds

	func drink(_actor: Entity, _item: Item) -> bool:
		calls.append(&"drink")
		acted = succeeds
		return succeeds

	func read(_actor: Entity, _item: Item) -> bool:
		calls.append(&"read")
		acted = succeeds
		return succeeds

	func drop(_actor: Entity, _item: Item, _amount: int = -1) -> bool:
		calls.append(&"drop")
		drop_amounts.append(_amount)
		acted = succeeds
		return succeeds

	func equip(_actor: Entity, _item: Item,
			preferred_slot: AnatomyData = null,
			_merge_matching_equipped_stack: bool = false) -> Entity.EquipResult:
		calls.append(&"equip")
		equip_items.append(_item)
		equip_slots.append(preferred_slot)
		if succeeds:
			acted = true
			return Entity.EquipResult.EQUIPPED
		acted = false
		return Entity.EquipResult.REFUSED_CURSED

	func has_acted() -> bool:
		return acted


class CountingTurnManager:
	extends TurnManager

	var spent_actions: int = 0

	func on_player_action() -> void:
		if state == State.PLAYER and actions and actions.has_acted():
			spent_actions += 1


var failures: PackedStringArray = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	await _test_item_menu()
	if failures.is_empty():
		print("Item menu tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _test_item_menu() -> void:
	var potion_data: ConsumableData = load(
			"res://resources/items/potions/potion_of_speed.tres") as ConsumableData
	var book_data: BookData = load(
			"res://resources/items/books/book_of_healing.tres") as BookData
	var scroll_data: ScrollData = load(
			"res://resources/items/scrolls/scroll_of_healing.tres") as ScrollData
	var sword_data: WeaponData = load(
			"res://resources/items/weapons/long_sword.tres") as WeaponData
	var ring_data: ItemData = load(
			"res://resources/items/rings/ring_of_might.tres") as ItemData
	var gold_data: ItemData = load(
			"res://resources/items/currencies/gold_piece.tres") as ItemData
	_expect(potion_data != null and book_data != null and scroll_data != null
			and sword_data != null and ring_data != null and gold_data != null,
			"Menu test content should load.")
	if (not potion_data or not book_data or not scroll_data or not sword_data
			or not ring_data or not gold_data):
		return

	var left_finger: AnatomyData = load(
			"res://resources/bodyparts/flesh/left_finger.tres")
	var right_finger: AnatomyData = load(
			"res://resources/bodyparts/flesh/right_finger.tres")
	var main_hand: AnatomyData = load(
			"res://resources/bodyparts/shared/main_hand.tres")
	var race: RaceData = RaceData.new()
	race.body = BodyData.new()
	race.body.anatomy = [left_finger, right_finger, main_hand]
	var actor_data: EntityData = EntityData.new()
	actor_data.race = race
	var actor: Entity = Entity.new()
	actor.is_playable = true
	actor.data = actor_data

	var flask_full: GlassFlask = GlassFlask.new()
	flask_full.data = potion_data
	var flask_empty: GlassFlask = GlassFlask.new()
	var book: Item = _make_item(book_data)
	var scroll: Item = _make_item(scroll_data)
	var sword: Item = _make_item(sword_data)
	var equipped_sword: Item = _make_item(sword_data)
	equipped_sword.is_equipped = true
	var equipped_flask: GlassFlask = GlassFlask.new()
	equipped_flask.data = potion_data
	equipped_flask.is_equipped = true
	var ring: Item = _make_item(ring_data)
	var gold_a: Item = _make_item(gold_data)
	var gold_b: Item = _make_item(gold_data)
	# Directional (not area) so entering aim needs no mouse preview.
	var lightning_data: WandData = load(
			"res://resources/items/wands/wand_of_lightning.tres") as WandData
	var equipped_wand: Wand = Wand.new()
	equipped_wand.data = lightning_data
	equipped_wand.charges = 3
	equipped_wand.is_equipped = true
	actor.equipment[main_hand] = [equipped_wand]
	actor.inventory = [flask_full, book, scroll, sword, ring, gold_a,
		equipped_sword, equipped_wand]

	_expect(flask_full.liquid_amount == 100,
			"A flask filled from authored potion data should be full.")
	_test_choices(actor, flask_full, flask_empty, book, scroll, sword,
			equipped_sword, equipped_flask, ring, gold_a)

	var hud_scene: PackedScene = load("res://scenes/hud/hud.tscn")
	var hud: Hud = hud_scene.instantiate() as Hud
	add_child(hud)
	await get_tree().process_frame
	await get_tree().process_frame

	var universe: Universe = Universe.new()
	var turn_manager: CountingTurnManager = CountingTurnManager.new()
	var actions: MenuActionRecorder = MenuActionRecorder.new()
	turn_manager.actions = actions
	universe.hud = hud
	universe.turn_manager = turn_manager
	universe.current_player_entity = actor
	# Zap resolution enters an aim session, so wire the controller and a
	# level/board (Universe.board reads through the active level).
	var aim: AimController = AimController.new()
	add_child(aim)
	aim.setup(universe)
	universe.aim_controller = aim
	var level: Level = Level.new()
	var board: Board = Board.new()
	board.name = "Board"
	level.add_child(board)
	level.board = board
	add_child(level)
	universe.active_level = level
	hud.item_menu_requested.connect(universe._on_item_menu_requested)
	hud.choice_activated.connect(universe._on_choice_activated)

	hud.inventory_panel.set_collapsed(false)
	hud.ground_panel.set_collapsed(false)
	hud.set_inventory(actor.inventory, sword, actor)
	hud.set_ground([gold_a, gold_b])
	await _wait_for_layout()

	_resolve_inventory_equip(universe, hud, turn_manager, actions, actor, sword)
	_resolve_unequip(universe, hud, turn_manager, actions, actor,
			equipped_sword, true)
	_resolve_unequip(universe, hud, turn_manager, actions, actor,
			equipped_sword, false)
	_resolve_wand_zap(universe, hud, turn_manager, actions, actor,
			equipped_wand, aim)
	_resolve_simple_choice(universe, hud, turn_manager, actions, actor,
			flask_full, &"drink", [&"drink", &"drop", &"throw", &"info", &"cancel"])
	_resolve_simple_choice(universe, hud, turn_manager, actions, actor,
			book, &"read", [&"read", &"drop", &"throw", &"info", &"cancel"])
	_resolve_simple_choice(universe, hud, turn_manager, actions, actor,
			scroll, &"drop", [&"read", &"drop", &"throw", &"info", &"cancel"])
	_resolve_ring_equip(universe, hud, turn_manager, actions, actor,
			ring, left_finger, right_finger)
	_resolve_ground_take(universe, hud, turn_manager, actions, actor,
			gold_a, gold_b)
	_resolve_cancel(universe, hud, turn_manager, actions, actor, sword)
	_resolve_outside_right_click(universe, hud, turn_manager, actions, actor,
			sword)
	_test_menu_turn_guard(universe, hud, turn_manager, actions, actor, sword)
	var stack_item: Item = await _resolve_stack_amounts(
			universe, hud, turn_manager, actions, actor, gold_data)

	if Journal.speaker == actor:
		Journal.speaker = null
	hud.free()
	universe.free()
	aim.free()
	level.free()
	turn_manager.free()
	actions.free()
	actor.free()
	flask_full.free()
	flask_empty.free()
	equipped_flask.free()
	book.free()
	scroll.free()
	sword.free()
	equipped_sword.free()
	ring.free()
	gold_a.free()
	gold_b.free()
	equipped_wand.free()
	stack_item.free()


func _test_choices(actor: Entity, flask_full: GlassFlask,
		flask_empty: GlassFlask, book: Item, scroll: Item, sword: Item,
		equipped_sword: Item, equipped_flask: GlassFlask, ring: Item,
		gold: Item) -> void:
	_expect(_metas(ItemActions.get_choices(actor, gold,
				ItemActions.Source.GROUND)) == [&"take", &"throw", &"info"],
			"Ground gold should offer Take and Info.")
	_expect(_metas(ItemActions.get_choices(actor, gold,
				ItemActions.Source.INVENTORY))
				== [&"equip", &"drop", &"throw", &"info"],
			"Carried gold should offer Equip (into the purse), Drop and Info.")
	_expect(_metas(ItemActions.get_choices(actor, flask_full,
				ItemActions.Source.GROUND))
				== [&"take", &"drink", &"throw", &"info"],
			"A full ground flask should offer Take, Drink and Info.")
	_expect(_metas(ItemActions.get_choices(actor, flask_full,
				ItemActions.Source.INVENTORY))
				== [&"drink", &"drop", &"throw", &"info"],
			"A full carried flask should offer Drink, Drop and Info.")
	_expect(_metas(ItemActions.get_choices(actor, flask_empty,
				ItemActions.Source.GROUND)) == [&"take", &"throw", &"info"],
			"An empty ground flask should not offer Drink.")
	_expect(_metas(ItemActions.get_choices(actor, flask_empty,
				ItemActions.Source.INVENTORY)) == [&"drop", &"throw", &"info"],
			"An empty carried flask should not offer Drink.")
	_expect(_metas(ItemActions.get_choices(actor, book,
				ItemActions.Source.GROUND))
				== [&"take", &"read", &"throw", &"info"],
			"A ground book should offer Take, Read and Info.")
	_expect(_metas(ItemActions.get_choices(actor, book,
				ItemActions.Source.INVENTORY))
				== [&"read", &"drop", &"throw", &"info"],
			"A carried book should offer Read, Drop and Info.")
	_expect(_metas(ItemActions.get_choices(actor, scroll,
				ItemActions.Source.GROUND))
				== [&"take", &"read", &"throw", &"info"],
			"A ground scroll should offer Take, Read and Info.")
	_expect(_metas(ItemActions.get_choices(actor, scroll,
				ItemActions.Source.INVENTORY))
				== [&"read", &"drop", &"throw", &"info"],
			"A carried scroll should offer Read, Drop and Info.")
	_expect(_metas(ItemActions.get_choices(actor, sword,
				ItemActions.Source.GROUND)) == [&"take", &"throw", &"info"],
			"A ground sword should offer Take and Info.")
	_expect(_metas(ItemActions.get_choices(actor, sword,
				ItemActions.Source.INVENTORY))
				== [&"equip", &"drop", &"throw", &"info"],
			"A carried sword should offer Equip, Drop and Info.")
	_expect(_metas(ItemActions.get_choices(actor, equipped_sword,
				ItemActions.Source.INVENTORY)) == [&"unequip", &"throw", &"info"],
			"An equipped sword should only offer Unequip and Info.")
	_expect(_metas(ItemActions.get_choices(actor, equipped_flask,
				ItemActions.Source.INVENTORY)) == [&"unequip", &"throw", &"info"],
			"An equipped flask should only offer Unequip and Info.")
	_expect(_metas(ItemActions.get_choices(actor, ring,
				ItemActions.Source.INVENTORY))
				== [&"equip", &"drop", &"throw", &"info"],
			"A carried ring should offer Equip, Drop and Info.")
	var fireball_data: WandData = load(
			"res://resources/items/wands/wand_of_fireball.tres") as WandData
	_expect(fireball_data != null, "Wand menu content should load.")
	if fireball_data:
		var equipped_wand: Wand = Wand.new()
		equipped_wand.data = fireball_data
		equipped_wand.charges = 0
		equipped_wand.is_equipped = true
		var carried_wand: Wand = Wand.new()
		carried_wand.data = fireball_data
		carried_wand.charges = 3
		_expect(_metas(ItemActions.get_choices(actor, equipped_wand,
					ItemActions.Source.INVENTORY))
					== [&"zap", &"unequip", &"throw", &"info"],
				"An equipped wand should offer Zap even while empty.")
		_expect(_metas(ItemActions.get_choices(actor, equipped_wand,
					ItemActions.Source.GROUND))
					== [&"take", &"throw", &"info"],
				"A ground wand should not offer Zap.")
		_expect(_metas(ItemActions.get_choices(actor, carried_wand,
					ItemActions.Source.INVENTORY))
					== [&"equip", &"drop", &"throw", &"info"],
				"A carried but unequipped wand should not offer Zap.")
		equipped_wand.free()
		carried_wand.free()


func _resolve_inventory_equip(universe: Universe, hud: Hud,
		turn_manager: CountingTurnManager, actions: MenuActionRecorder,
		actor: Entity, sword: Item) -> void:
	_begin_turn(turn_manager, actions, actor)
	_right_click(hud, _row_center(hud.inventory_panel, sword))
	_expect(hud.has_confirmation()
			and universe._confirmation_kind == Universe.ConfirmationKind.ITEM_ACTION,
			"Right-clicking a carried sword should open the item menu.")
	_expect(_panel_metas(hud.action_panel)
				== [&"equip", &"drop", &"throw", &"info", &"cancel"]
			and hud.action_panel.title == sword.get_panel_name(),
			"The sword menu should list Equip, Drop, Info, and Cancel.")
	var spent_before: int = turn_manager.spent_actions
	universe._on_choice_activated(&"equip")
	_expect(actions.calls == [&"equip"] and actions.equip_items == [sword]
			and turn_manager.spent_actions == spent_before + 1
			and not hud.has_confirmation(),
			"Choosing Equip should equip the sword and spend the turn.")


func _resolve_unequip(universe: Universe, hud: Hud,
		turn_manager: CountingTurnManager, actions: MenuActionRecorder,
		actor: Entity, equipped_sword: Item, succeeds: bool) -> void:
	_reset_recorder(actions)
	_begin_turn(turn_manager, actions, actor)
	actions.succeeds = succeeds
	_right_click(hud, _row_center(hud.inventory_panel, equipped_sword))
	_expect(_panel_metas(hud.action_panel)
				== [&"unequip", &"throw", &"info", &"cancel"],
			"The equipped sword menu should list Unequip, Info and Cancel.")
	var spent_before: int = turn_manager.spent_actions
	universe._on_choice_activated(&"unequip")
	_expect(actions.calls == [&"equip"]
			and actions.equip_items == [equipped_sword]
			and turn_manager.spent_actions == spent_before + (1 if succeeds else 0)
			and not hud.has_confirmation(),
			"Unequip should spend a turn only when it acted (succeeds=%s)."
			% str(succeeds))


func _resolve_wand_zap(universe: Universe, hud: Hud,
		turn_manager: CountingTurnManager, actions: MenuActionRecorder,
		actor: Entity, wand: Wand, aim: AimController) -> void:
	_reset_recorder(actions)
	_begin_turn(turn_manager, actions, actor)
	_right_click(hud, _row_center(hud.inventory_panel, wand))
	_expect(hud.has_confirmation()
			and _panel_metas(hud.action_panel)
					== [&"zap", &"unequip", &"throw", &"info", &"cancel"],
			"The equipped wand menu should list Zap first.")
	var spent_before: int = turn_manager.spent_actions
	universe._on_choice_activated(&"zap")
	_expect(aim.is_active()
			and aim.get_kind() == AimController.Kind.MAGIC_DIRECTION
			and turn_manager.spent_actions == spent_before
			and not hud.has_confirmation(),
			"Choosing Zap should enter the wand's directional aim, "
			+ "spending nothing yet.")
	aim.cancel()


func _resolve_simple_choice(universe: Universe, hud: Hud,
		turn_manager: CountingTurnManager, actions: MenuActionRecorder,
		actor: Entity, item: Item, choice: StringName,
		expected: Array[StringName]) -> void:
	_reset_recorder(actions)
	_begin_turn(turn_manager, actions, actor)
	_right_click(hud, _row_center(hud.inventory_panel, item))
	_expect(_panel_metas(hud.action_panel) == expected,
			"The menu for %s should list %s." % [item.get_panel_name(), str(expected)])
	var spent_before: int = turn_manager.spent_actions
	universe._on_choice_activated(choice)
	_expect(actions.calls == [choice]
			and turn_manager.spent_actions == spent_before + 1
			and not hud.has_confirmation(),
			"Choosing %s should call its action and spend the turn." % str(choice))


func _resolve_ring_equip(universe: Universe, hud: Hud,
		turn_manager: CountingTurnManager, actions: MenuActionRecorder,
		actor: Entity, ring: Item, left_finger: AnatomyData,
		right_finger: AnatomyData) -> void:
	_reset_recorder(actions)
	_begin_turn(turn_manager, actions, actor)
	_right_click(hud, _row_center(hud.inventory_panel, ring))
	var spent_before: int = turn_manager.spent_actions
	universe._on_choice_activated(&"equip")
	_expect(actions.calls.is_empty()
			and turn_manager.spent_actions == spent_before
			and hud.has_confirmation()
			and universe._confirmation_kind == Universe.ConfirmationKind.EQUIP_SLOT,
			"Equipping a multi-slot ring from the menu should ask for a slot.")
	var rows: Array[Dictionary] = hud.action_panel.get_rows()
	_expect(rows.size() == 3
			and rows[0].get("meta") == left_finger
			and rows[0].get("text") == left_finger.name
			and rows[1].get("meta") == right_finger
			and rows[1].get("text") == right_finger.name
			and rows[2].get("meta") == &"cancel",
			"The slot chooser should list each compatible body part.")
	universe._on_choice_activated(right_finger)
	_expect(actions.calls == [&"equip"] and actions.equip_slots == [right_finger]
			and turn_manager.spent_actions == spent_before + 1
			and not hud.has_confirmation(),
			"Choosing a slot should equip the ring there and spend the turn.")


func _resolve_ground_take(universe: Universe, hud: Hud,
		turn_manager: CountingTurnManager, actions: MenuActionRecorder,
		actor: Entity, gold_a: Item, gold_b: Item) -> void:
	_reset_recorder(actions)
	_begin_turn(turn_manager, actions, actor)
	_right_click(hud, _row_center(hud.ground_panel, gold_a))
	_expect(hud.has_confirmation()
			and _panel_metas(hud.action_panel)
			== [&"take", &"throw", &"info", &"cancel"]
			and hud.action_panel.title == gold_a.get_panel_name(),
			"Right-clicking ground gold should open a Take menu.")
	var spent_before: int = turn_manager.spent_actions
	universe._on_choice_activated(&"take")
	var taken: Array = actions.take_item_lists[0] if not actions.take_item_lists.is_empty() else []
	_expect(actions.calls == [&"take"]
			and taken.size() == 2 and taken.has(gold_a) and taken.has(gold_b)
			and turn_manager.spent_actions == spent_before + 1
			and not hud.has_confirmation(),
			"Choosing Take should take the whole ground stack and spend "
			+ "the turn.")


func _resolve_cancel(universe: Universe, hud: Hud,
		turn_manager: CountingTurnManager, actions: MenuActionRecorder,
		actor: Entity, sword: Item) -> void:
	_reset_recorder(actions)
	_begin_turn(turn_manager, actions, actor)
	_right_click(hud, _row_center(hud.inventory_panel, sword))
	var spent_before: int = turn_manager.spent_actions
	universe._on_choice_activated(&"cancel")
	_expect(actions.calls.is_empty()
			and turn_manager.spent_actions == spent_before
			and not hud.has_confirmation(),
			"Cancelling the item menu should do nothing.")


func _resolve_outside_right_click(universe: Universe, hud: Hud,
		turn_manager: CountingTurnManager, actions: MenuActionRecorder,
		actor: Entity, sword: Item) -> void:
	_reset_recorder(actions)
	_begin_turn(turn_manager, actions, actor)
	_right_click(hud, _row_center(hud.inventory_panel, sword))
	_expect(hud.has_confirmation(), "The menu should open for the outside click.")
	var spent_before: int = turn_manager.spent_actions
	_expect(hud._handle_mouse_click(Vector2(-1, -1), MOUSE_BUTTON_RIGHT),
			"An outside right-click should be consumed by the open menu.")
	_expect(actions.calls.is_empty()
			and turn_manager.spent_actions == spent_before
			and not hud.has_confirmation(),
			"An outside right-click should cancel the item menu doing "
			+ "nothing.")


func _resolve_stack_amounts(universe: Universe, hud: Hud,
		turn_manager: CountingTurnManager, actions: MenuActionRecorder,
		actor: Entity, gold_data: ItemData) -> Item:
	var stack: Item = _make_item(gold_data)
	stack.quantity = 100
	actor.inventory.append(stack)
	_expect(ItemActions.stack_amount(stack, &"take_half") == 50
			and ItemActions.stack_amount(stack, &"drop_half") == 50
			and ItemActions.stack_amount(stack, &"take_one") == 1,
			"Half of 100 should be 50 and One should be 1.")
	stack.quantity = 13
	_expect(ItemActions.stack_amount(stack, &"take_half") == 6,
			"Half of an odd stack should floor.")
	stack.quantity = 3
	_expect(ItemActions.stack_amount(stack, &"take_half") == -1
			and ItemActions.stack_amount(stack, &"take_one") == 1,
			"A stack of 3 should offer One but no distinct Half.")
	stack.quantity = 100

	hud.set_ground([stack])
	await _wait_for_layout()
	_reset_recorder(actions)
	_begin_turn(turn_manager, actions, actor)
	_right_click(hud, _row_center(hud.ground_panel, stack))
	_expect(hud.has_confirmation()
			and _panel_metas(hud.action_panel)
			== [&"take", &"take_half", &"take_one", &"throw", &"info", &"cancel"],
			"A big ground stack should offer Take Half and Take 1.")
	_expect(String(hud.action_panel.get_rows()[1].get("text", ""))
			== "Take Half (50)",
			"The half choice should name its amount.")
	var spent_before: int = turn_manager.spent_actions
	universe._on_choice_activated(&"take_half")
	_expect(actions.calls == [&"take_amount"]
			and actions.take_amount_items == [stack]
			and actions.take_amounts == [50]
			and turn_manager.spent_actions == spent_before + 1
			and not hud.has_confirmation(),
			"Take Half should take that amount and spend the turn.")

	hud.set_inventory([stack], stack, actor)
	await _wait_for_layout()
	_reset_recorder(actions)
	_begin_turn(turn_manager, actions, actor)
	_right_click(hud, _row_center(hud.inventory_panel, stack))
	_expect(hud.has_confirmation()
			and _panel_metas(hud.action_panel)
			== [&"equip", &"drop", &"drop_half", &"drop_one", &"throw",
					&"info", &"cancel"],
			"A big carried stack should offer Drop Half and Drop 1.")
	spent_before = turn_manager.spent_actions
	universe._on_choice_activated(&"drop_one")
	_expect(actions.calls == [&"drop"] and actions.drop_amounts == [1]
			and turn_manager.spent_actions == spent_before + 1,
			"Drop 1 should drop one copy and spend the turn.")
	_reset_recorder(actions)
	_begin_turn(turn_manager, actions, actor)
	_right_click(hud, _row_center(hud.inventory_panel, stack))
	universe._on_choice_activated(&"drop_half")
	_expect(actions.calls == [&"drop"] and actions.drop_amounts == [50],
			"Drop Half should drop half the stack.")
	return stack


func _test_menu_turn_guard(universe: Universe, hud: Hud,
		turn_manager: CountingTurnManager, actions: MenuActionRecorder,
		actor: Entity, sword: Item) -> void:
	_reset_recorder(actions)
	_begin_turn(turn_manager, actions, actor)
	turn_manager.state = TurnManager.State.CPU
	_right_click(hud, _row_center(hud.inventory_panel, sword))
	_expect(not hud.has_confirmation() and actions.calls.is_empty(),
			"The item menu should not open outside the player's turn.")
	_begin_turn(turn_manager, actions, actor)


func _begin_turn(turn_manager: CountingTurnManager,
		actions: MenuActionRecorder, actor: Entity) -> void:
	turn_manager.state = TurnManager.State.PLAYER
	turn_manager.current_actor = actor
	actions.acted = false
	actions.succeeds = true


func _reset_recorder(actions: MenuActionRecorder) -> void:
	actions.calls.clear()
	actions.equip_items.clear()
	actions.equip_slots.clear()
	actions.take_item_lists.clear()
	actions.take_amount_items.clear()
	actions.take_amounts.clear()
	actions.drop_amounts.clear()
	actions.acted = false
	actions.succeeds = true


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


func _metas(choices: Array[Dictionary]) -> Array[StringName]:
	var result: Array[StringName] = []
	for choice: Dictionary in choices:
		result.append(choice.get("meta"))
	return result


func _panel_metas(panel: HudPanel) -> Array[StringName]:
	var result: Array[StringName] = []
	for row: Dictionary in panel.get_rows():
		result.append(row.get("meta"))
	return result


func _make_item(item_data: ItemData) -> Item:
	var item: Item = Item.new()
	item.data = item_data
	return item


func _wait_for_layout() -> void:
	for _frame: int in 4:
		await get_tree().process_frame


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
