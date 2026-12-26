extends Node

## Self Action panel (phase 2B): right-clicking the active entity (or the
## action_menu key) opens SELF_ACTION with Wait always, Use stairs /
## Use teleport pad only when standing on one (stairs winning ties),
## executed directly with the turn spent once; a right double-click
## still enters ranged mode, escape cancels, and a dimmed row refuses
## without closing the panel or spending the turn.

class SelfTestUniverse:
	extends Universe

	var cursor_tile: Vector2i = Vector2i.ZERO

	func _ready() -> void:
		# The test wires every member by hand (see mouse_stairs test).
		pass

	func _world_tile_at_cursor() -> Vector2i:
		return cursor_tile


class SelfActionRecorder:
	extends EntityActions

	var wait_calls: Array[Entity] = []
	var stairs_calls: Array[Stairs] = []
	var pad_calls: Array[TeleportPad] = []
	var acted: bool = false

	func wait(entity: Entity) -> bool:
		wait_calls.append(entity)
		var result: bool = super(entity)
		acted = result
		return result

	func use_stairs(_entity: Entity, stairs: Stairs) -> bool:
		stairs_calls.append(stairs)
		acted = true
		return true

	func use_teleport_pad(_entity: Entity, pad: TeleportPad) -> bool:
		pad_calls.append(pad)
		acted = true
		return true

	func has_acted() -> bool:
		return acted


class CountingTurnManager:
	extends TurnManager

	var spent_actions: int = 0

	func on_player_action() -> void:
		if state == State.PLAYER and actions and actions.has_acted():
			spent_actions += 1


