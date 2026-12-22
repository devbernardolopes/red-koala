extends Node

## Info modal (phase 1): the Info choice exists for both item-menu
## sources and opens the modal for free (no turn spent, no action
## called), item rows reflect authored resources and the enchantment
## combat actually applies, unknown mystic modifiers stay hidden, input
## is blocked while open, and escape / outside clicks close it without
## side effects (including swallowing the second press of a double-click).

class InfoTestUniverse:
	extends Universe

	func _ready() -> void:
		# The test wires every member by hand (see mouse_stairs test).
		pass

	func _world_tile_at_cursor() -> Vector2i:
		return Vector2i(5, 5)


class InfoActionRecorder:
	extends EntityActions

	var calls: Array[StringName] = []
	var acted: bool = false

	func take_stack(_actor: Entity, _items: Array[Item]) -> bool:
		calls.append(&"take")
		return true

	func drink(_actor: Entity, _item: Item) -> bool:
		calls.append(&"drink")
		return true

	func read(_actor: Entity, _item: Item) -> bool:
		calls.append(&"read")
		return true

	func drop(_actor: Entity, _item: Item, _amount: int = -1) -> bool:
		calls.append(&"drop")
		return true

	func equip(_actor: Entity, _item: Item,
			_preferred_slot: AnatomyData = null,
			_merge_matching_equipped_stack: bool = false) -> Entity.EquipResult:
		calls.append(&"equip")
		return Entity.EquipResult.EQUIPPED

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
	await _test_info_panel()
	if failures.is_empty():
		print("Info panel tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _test_info_panel() -> void:
	var sword_data: WeaponData = load(
			"res://resources/items/weapons/long_sword.tres") as WeaponData
	var vorpal_data: WeaponData = load(
			"res://resources/items/weapons/vorpal_sword.tres") as WeaponData
	var bow_data: WeaponData = load(
			"res://resources/items/weapons/bow.tres") as WeaponData
	var arrow_data: WeaponData = load(
			"res://resources/items/weapons/arrow.tres") as WeaponData
	var armor_data: ArmorData = load(
			"res://resources/items/armors/ring_mail.tres") as ArmorData
	var gold_data: ItemData = load(
			"res://resources/items/currencies/gold_piece.tres") as ItemData
	var spear_data: WeaponData = load(
			"res://resources/items/weapons/spear.tres") as WeaponData
	var potion_data: ConsumableData = load(
			"res://resources/items/potions/potion_of_speed.tres") as ConsumableData
	var fire_data: ResistanceData = load(
			"res://resources/resistances/fire.tres") as ResistanceData
	var main_hand: AnatomyData = load(
			"res://resources/bodyparts/shared/main_hand.tres") as AnatomyData
	var flask_scene: PackedScene = load(
			"res://scenes/items/tools/glass_flask.tscn") as PackedScene
	_expect(sword_data != null and vorpal_data != null and bow_data != null
			and arrow_data != null and armor_data != null and gold_data != null
			and spear_data != null
			and potion_data != null and fire_data != null and main_hand != null
			and flask_scene != null, "Info test content should load.")
	if (not sword_data or not vorpal_data or not bow_data or not arrow_data
			or not armor_data or not gold_data or not spear_data
			or not potion_data or not fire_data or not main_hand
			or not flask_scene):
		return

	var race: RaceData = RaceData.new()
	race.body = BodyData.new()
	race.body.anatomy = [main_hand]
	var actor_data: EntityData = EntityData.new()
	actor_data.race = race
	var actor: Entity = Entity.new()
	actor.is_playable = true
	actor.data = actor_data

	var sword: Item = _make_item(sword_data)
	sword.enchantment_level = 2
	sword.damage_element_override = fire_data
	sword.mystic_modifier = Helper.MysticModifier.CURSED
	var vorpal: Item = _make_item(vorpal_data)
	var bow: Item = _make_item(bow_data)
	var arrow: Item = _make_item(arrow_data)
	var armor: Item = _make_item(armor_data)
	armor.enchantment_level = 1
	var gold_stack: Item = _make_item(gold_data)
	gold_stack.quantity = 7
	var spear: Item = _make_item(spear_data)
	var flask: GlassFlask = flask_scene.instantiate() as GlassFlask
	flask.data = potion_data
	actor.inventory = [sword, gold_stack]

	_test_builder_rows(sword, sword_data, fire_data, vorpal, vorpal_data,
			bow, bow_data, arrow, arrow_data, armor, armor_data,
			gold_stack, gold_data, flask, spear, spear_data, actor)

	var hud_scene: PackedScene = load("res://scenes/hud/hud.tscn")
	var hud: Hud = hud_scene.instantiate() as Hud
	hud.name = "Hud"
	var universe: InfoTestUniverse = InfoTestUniverse.new()
	universe.add_child(hud)
	var canvas_modulate: CanvasModulate = CanvasModulate.new()
	canvas_modulate.name = "CanvasModulate"
	universe.add_child(canvas_modulate)
	var filters: CanvasLayer = CanvasLayer.new()
	filters.name = "Filters"
	universe.add_child(filters)
	var turn_manager: CountingTurnManager = CountingTurnManager.new()
	turn_manager.name = "TurnManager"
	universe.add_child(turn_manager)
	var actions: InfoActionRecorder = InfoActionRecorder.new()
	turn_manager.actions = actions
	add_child(universe)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame

	universe.hud = hud
	universe.turn_manager = turn_manager
	universe.current_player_entity = actor
	hud.item_menu_requested.connect(universe._on_item_menu_requested)
	hud.choice_activated.connect(universe._on_choice_activated)
	hud.info_dismissed_by_click.connect(universe._on_info_dismissed_by_click)

	hud.inventory_panel.set_collapsed(false)
	hud.ground_panel.set_collapsed(false)
	hud.set_inventory(actor.inventory, sword, actor)
	hud.set_ground([gold_stack], actor)
	await _wait_for_layout()

	await _test_opening(hud, universe, turn_manager, actions, actor, sword)
	await _test_input_blocked(hud, universe, turn_manager, actions)
	await _test_escape_paths(hud, universe, turn_manager, actions, actor, sword)
	await _test_outside_clicks(
			hud, universe, turn_manager, actions, actor, sword, gold_stack)
	await _test_ground_stack_opening(
			hud, universe, turn_manager, actions, actor, gold_stack, gold_data)

	if Journal.speaker == actor:
		Journal.speaker = null
	universe.free()
	actions.free()
	actor.free()
	sword.free()
	vorpal.free()
	bow.free()
	arrow.free()
	armor.free()
	gold_stack.free()
	spear.free()
	flask.free()


func _test_builder_rows(sword: Item, sword_data: WeaponData,
		fire_data: ResistanceData, vorpal: Item, vorpal_data: WeaponData,
		bow: Item, bow_data: WeaponData, arrow: Item, arrow_data: WeaponData,
		armor: Item, armor_data: ArmorData, gold_stack: Item,
		gold_data: ItemData, flask: GlassFlask, spear: Item,
		spear_data: WeaponData, actor: Entity) -> void:
	# Choice exists for both sources, last (Cancel is the panel's own row).
	var ground_metas: Array[StringName] = _metas(
			ItemActions.get_choices(actor, sword, ItemActions.Source.GROUND))
	var inventory_metas: Array[StringName] = _metas(ItemActions.get_choices(
			actor, sword, ItemActions.Source.INVENTORY))
	_expect(ground_metas == [&"take", &"throw", &"info"],
			"Info should be the ground menu's last choice.")
	_expect(inventory_metas == [&"equip", &"drop", &"throw", &"info"],
			"Info should be the inventory menu's last choice.")

	# Weapon rows: derived from the authored weapon, enchantment in damage.
	var sword_info: Dictionary = ItemInfoBuilder.build(sword)
	var sword_rows: Dictionary = _rows_map(sword_info)
	_expect(String(sword_info.get("title", "")) == sword.get_panel_name(),
			"An unknown mystic modifier should not appear in the title.")
	var hidden_word: String = HudItemRows.modifier_suffix(sword)
	if hidden_word.is_empty():
		hidden_word = "Cursed"
	_expect(not _all_text(sword_info).contains(hidden_word),
			"An unknown mystic modifier should reveal nothing.")
	_expect(String(sword_rows.get("Description", "")) == sword_data.description,
			"The sword description row should come from its data.")
	_expect(String(sword_rows.get("Category", "")) == sword_data.category.name,
			"The weapon category row should name the category skill.")
	_expect(String(sword_rows.get("Damage", ""))
			== _expected_damage(sword_data, sword.enchantment_level),
			"Weapon damage should fold enchantment into the bonus.")
	_expect(String(sword_rows.get("Damage type", ""))
			== sword_data.damage_type.name,
			"The damage type row should come from the weapon data.")
	_expect(String(sword_rows.get("Element", "")) == fire_data.name,
			"The element row should show the damage element override.")
	_expect(String(sword_rows.get("Attack bonus", ""))
			== _expected_bonus(sword_data.attack_bonus),
			"Enchantment should not change the attack bonus.")
	_expect(not sword_rows.has("Finesse"),
			"A non-finesse weapon should have no Finesse row.")
	_expect(String(sword_rows.get("Material", ""))
			== sword_data.material.name,
			"The material row should come from the item data.")
	_expect(String(sword_rows.get("Weight", ""))
			== "%.1f kg" % sword_data.weight,
			"The weight row should be the per-unit weight.")
	_expect(not sword_rows.has("Quantity"),
			"A single copy should have no Quantity row.")

	# Once known, the same modifier appears in the title.
	sword.mystic_known = true
	var known_info: Dictionary = ItemInfoBuilder.build(sword)
	_expect(String(known_info.get("title", ""))
			== (sword.get_panel_name() + " "
					+ HudItemRows.modifier_suffix(sword)).strip_edges(),
			"A known mystic modifier should suffix the title.")
	sword.mystic_known = false

	# Finesse and a positive authored attack/damage bonus.
	var vorpal_rows: Dictionary = _rows_map(ItemInfoBuilder.build(vorpal))
	_expect(String(vorpal_rows.get("Finesse", "")) == "Yes",
			"A finesse weapon should have a Finesse row.")
	_expect(String(vorpal_rows.get("Attack bonus", ""))
			== _expected_bonus(vorpal_data.attack_bonus),
			"The attack bonus row should use the authored bonus.")
	_expect(String(vorpal_rows.get("Damage", ""))
			== _expected_damage(vorpal_data, vorpal.enchantment_level),
			"The damage row should use dice, sides and bonus.")

	# Launcher: accepted projectiles, no max distance of its own.
	var bow_rows: Dictionary = _rows_map(ItemInfoBuilder.build(bow))
	var projectile_names: Array[String] = []
	for projectile: WeaponData in bow_data.projectiles:
		projectile_names.append(projectile.name)
	_expect(String(bow_rows.get("Accepted projectiles", ""))
			== ", ".join(projectile_names),
			"A launcher should list its accepted projectiles.")
	_expect(not bow_rows.has("Max distance"),
			"A launcher's unused max distance should not be shown.")

	# Projectile: max distance.
	var arrow_rows: Dictionary = _rows_map(ItemInfoBuilder.build(arrow))
	_expect(String(arrow_rows.get("Max distance", ""))
			== "%d tiles" % arrow_data.max_distance,
			"A projectile should show its max distance.")

	# Armor rows: defense folds in enchantment.
	var armor_rows: Dictionary = _rows_map(ItemInfoBuilder.build(armor))
	_expect(String(armor_rows.get("Category", ""))
			== armor_data.category.name,
			"The armor category row should name the category skill.")
	_expect(String(armor_rows.get("Defense", ""))
			== str(armor_data.defense + armor.enchantment_level),
			"Armor defense should fold in enchantment.")
	var against_names: Array[String] = []
	for damage_type: DamageData in armor_data.bonus_against:
		against_names.append(damage_type.name)
	_expect(String(armor_rows.get("Bonus against", ""))
			== ", ".join(against_names),
			"The bonus-against row should list the authored damage types.")

	# Spear: a plain weapon with no authored description still gets rows.
	var spear_rows: Dictionary = _rows_map(ItemInfoBuilder.build(spear))
	_expect(String(spear_rows.get("Category", ""))
			== spear_data.category.name
			and String(spear_rows.get("Damage type", ""))
					== spear_data.damage_type.name
			and String(spear_rows.get("Damage", ""))
					== _expected_damage(spear_data, spear.enchantment_level)
			and String(spear_rows.get("Weight", ""))
					== "%.1f kg" % spear_data.weight
			and String(spear_rows.get("Material", ""))
					== spear_data.material.name,
			"A spear should produce its weapon and general rows.")
	_expect(not spear_rows.has("Description"),
			"A spear has no authored description, so no Description row.")

	# Plain stacked item: quantity and total weight, no combat rows.
	var gold_rows: Dictionary = _rows_map(ItemInfoBuilder.build(gold_stack))
	_expect(String(gold_rows.get("Quantity", "")) == str(gold_stack.quantity),
			"A stack should show its quantity.")
	_expect(String(gold_rows.get("Weight", ""))
			== "%.1f kg (%.1f kg total)" % [
				gold_data.weight, gold_data.weight * float(gold_stack.quantity)],
			"A stack weight should show per-unit and total.")
	_expect(String(gold_rows.get("Material", "")) == gold_data.material.name,
			"The plain item material should come from its data.")
	_expect(not gold_rows.has("Damage") and not gold_rows.has("Defense"),
			"A plain item should have no combat rows.")

	# Flasks read container data through get_item_data(), not the liquid.
	var flask_rows: Dictionary = _rows_map(ItemInfoBuilder.build(flask))
	var flask_data: ItemData = flask.get_item_data()
	_expect(flask_data != null
			and String(flask_rows.get("Weight", ""))
					== "%.1f kg" % flask_data.weight
			and String(flask_rows.get("Material", ""))
					== flask_data.material.name,
			"Flask rows should describe the flask container, not its liquid.")


func _test_opening(hud: Hud, universe: InfoTestUniverse,
		turn_manager: CountingTurnManager, actions: InfoActionRecorder,
		actor: Entity, sword: Item) -> void:
	_begin_turn(turn_manager, actions, actor)
	_right_click(hud, _row_center(hud.inventory_panel, sword))
	await _wait_for_layout()
	_expect(hud.has_confirmation()
			and _panel_metas(hud.action_panel)
					== [&"equip", &"drop", &"throw", &"info", &"cancel"],
			"Info should follow Throw and precede Cancel in the menu.")
	# A held move and a click-to-move in progress when Info is chosen.
	universe.held_move = HeldMove.new()
	universe.held_move.start(&"right", actor)
	universe._path_move_active = true
	var spent_before: int = turn_manager.spent_actions
	var info_row_center: Vector2 = _meta_row_center(hud.action_panel, &"info")
	hud._input(_mouse_event(MOUSE_BUTTON_LEFT, info_row_center))
	_expect(not hud.has_confirmation() and hud.has_info_panel(),
			"Choosing Info should dismiss the menu and open the modal.")
	# The second press of a double-click on that menu row lands while the
	# modal is open (outside the centered card) and must not dismiss it.
	hud._input(_mouse_event(MOUSE_BUTTON_LEFT, info_row_center, true))
	_expect(hud.has_info_panel(),
			"A double-click that opened Info should not instantly close it.")
	_expect(hud.info_panel.get_title_text() == sword.get_panel_name(),
			"The modal title should be the item's panel name.")
	_expect(hud.info_panel.get_visual_item() == sword,
			"The modal should preview the representative item.")
	_expect(hud.info_panel._visual.custom_minimum_size.x > 24.0,
			"The modal preview should be larger than a row preview.")
	var viewport_size: Vector2 = hud.get_viewport().get_visible_rect().size
	_expect(hud.info_panel.get_global_rect().size == viewport_size,
			"The info backdrop should cover the whole screen.")
	_expect(hud.info_panel._panel.get_global_rect().size.y
			<= viewport_size.y * 0.82 + 1.0,
			"The info card height should be capped to the viewport.")
	_expect(actions.calls.is_empty()
			and turn_manager.spent_actions == spent_before
			and turn_manager.state == TurnManager.State.PLAYER,
			"Opening Info should spend no turn and call no action.")
	_expect(not universe.held_move.active and not universe._path_move_active,
			"Opening Info should cancel held and click-to-move movement.")
	_expect(hud.mouse_over_panel(Vector2.ZERO),
			"The mouse tile overlay should hide under the modal.")
	var rows: Dictionary = _rows_map_from_rows(hud.info_panel.get_rows())
	_expect(String(rows.get("Damage", "")).begins_with("%dd" % 1),
			"The opened modal should show the weapon rows.")
	# Layout regression (phase 1.1): the body must actually be sized so
	# the row nodes are inside it, not just present in the row data.
	await _wait_for_layout()
	var body_rect: Rect2 = hud.info_panel._body.get_global_rect()
	_expect(hud.info_panel._body.size.y > 0.0,
			"The info body should have a positive height after layout.")
	var rows_inside: bool = body_rect.size.y > 0.0
	for child: Node in hud.info_panel._sections_container.get_children():
		if child is Control:
			var child_rect: Rect2 = (child as Control).get_global_rect()
			if (child_rect.position.y < body_rect.position.y - 1.0
					or child_rect.end.y > body_rect.end.y + 1.0
					or child_rect.position.x < body_rect.position.x - 1.0
					or child_rect.end.x > body_rect.end.x + 1.0):
				rows_inside = false
	_expect(rows_inside,
			"Every info row node should lie inside the sized body.")


func _test_input_blocked(hud: Hud, universe: InfoTestUniverse,
		turn_manager: CountingTurnManager,
		actions: InfoActionRecorder) -> void:
	var spent_before: int = turn_manager.spent_actions
	var inventory_collapsed: bool = hud.inventory_panel.is_collapsed()
	_expect(hud.handle_input(_action_event(&"wait")),
			"Modal input handling should consume a wait press.")
	_expect(hud.handle_input(_action_event(&"toggle_inventory")),
			"Modal input handling should consume a panel toggle press.")
	_expect(hud.inventory_panel.is_collapsed() == inventory_collapsed,
			"Panel toggles should be blocked while the modal is open.")
	universe._unhandled_input(_action_event(&"wait"))
	_expect(hud.has_info_panel()
			and actions.calls.is_empty()
			and turn_manager.spent_actions == spent_before,
			"Gameplay actions should not reach the world while open.")
	# A click inside the card neither closes nor leaks.
	var center: Vector2 = hud.info_panel._panel.get_global_rect().get_center()
	_expect(hud.info_panel.panel_contains_position(center),
			"The click point should be inside the info card.")
	hud._input(_mouse_event(MOUSE_BUTTON_LEFT, center))
	_expect(hud.has_info_panel(),
			"A click inside the card should not close the modal.")
	# Wheel and up/down scroll a long body.
	var long_rows: Array[Dictionary] = []
	for index: int in range(40):
		long_rows.append({"label": "Row %d" % index, "value": "Value"})
	hud.info_panel.show_info("Long", null, [{"title": "", "rows": long_rows}])
	await _wait_for_layout()
	var viewport_height: float = hud.get_viewport().get_visible_rect().size.y
	var body_cap: float = viewport_height * HudInfoPanel.BODY_HEIGHT_FRACTION
	_expect(absf(hud.info_panel._body.size.y - body_cap) <= 2.0,
			"Tall content should size the body to the height cap.")
	var scroll_bar: VScrollBar = hud.info_panel._body.get_v_scroll_bar()
	_expect(scroll_bar.max_value - scroll_bar.page > 0.0,
			"Tall content should leave a positive scrollbar range.")
	hud._input(_mouse_event(MOUSE_BUTTON_WHEEL_DOWN, center))
	await get_tree().process_frame
	var scrolled: int = hud.info_panel.get_scroll_vertical()
	_expect(scrolled > 0, "The wheel should scroll the info body.")
	_expect(hud.handle_input(_action_event(&"down")),
			"Down should be consumed by the modal.")
	await get_tree().process_frame
	_expect(hud.info_panel.get_scroll_vertical() > scrolled,
			"Down should scroll the info body further.")
	_expect(hud.handle_input(_action_event(&"up")),
			"Up should be consumed by the modal.")
	await get_tree().process_frame
	_expect(hud.info_panel.get_scroll_vertical() < scrolled + HudPanel.SCROLL_STEP,
			"Up should scroll the info body back.")


func _test_escape_paths(hud: Hud, universe: InfoTestUniverse,
		turn_manager: CountingTurnManager, actions: InfoActionRecorder,
		actor: Entity, sword: Item) -> void:
	var spent_before: int = turn_manager.spent_actions
	_expect(hud.handle_input(_action_event(&"escape")),
			"Escape should be consumed by the modal.")
	_expect(not hud.has_info_panel()
			and turn_manager.spent_actions == spent_before
			and actions.calls.is_empty(),
			"Escape should close the modal without spending a turn.")
	# Through the universe's shared escape path.
	_open_info(hud, universe, actor, sword)
	_expect(universe.handle_escape() and not hud.has_info_panel(),
			"Universe escape handling should close the modal.")
	# Through the GameManager fallback (must not quit).
	_open_info(hud, universe, actor, sword)
	GameManager._unhandled_input(_action_event(&"escape"))
	_expect(not hud.has_info_panel(),
			"The quit autoload should cancel the modal instead of quitting.")
	# Escape cancels an open action panel.
	_begin_turn(turn_manager, actions, actor)
	_right_click(hud, _row_center(hud.inventory_panel, sword))
	_expect(hud.has_confirmation(), "The menu should open for the escape test.")
	_expect(universe.handle_escape() and not hud.has_confirmation()
			and universe._confirmation_kind == Universe.ConfirmationKind.NONE
			and turn_manager.spent_actions == spent_before,
			"Escape should cancel the action panel without spending a turn.")
	# Escape cancels aim mode.
	universe.aim_controller._active = true
	_expect(universe.handle_escape() and not universe.aim_controller.is_active(),
			"Escape should cancel aim mode.")
	_expect(not universe.handle_escape(),
			"Escape with nothing open should fall through to quit.")


func _test_outside_clicks(hud: Hud, universe: InfoTestUniverse,
		turn_manager: CountingTurnManager, actions: InfoActionRecorder,
		actor: Entity, sword: Item, gold_stack: Item) -> void:
	var spent_before: int = turn_manager.spent_actions
	_open_info(hud, universe, actor, sword)
	hud._input(_mouse_event(MOUSE_BUTTON_LEFT, Vector2(2, 2)))
	_expect(not hud.has_info_panel()
			and turn_manager.spent_actions == spent_before
			and actions.calls.is_empty(),
			"An outside left-click should close the modal for free.")
	_expect(universe._suppress_left_double_click,
			"The dismissing click should arm double-click suppression.")
	# The second press of that double-click must not reach the world.
	universe._unhandled_input(_mouse_event(MOUSE_BUTTON_LEFT, Vector2(9, 9), true))
	_expect(not universe._suppress_left_double_click
			and not universe._path_move_active
			and turn_manager.spent_actions == spent_before,
			"The double-click's second press should be swallowed.")
	# Same for a right-click dismissal and its second press.
	_open_info(hud, universe, actor, sword)
	hud._input(_mouse_event(MOUSE_BUTTON_RIGHT, Vector2(2, 2)))
	_expect(not hud.has_info_panel() and universe._suppress_right_double_click,
			"An outside right-click should close and arm suppression.")
	universe._unhandled_input(_mouse_event(MOUSE_BUTTON_RIGHT, Vector2(9, 9), true))
	_expect(not universe._suppress_right_double_click
			and not universe.aim_controller.is_active(),
			"A right double-click's second press should be swallowed.")
	# A dismissing click that lands on a panel row: its second press must
	# not select (or activate) that row either.
	hud.set_inventory(actor.inventory, sword, actor)
	await _wait_for_layout()
	_open_info(hud, universe, actor, sword)
	var gold_center: Vector2 = _row_center(hud.inventory_panel, gold_stack)
	hud._input(_mouse_event(MOUSE_BUTTON_LEFT, gold_center))
	_expect(not hud.has_info_panel()
			and hud.get_selected_inventory_item() == sword,
			"The dismissing press should not select the row it lands on.")
	hud._input(_mouse_event(MOUSE_BUTTON_LEFT, gold_center, true))
	_expect(hud.get_selected_inventory_item() == sword
			and actions.calls.is_empty(),
			"Its double-click second press should not reach the row.")


func _test_ground_stack_opening(hud: Hud, universe: InfoTestUniverse,
		turn_manager: CountingTurnManager, actions: InfoActionRecorder,
		actor: Entity, gold_stack: Item, gold_data: ItemData) -> void:
	_begin_turn(turn_manager, actions, actor)
	hud.set_ground([gold_stack], actor)
	await _wait_for_layout()
	_right_click(hud, _row_center(hud.ground_panel, gold_stack))
	_expect(hud.has_confirmation(), "The ground menu should open.")
	var spent_before: int = turn_manager.spent_actions
	universe._on_choice_activated(&"info")
	var rows: Dictionary = _rows_map_from_rows(hud.info_panel.get_rows())
	_expect(hud.has_info_panel()
			and hud.info_panel.get_title_text() == gold_stack.get_panel_name()
			and String(rows.get("Quantity", "")) == str(gold_stack.quantity)
			and String(rows.get("Weight", ""))
					== "%.1f kg (%.1f kg total)" % [
						gold_data.weight,
						gold_data.weight * float(gold_stack.quantity)]
			and turn_manager.spent_actions == spent_before,
			"Ground stack Info should show the representative and total.")
	hud.handle_input(_action_event(&"escape"))


func _open_info(hud: Hud, universe: InfoTestUniverse, actor: Entity,
		sword: Item) -> void:
	_begin_turn(universe.turn_manager as CountingTurnManager,
			universe.turn_manager.actions as InfoActionRecorder, actor)
	_right_click(hud, _row_center(hud.inventory_panel, sword))
	universe._on_choice_activated(&"info")


func _begin_turn(turn_manager: CountingTurnManager,
		actions: InfoActionRecorder, actor: Entity) -> void:
	turn_manager.state = TurnManager.State.PLAYER
	turn_manager.current_actor = actor
	actions.calls.clear()
	actions.acted = false


func _meta_row_center(panel: HudPanel, meta: Variant) -> Vector2:
	var rows: Array[Dictionary] = panel.get_rows()
	for index: int in rows.size():
		if rows[index].get("meta") == meta:
			return panel._row_nodes[index].get_global_rect().get_center()
	return Vector2(-9999, -9999)


func _right_click(hud: Hud, position: Vector2) -> void:
	hud._input(_mouse_event(MOUSE_BUTTON_RIGHT, position))


func _mouse_event(button_index: int, position: Vector2,
		double_click: bool = false) -> InputEventMouseButton:
	var event: InputEventMouseButton = InputEventMouseButton.new()
	event.button_index = button_index
	event.pressed = true
	event.position = position
	event.double_click = double_click
	return event


func _action_event(action: StringName) -> InputEventAction:
	var event: InputEventAction = InputEventAction.new()
	event.action = action
	event.pressed = true
	return event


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


func _rows_map(info: Dictionary) -> Dictionary:
	return _rows_map_from_rows(_flatten_rows(info))


func _rows_map_from_rows(rows: Array) -> Dictionary:
	var result: Dictionary = {}
	for row_value: Variant in rows:
		if row_value is Dictionary:
			var row: Dictionary = row_value as Dictionary
			result[String(row.get("label", ""))] = String(row.get("value", ""))
	return result


func _flatten_rows(info: Dictionary) -> Array:
	var result: Array = []
	var sections: Array = info.get("sections", [])
	for section_value: Variant in sections:
		if section_value is Dictionary:
			var section_rows: Array = (section_value as Dictionary).get("rows", [])
			result.append_array(section_rows)
	return result


func _all_text(info: Dictionary) -> String:
	var parts: Array[String] = [String(info.get("title", ""))]
	for value: Variant in _rows_map(info).values():
		parts.append(String(value))
	return " ".join(parts)


func _expected_damage(weapon_data: WeaponData, enchantment_level: int) -> String:
	var bonus: int = weapon_data.damage_bonus + enchantment_level
	var text: String = "%dd%d" % [weapon_data.damage_dice, weapon_data.damage_sides]
	if bonus > 0:
		text += "+%d" % bonus
	elif bonus < 0:
		text += "%d" % bonus
	return text


func _expected_bonus(bonus: int) -> String:
	return ("+%d" % bonus) if bonus > 0 else ("%d" % bonus)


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