var failures: PackedStringArray = []
var _equipment_items: Array[Item] = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	await _test_self_action_panel()
	if failures.is_empty():
		print("Self action panel tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _test_self_action_panel() -> void:
	var main_hand: AnatomyData = load(
			"res://resources/bodyparts/shared/main_hand.tres") as AnatomyData
	var quiver: AnatomyData = load(
			"res://resources/bodyparts/shared/quiver.tres") as AnatomyData
	var bow_data: WeaponData = load(
			"res://resources/items/weapons/bow.tres") as WeaponData
	var arrow_data: WeaponData = load(
			"res://resources/items/weapons/arrow.tres") as WeaponData
	_expect(main_hand != null and quiver != null and bow_data != null
			and arrow_data != null, "Self panel test content should load.")
	if not main_hand or not quiver or not bow_data or not arrow_data:
		return
	_expect(InputMap.has_action(&"action_menu"),
			"The action_menu input action should be bound.")

	var race: RaceData = RaceData.new()
	var body: BodyData = BodyData.new()
	body.anatomy = [main_hand, quiver]
	race.body = body
	var entity_data: EntityData = EntityData.new()
	entity_data.race = race
	var actor: Entity = _make_entity(entity_data)
	var bow: Item = _make_equipment_item(bow_data)
	var arrow: Item = _make_equipment_item(arrow_data)
	_equip(actor, main_hand, bow)
	_equip(actor, quiver, arrow)

	var universe: SelfTestUniverse = SelfTestUniverse.new()
	var hud_scene: PackedScene = load("res://scenes/hud/hud.tscn")
	var hud: Hud = hud_scene.instantiate() as Hud
	hud.name = "Hud"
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

	var level: Level = Level.new()
	universe.add_child(level)
	var board: Board = Board.new()
	board.name = "Board"
	level.add_child(board)
	level.board = board
	var items_node: Node2D = Node2D.new()
	items_node.name = "Items"
	level.add_child(items_node)
	var entities_node: Node2D = Node2D.new()
	entities_node.name = "Entities"
	level.add_child(entities_node)
	var decals_node: Node2D = Node2D.new()
	decals_node.name = "Decals"
	level.add_child(decals_node)

	var stairs: Stairs = Stairs.new()
	stairs.name = "StairsUp"
	stairs.direction = Helper.StairsDirection.UP
	decals_node.add_child(stairs)
	board.place(stairs, Vector2i(2, 0))
	var pad: TeleportPad = TeleportPad.new()
	pad.name = "PortalPad"
	decals_node.add_child(pad)
	board.place(pad, Vector2i(4, 0))
	var pad_destination: TeleportPad = TeleportPad.new()
	pad_destination.name = "PortalPadDest"
	decals_node.add_child(pad_destination)
	board.place(pad_destination, Vector2i(6, 0))
	pad.destination = pad_destination
	pad_destination.destination = pad

	entities_node.add_child(actor)
	board.place(actor, Vector2i.ZERO)

	var actions: SelfActionRecorder = SelfActionRecorder.new()
	turn_manager.add_child(actions)
	actions.board = board
	actions.perception = Perception.new(board)
	turn_manager.actions = actions
	turn_manager.perception = actions.perception

	add_child(universe)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame

	level.board = board
	universe.hud = hud
	universe.turn_manager = turn_manager
	universe.active_level = level
	universe.party = [actor]
	universe.current_player_entity = actor
	hud.choice_activated.connect(universe._on_choice_activated)
	hud.outside_right_double_click.connect(
			universe._on_outside_right_double_click)
	actions.stairs_confirmation_requested.connect(
			universe._on_stairs_confirmation_requested)
	Journal.speaker = actor

	_test_builder(actor, stairs, pad)
	_test_bare_panel_and_wait(
			universe, hud, turn_manager, actions, actor, board)
	_test_stairs_and_pad_choices(
			universe, hud, turn_manager, actions, actor, board, stairs, pad)
	_test_double_click_ranged(
			universe, hud, turn_manager, actions, actor, board)
	_test_action_menu_and_escape(
			universe, hud, turn_manager, actions, actor, board)
	_test_directional_selection_and_confirm(
			universe, hud, turn_manager, actions, actor, board)
	_test_dim_refusal(universe, hud, turn_manager, actions, actor, board)
	_test_use_stairs_key(universe, hud, turn_manager, actions, actor, board, stairs)

	Journal.speaker = null
	universe.free()
	for item: Item in _equipment_items:
		if is_instance_valid(item):
			item.free()


func _test_builder(actor: Entity, stairs: Stairs, pad: TeleportPad) -> void:
	_expect(_metas(SelfActions.get_choices(actor, {})) == [&"wait"],
			"A bare entity should only offer Wait (no Jump without its "
			+ "property, no Strike yet).")
	_expect(_metas(SelfActions.get_choices(actor, {"stairs": stairs}))
			== [&"wait", &"use_stairs"],
			"Standing on stairs should add Use stairs.")
	_expect(_metas(SelfActions.get_choices(actor, {"pad": pad}))
			== [&"wait", &"use_teleport_pad"],
			"Standing on a usable pad should add Use teleport pad.")
	_expect(_metas(SelfActions.get_choices(
					actor, {"stairs": stairs, "pad": pad}))
			== [&"wait", &"use_stairs"],
			"Stairs should win over a pad on the same tile.")
	_expect(SelfActions.get_choices(null, {}).is_empty(),
			"No entity should offer no choices.")


func _test_bare_panel_and_wait(universe: SelfTestUniverse, hud: Hud,
		turn_manager: CountingTurnManager, actions: SelfActionRecorder,
		actor: Entity, board: Board) -> void:
	_begin_turn(universe, turn_manager, actions, actor)
	board.place(actor, Vector2i.ZERO)
	universe.cursor_tile = Vector2i.ZERO
	universe.held_move = HeldMove.new()
	universe.held_move.start(&"right", actor)
	universe._path_move_active = true
	universe._unhandled_input(_mouse_event(MOUSE_BUTTON_RIGHT, false))
	_expect(hud.has_confirmation()
			and universe._confirmation_kind
					== Universe.ConfirmationKind.SELF_ACTION
			and hud.action_panel.title == "Aria"
			and _row_texts(hud) == ["Wait", "Cancel"]
			and _row_metas(hud) == [&"wait", &"cancel"],
			"Right-clicking the bare own tile should open the self panel.")
	_expect(not universe.held_move.active
			and not universe._path_move_active,
			"Opening the self panel should cancel held and path moves.")
	Journal.clear()
	universe._on_choice_activated(&"wait")
	_expect(not hud.has_confirmation()
			and actions.wait_calls == [actor]
			and turn_manager.state == TurnManager.State.IDLE
			and _journal_contains("waits"),
			"Wait should go through request_wait and spend exactly one "
			+ "action.")


func _test_stairs_and_pad_choices(universe: SelfTestUniverse, hud: Hud,
		turn_manager: CountingTurnManager, actions: SelfActionRecorder,
		actor: Entity, board: Board, stairs: Stairs, pad: TeleportPad) -> void:
	_begin_turn(universe, turn_manager, actions, actor)
	board.place(actor, Vector2i(2, 0))
	universe.cursor_tile = Vector2i(2, 0)
	universe._unhandled_input(_mouse_event(MOUSE_BUTTON_RIGHT, false))
	_expect(hud.has_confirmation()
			and _row_metas(hud) == [&"wait", &"use_stairs", &"cancel"],
			"The self panel on stairs should offer Use stairs.")
	var spent_before: int = turn_manager.spent_actions
	universe._on_choice_activated(&"use_stairs")
	_expect(actions.stairs_calls == [stairs]
			and turn_manager.spent_actions == spent_before + 1
			and not hud.has_confirmation()
			and universe._confirmation_kind == Universe.ConfirmationKind.NONE,
			"Use stairs should run directly (no second prompt) and "
			+ "spend one action.")

	_begin_turn(universe, turn_manager, actions, actor)
	board.place(actor, Vector2i(4, 0))
	universe.cursor_tile = Vector2i(4, 0)
	universe._unhandled_input(_mouse_event(MOUSE_BUTTON_RIGHT, false))
	_expect(hud.has_confirmation()
			and _row_metas(hud)
					== [&"wait", &"use_teleport_pad", &"cancel"],
			"The self panel on a pad should offer Use teleport pad.")
	spent_before = turn_manager.spent_actions
	universe._on_choice_activated(&"use_teleport_pad")
	_expect(actions.pad_calls == [pad]
			and turn_manager.spent_actions == spent_before + 1
			and not hud.has_confirmation(),
			"Use teleport pad should run directly and spend one action.")

	# Cancel dismisses without acting.
	_begin_turn(universe, turn_manager, actions, actor)
	universe._unhandled_input(_mouse_event(MOUSE_BUTTON_RIGHT, false))
	universe._on_choice_activated(&"cancel")
	_expect(not hud.has_confirmation()
			and actions.wait_calls.is_empty()
			and actions.stairs_calls.is_empty()
			and actions.pad_calls.is_empty(),
			"Cancel should dismiss the self panel doing nothing.")


func _test_double_click_ranged(universe: SelfTestUniverse, hud: Hud,
		turn_manager: CountingTurnManager, actions: SelfActionRecorder,
		actor: Entity, board: Board) -> void:
	_begin_turn(universe, turn_manager, actions, actor)
	board.place(actor, Vector2i.ZERO)
	universe.cursor_tile = Vector2i.ZERO
	universe._unhandled_input(_mouse_event(MOUSE_BUTTON_RIGHT, false))
	_expect(hud.has_confirmation()
			and universe._confirmation_kind
					== Universe.ConfirmationKind.SELF_ACTION,
			"The first right press should open the self panel.")
	universe._unhandled_input(_mouse_event(MOUSE_BUTTON_RIGHT, true))
	_expect(not hud.has_confirmation()
			and universe.aim_controller.is_active(),
			"The second right press should dismiss into ranged mode.")
	universe.aim_controller.cancel()

	# The live path: the HUD consumes the second press in _input before
	# _unhandled_input, so it must relay there instead of cancelling.
	universe._unhandled_input(_mouse_event(MOUSE_BUTTON_RIGHT, false))
	_expect(hud.has_confirmation(),
			"The first right press should reopen the self panel.")
	hud._handle_mouse_click(Vector2(-1, -1), MOUSE_BUTTON_RIGHT, true)
	_expect(not hud.has_confirmation()
			and universe.aim_controller.is_active(),
			"The second right press through the HUD should dismiss into "
			+ "ranged mode.")
	universe.aim_controller.cancel()


func _test_action_menu_and_escape(universe: SelfTestUniverse, hud: Hud,
		turn_manager: CountingTurnManager, actions: SelfActionRecorder,
		actor: Entity, board: Board) -> void:
	_begin_turn(universe, turn_manager, actions, actor)
	board.place(actor, Vector2i.ZERO)
	universe._unhandled_input(_action_event(&"action_menu"))
	_expect(hud.has_confirmation()
			and universe._confirmation_kind
					== Universe.ConfirmationKind.SELF_ACTION,
			"The action_menu key should open the self panel.")
	var spent_before: int = turn_manager.spent_actions
	_expect(universe.handle_escape() and not hud.has_confirmation()
			and universe._confirmation_kind
					== Universe.ConfirmationKind.NONE
			and turn_manager.spent_actions == spent_before,
			"Escape should cancel the self panel without spending.")


func _test_directional_selection_and_confirm(universe: SelfTestUniverse,
		hud: Hud, turn_manager: CountingTurnManager,
		actions: SelfActionRecorder, actor: Entity, board: Board) -> void:
	_expect(InputMap.has_action(&"confirm"),
			"The confirm input action should exist.")
	var has_enter: bool = false
	var has_kp_enter: bool = false
	var has_joypad: bool = false
	for event: InputEvent in InputMap.action_get_events(&"confirm"):
		if event is InputEventKey:
			var key_event: InputEventKey = event as InputEventKey
			has_enter = has_enter or key_event.physical_keycode == KEY_ENTER
			has_kp_enter = has_kp_enter or (
					key_event.physical_keycode == KEY_KP_ENTER)
		elif event is InputEventJoypadButton:
			has_joypad = has_joypad or (
					(event as InputEventJoypadButton).button_index
					== JOY_BUTTON_A)
	_expect(has_enter and has_kp_enter and has_joypad,
			"confirm should bind Enter, keypad Enter and joypad A.")

	_begin_turn(universe, turn_manager, actions, actor)
	board.place(actor, Vector2i.ZERO)
	universe._unhandled_input(_action_event(&"action_menu"))
	_expect(hud.has_confirmation()
			and hud.get_selected_choice() == &"cancel",
			"Precondition: the bare self panel should open with Cancel "
			+ "selected.")
	var spent_before: int = turn_manager.spent_actions
	universe._unhandled_input(_action_event(&"up"))
	_expect(hud.has_confirmation()
			and hud.get_selected_choice() == &"wait"
			and board.get_origin(actor) == Vector2i.ZERO
			and turn_manager.spent_actions == spent_before,
			"A plain Up press should select the previous row without "
			+ "dismissing the panel, moving or spending.")
	universe._unhandled_input(_action_event(&"left"))
	universe._unhandled_input(_action_event(&"wait"))
	_expect(hud.has_confirmation()
			and hud.get_selected_choice() == &"wait"
			and actions.wait_calls.is_empty()
			and board.get_origin(actor) == Vector2i.ZERO
			and turn_manager.spent_actions == spent_before,
			"Left should be swallowed and Wait should not leak past "
			+ "the open panel.")
	universe._unhandled_input(_action_event(&"confirm"))
	_expect(not hud.has_confirmation()
			and actions.wait_calls == [actor],
			"Confirm (Enter) should activate the selected row instead "
			+ "of falling through to Take.")


func _test_dim_refusal(universe: SelfTestUniverse, hud: Hud,
		turn_manager: CountingTurnManager, actions: SelfActionRecorder,
		actor: Entity, board: Board) -> void:
	_begin_turn(universe, turn_manager, actions, actor)
	board.place(actor, Vector2i.ZERO)
	var dim_choices: Array[Dictionary] = [
		{"text": "Wait", "meta": &"wait", "dim": true,
			"refusal": "CAN'T TEST"},
	]
	universe._confirmation_kind = Universe.ConfirmationKind.SELF_ACTION
	universe._confirmation_payload = {
		"entity": actor,
		"choices": dim_choices,
		"stairs": null,
		"pad": null,
	}
	hud.show_choices("Aria", dim_choices)
	Journal.clear()
	var spent_before: int = turn_manager.spent_actions
	universe._on_choice_activated(&"wait")
	_expect(hud.has_confirmation()
			and universe._confirmation_kind
					== Universe.ConfirmationKind.SELF_ACTION
			and actions.wait_calls.is_empty()
			and turn_manager.spent_actions == spent_before
			and _journal_contains("CAN'T TEST"),
			"A dimmed row should refuse, keep the panel open and spend "
			+ "nothing.")
	universe._dismiss_confirmation()


## The use_stairs key keeps its existing Yes/No flow; only the
## right-click route changed to the self panel.
func _test_use_stairs_key(universe: SelfTestUniverse, hud: Hud,
		turn_manager: CountingTurnManager, actions: SelfActionRecorder,
		actor: Entity, board: Board, stairs: Stairs) -> void:
	_begin_turn(universe, turn_manager, actions, actor)
	board.place(actor, Vector2i(2, 0))
	universe._unhandled_input(_action_event(&"use_stairs"))
	_expect(hud.has_confirmation()
			and universe._confirmation_kind == Universe.ConfirmationKind.STAIRS
			and hud.action_panel.title == "StairsUp"
			and _row_texts(hud) == ["Climb", "Cancel"],
			"The use_stairs key should still open the stairs prompt.")
	var spent_before: int = turn_manager.spent_actions
	universe._on_choice_activated(true)
	_expect(actions.stairs_calls == [stairs]
			and turn_manager.spent_actions == spent_before + 1
			and not hud.has_confirmation(),
			"Confirming the stairs prompt should use the stairs and "
			+ "spend one action.")


func _begin_turn(universe: Universe, turn_manager: CountingTurnManager,
		actions: SelfActionRecorder, actor: Entity) -> void:
	turn_manager.state = TurnManager.State.PLAYER
	turn_manager.current_actor = actor
	actions.wait_calls.clear()
	actions.stairs_calls.clear()
	actions.pad_calls.clear()
	actions.acted = false
	actions.begin_turn(actor)
	actions.board = universe.board


func _journal_contains(fragment: String) -> bool:
	for entry: String in Journal.entries:
		if entry.contains(fragment):
			return true
	return false


func _mouse_event(button_index: int, double_click: bool) -> InputEventMouseButton:
	var event: InputEventMouseButton = InputEventMouseButton.new()
	event.button_index = button_index
	event.pressed = true
	event.double_click = double_click
	return event


func _action_event(action: StringName) -> InputEventAction:
	var event: InputEventAction = InputEventAction.new()
	event.action = action
	event.pressed = true
	return event


func _row_texts(hud: Hud) -> Array:
	var texts: Array = []
	for row: Dictionary in hud.action_panel.get_rows():
		texts.append(row.get("text"))
	return texts


func _row_metas(hud: Hud) -> Array:
	var metas: Array = []
	for row: Dictionary in hud.action_panel.get_rows():
		metas.append(row.get("meta"))
	return metas


func _metas(choices: Array[Dictionary]) -> Array[StringName]:
	var result: Array[StringName] = []
	for choice: Dictionary in choices:
		result.append(choice.get("meta"))
	return result


func _make_entity(entity_data: EntityData) -> Entity:
	var entity: Entity = Entity.new()
	entity.data = entity_data
	entity.display_name = "Aria"
	entity.is_playable = true
	entity.walkable = false
	entity.team = Helper.EntityTeam.FRIEND
	var polygon: Polygon2D = Polygon2D.new()
	polygon.polygon = PackedVector2Array([
		Vector2(-8, -8), Vector2(8, -8), Vector2(8, 8), Vector2(-8, 8),
	])
	entity.add_child(polygon)
	return entity


func _make_equipment_item(item_data: ItemData) -> Item:
	var item: Item = Item.new()
	item.data = item_data
	_equipment_items.append(item)
	return item


func _equip(entity: Entity, part: AnatomyData, item: Item) -> void:
	var slot_items: Array = entity.equipment.get(part, [])
	slot_items.append(item)
	entity.equipment[part] = slot_items
	item.is_equipped = true


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
