extends Node

class InventoryActionRecorder:
	extends EntityActions

	var calls: Array[StringName] = []
	var equip_slots: Array[AnatomyData] = []
	var succeeds: bool = true

	func drop(_actor: Entity, _item: Item, _amount: int = -1) -> bool:
		calls.append(&"drop")
		return succeeds

	func drink(_actor: Entity, _item: Item) -> bool:
		calls.append(&"drink")
		return succeeds

	func read(_actor: Entity, _item: Item) -> bool:
		calls.append(&"read")
		return succeeds

	func equip(_actor: Entity, _item: Item,
			preferred_slot: AnatomyData = null,
			_merge_matching_equipped_stack: bool = false) -> Entity.EquipResult:
		calls.append(&"equip")
		equip_slots.append(preferred_slot)
		return Entity.EquipResult.EQUIPPED

	func has_acted() -> bool:
		return true

	func end_turn() -> bool:
		return true


class PathMoveTestTurnManager:
	extends TurnManager

	func on_player_action() -> void:
		pass


class TeleportPathTestUniverse:
	extends Universe

	func _find_known_path(
			_actor: Entity, _destination: Vector2i) -> Array[Vector2i]:
		return [Vector2i.RIGHT]


var failures: PackedStringArray = []
var activated_choices: Array[Variant] = []
var player_action_actors: Array[Entity] = []
var inventory_activations: Array[Item] = []
var inventory_activation_buttons: Array[int] = []
var inventory_selections: Array[Item] = []
var menu_requests: Array[Dictionary] = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	var hud_scene: PackedScene = load("res://scenes/hud/hud.tscn")
	var hud: Hud = hud_scene.instantiate() as Hud
	add_child(hud)
	await get_tree().process_frame
	await get_tree().process_frame

	var first_inventory_data: ItemData = ItemData.new()
	first_inventory_data.name = "First inventory item"
	var first_inventory_item: Item = Item.new()
	first_inventory_item.data = first_inventory_data
	var second_inventory_data: ItemData = ItemData.new()
	second_inventory_data.name = "Second inventory item"
	var second_inventory_item: Item = Item.new()
	second_inventory_item.data = second_inventory_data
	hud.inventory_item_activated.connect(_record_inventory_activation)
	hud.item_menu_requested.connect(_record_item_menu)
	hud.inventory_selection_changed.connect(_record_inventory_selection)
	hud.inventory_panel.set_collapsed(false)
	hud.set_inventory([first_inventory_item, second_inventory_item])
	await _wait_for_layout()
	var second_row: Control = hud.inventory_panel._row_nodes[1] as Control
	var second_row_position: Vector2 = second_row.get_global_rect().get_center()
	var single_left_click: InputEventMouseButton = InputEventMouseButton.new()
	single_left_click.button_index = MOUSE_BUTTON_LEFT
	single_left_click.pressed = true
	single_left_click.position = second_row_position
	hud._input(single_left_click)
	_expect(
			hud.get_selected_inventory_item() == second_inventory_item
			and inventory_selections == [second_inventory_item],
			"A single left-click should select the Inventory row.")
	_expect(
			inventory_activations.is_empty(),
			"A single left-click should not activate the Inventory item.")
	var double_left_click: InputEventMouseButton = InputEventMouseButton.new()
	double_left_click.button_index = MOUSE_BUTTON_LEFT
	double_left_click.pressed = true
	double_left_click.double_click = true
	double_left_click.position = second_row_position
	hud._input(double_left_click)
	_expect(
			inventory_activations == [second_inventory_item]
			and inventory_activation_buttons == [MOUSE_BUTTON_LEFT],
			"A double left-click should activate the selected Inventory item.")
	var single_right_click: InputEventMouseButton = InputEventMouseButton.new()
	single_right_click.button_index = MOUSE_BUTTON_RIGHT
	single_right_click.pressed = true
	single_right_click.position = second_row_position
	hud._input(single_right_click)
	_expect(
			inventory_activations == [second_inventory_item]
			and inventory_activation_buttons == [MOUSE_BUTTON_LEFT]
			and menu_requests.size() == 1
			and (menu_requests[0].get("items") as Array).size() == 1
			and (menu_requests[0].get("items") as Array)[0] == second_inventory_item
			and menu_requests[0].get("source") == &"inventory",
			"A single right-click should request the item menu, not activate "
			+ "the item.")
	_test_inventory_action_routing()
	await _test_equip_slot_choice_routing()
	_test_mouse_path_onto_pad_stays()

	hud.journal_panel.set_collapsed(true)
	Journal.add("An entry while the Journal is collapsed")
	_expect(
			hud.journal_button.is_halo_visible(),
			"A new Journal entry should cue the collapsed Journal button.")
	hud.journal_panel.set_collapsed(false)
	_expect(
			not hud.journal_button.is_halo_visible(),
			"Opening the Journal should clear its cue.")
	Journal.add("An entry while the Journal is open")
	hud.journal_panel.set_collapsed(true)
	_expect(
			not hud.journal_button.is_halo_visible(),
			"Entries added while open should not cue the Journal when collapsed.")

	for index: int in 12:
		Journal.add("Collapsed entry %d" % index)
	await get_tree().process_frame
	await get_tree().process_frame
	_expect(
			hud.journal_button.is_halo_visible(),
			"Additional entries should keep the Journal cue active while collapsed.")
	hud.journal_panel.set_collapsed(false)
	await get_tree().process_frame
	await get_tree().process_frame
	_expect(
			not hud.journal_button.is_halo_visible(),
			"Opening the Journal should clear the cue after collapsed updates.")
	var journal_scrollbar: VScrollBar = (
			hud.journal_panel._body.get_v_scroll_bar())
	_expect(
			journal_scrollbar.max_value > 0
			and hud.journal_panel._body.scroll_vertical
			== int(journal_scrollbar.max_value - journal_scrollbar.page),
			"Opening the Journal should show its latest entry after collapsed updates.")

	var scroll_rows: Array[Dictionary] = []
	for index: int in 24:
		scroll_rows.append({
			"text": "Scrollable row %d" % index,
			"meta": StringName("scroll_%d" % index),
		})
	hud.inventory_panel.set_collapsed(false)
	hud.ground_panel.set_collapsed(false)
	hud.inventory_panel.set_rows(scroll_rows, &"scroll_0")
	hud.ground_panel.set_rows(scroll_rows, &"scroll_0")
	await _wait_for_layout()
	var inventory_scroll_bar: VScrollBar = (
			hud.inventory_panel._body.get_v_scroll_bar())
	var ground_scroll_bar: VScrollBar = (
			hud.ground_panel._body.get_v_scroll_bar())
	var inventory_max_scroll: int = int(
			inventory_scroll_bar.max_value - inventory_scroll_bar.page)
	var ground_max_scroll: int = int(
			ground_scroll_bar.max_value - ground_scroll_bar.page)
	_expect(
			inventory_max_scroll > 0 and ground_max_scroll > 0,
			"Inventory and Ground rows should create independent scroll ranges.")
	var inventory_scroll: int = int(inventory_max_scroll * 0.4)
	var ground_scroll: int = int(ground_max_scroll * 0.7)
	hud.inventory_panel._body.scroll_vertical = inventory_scroll
	hud.ground_panel._body.scroll_vertical = ground_scroll
	hud.inventory_panel.set_rows(scroll_rows, &"scroll_0")
	hud.ground_panel.set_rows(scroll_rows, &"scroll_0")
	await _wait_for_layout()
	_expect(
			hud.inventory_panel._body.scroll_vertical == inventory_scroll,
			"Inventory refreshes should preserve its scroll offset.")
	_expect(
			hud.ground_panel._body.scroll_vertical == ground_scroll,
			"Ground refreshes should preserve its independent scroll offset.")
	hud.inventory_panel.set_collapsed(true)
	hud.inventory_panel.set_rows(scroll_rows, &"scroll_0")
	await _wait_for_layout()
	hud.inventory_panel.set_collapsed(false)
	await _wait_for_layout()
	_expect(
			hud.inventory_panel._body.scroll_vertical == inventory_scroll,
			"Inventory refreshes while collapsed should preserve its scroll offset.")
	var short_rows: Array[Dictionary] = [
		{"text": "Only row", "meta": &"only_row"},
	]
	hud.inventory_panel.set_rows(short_rows, &"only_row")
	hud.ground_panel.set_rows(short_rows, &"only_row")
	await _wait_for_layout()
	_expect(
			hud.inventory_panel._body.scroll_vertical == 0
			and hud.ground_panel._body.scroll_vertical == 0,
			"Removing rows should clamp both offsets to the new scroll range.")

	hud.choice_activated.connect(_record_choice)
	hud.show_choices("Modal", [{"text": "Confirm", "meta": true}], false)
	_expect(
			hud._handle_mouse_click(Vector2(-1, -1), MOUSE_BUTTON_LEFT),
			"A left click outside an open choice panel should be consumed.")
	_expect(
			activated_choices == [&"cancel"],
			"A left click outside choices should request dismissal only.")
	_expect(
			hud._handle_mouse_click(Vector2(-1, -1), MOUSE_BUTTON_RIGHT)
			and activated_choices == [&"cancel", &"cancel"],
			"A right click outside choices should cancel like a left click.")
	hud.dismiss_confirmation()

	var world_universe: Universe = Universe.new()
	var wait_level: Level = Level.new()
	var wait_board: Board = Board.new()
	wait_level.board = wait_board
	var player: Entity = Entity.new()
	player.is_playable = true
	wait_board.place(player, Vector2i.ZERO)
	var overlay: Base = Base.new()
	wait_board.place(overlay, Vector2i.ZERO)
	var wait_hud: Hud = Hud.new()
	var wait_turn_manager: TurnManager = TurnManager.new()
	var wait_actions: EntityActions = EntityActions.new()
	wait_actions.board = wait_board
	wait_actions.begin_turn(player)
	wait_actions.board = wait_board
	wait_turn_manager.actions = wait_actions
	wait_turn_manager.state = TurnManager.State.PLAYER
	wait_turn_manager.current_actor = player
	world_universe.hud = wait_hud
	world_universe.turn_manager = wait_turn_manager
	world_universe.active_level = wait_level
	world_universe.current_player_entity = player
	wait_turn_manager.player_action_performed.connect(_record_player_action)
	world_universe._handle_world_double_click(Vector2i.ZERO)
	_expect(
			player_action_actors.has(player),
			"Double-clicking the player on a non-interactable element should wait.")

	var open_door: Door = Door.new()
	open_door._is_open = true
	open_door.walkable = true
	wait_board.place(open_door, Vector2i.RIGHT)
	wait_turn_manager.state = TurnManager.State.PLAYER
	wait_turn_manager.current_actor = player
	wait_actions.begin_turn(player)
	wait_actions.board = wait_board
	world_universe._on_world_secondary_clicked(Vector2i.RIGHT, open_door)
	_expect(
			world_universe._path_move_active
			and world_universe._path_move_kind == Universe.PathMoveKind.INTERACTION
			and world_universe._path_move_target == open_door,
			"Right-click interaction should route through the adjacent-choice path.")
	world_universe._cancel_path_move()
	wait_actions.begin_turn(player)
	wait_actions.board = wait_board
	_expect(
			wait_actions.bump(player, Vector2i.RIGHT),
			"Movement should enter an open Door instead of opening its choices.")
	_expect(
			wait_board.get_origin(player) == Vector2i.RIGHT,
			"Movement into a walkable choice-bearing Door should occupy its tile.")
	wait_board.place(player, Vector2i.ZERO)
	wait_actions.begin_turn(player)
	wait_actions.board = wait_board
	_expect(
			not wait_actions.bump(player, Vector2i.RIGHT, false, true, true),
			"Explicit interaction should still open choices for an open Door.")
	_expect(
			wait_board.get_origin(player) == Vector2i.ZERO
			and not wait_actions.has_acted(),
			"Opening choices for a walkable Door should not move or spend an action.")

	world_universe.free()
	wait_hud.free()
	wait_turn_manager.free()
	wait_actions.free()
	wait_board.free()
	wait_level.free()
	player.free()
	overlay.free()
	open_door.free()

	var ground_data: ItemData = ItemData.new()
	ground_data.name = "Ground token"
	var ground_item: Item = Item.new()
	ground_item.data = ground_data
	hud.ground_panel.set_collapsed(true)
	hud.ground_panel.set_rows([])
	hud.set_ground([ground_item])
	_expect(
			hud.ground_button.is_halo_visible(),
			"Ground items should cue the collapsed Ground button.")
	hud.ground_panel.set_collapsed(false)
	_expect(
			not hud.ground_button.is_halo_visible(),
			"Opening the Ground panel should hide its cue.")
	hud.ground_panel.set_collapsed(true)
	_expect(
			hud.ground_button.is_halo_visible(),
			"Remaining ground items should cue the collapsed Ground button again.")
	hud.set_ground([])
	await _wait_for_layout()
	_expect(
			not hud.ground_button.is_halo_visible(),
			"Removing the ground items should clear the Ground cue.")

	Journal.clear()
	hud.free()
	first_inventory_item.free()
	second_inventory_item.free()
	ground_item.free()
	if failures.is_empty():
		print("HUD cue tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _expect(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


func _record_choice(choice: Variant) -> void:
	activated_choices.append(choice)


func _record_player_action(actor: Entity) -> void:
	player_action_actors.append(actor)


func _record_inventory_activation(item: Item, button_index: int) -> void:
	inventory_activations.append(item)
	inventory_activation_buttons.append(button_index)


func _record_inventory_selection(item: Item) -> void:
	inventory_selections.append(item)


func _record_item_menu(items: Array[Item], source: StringName) -> void:
	menu_requests.append({"items": items, "source": source})


func _test_mouse_path_onto_pad_stays() -> void:
	var test_universe: TeleportPathTestUniverse = (
			TeleportPathTestUniverse.new())
	var level: Level = Level.new()
	var board: Board = Board.new()
	level.board = board
	var actor: Entity = Entity.new()
	actor.is_playable = true
	var source: TeleportPad = TeleportPad.new()
	var destination: TeleportPad = TeleportPad.new()
	source.destination = destination
	board.place(actor, Vector2i.ZERO)
	board.place(source, Vector2i.RIGHT)
	board.place(destination, Vector2i(5, 0))

	var actions: EntityActions = EntityActions.new()
	actions.begin_turn(actor)
	actions.board = board
	var turn_manager: PathMoveTestTurnManager = (
			PathMoveTestTurnManager.new())
	turn_manager.actions = actions
	turn_manager.current_actor = actor
	turn_manager.state = TurnManager.State.PLAYER
	test_universe.active_level = level
	test_universe.hud = Hud.new()
	test_universe.turn_manager = turn_manager
	var previous_speaker: Entity = Journal.speaker
	test_universe.current_player_entity = actor
	Journal.speaker = null
	test_universe._start_path_move(Vector2i.RIGHT)
	test_universe._process_path_move(1.0)
	test_universe._process_path_move(1.0)

	_expect(
			board.get_origin(actor) == Vector2i.RIGHT,
			"Stepping onto a TeleportPad should rest on it: a plain "
			+ "click-to-move never teleports.")
	_expect(
			not test_universe._path_move_active
			and test_universe._path_move_destination == Vector2i.ZERO,
			"A mouse path should stop and clear its destination on arrival.")

	Journal.speaker = previous_speaker
	test_universe.hud.free()
	test_universe.free()
	turn_manager.free()
	actions.free()
	level.free()
	board.free()
	actor.free()
	source.free()
	destination.free()


func _test_inventory_action_routing() -> void:
	var test_universe: Universe = Universe.new()
	var actor: Entity = Entity.new()
	actor.is_playable = true
	var turn_manager: TurnManager = TurnManager.new()
	var actions: InventoryActionRecorder = InventoryActionRecorder.new()
	turn_manager.actions = actions
	test_universe.current_player_entity = actor
	test_universe.turn_manager = turn_manager

	var flask: GlassFlask = GlassFlask.new()
	var book: Item = Item.new()
	book.data = BookData.new()
	var scroll: Item = Item.new()
	scroll.data = ScrollData.new()
	var generic_item: Item = Item.new()
	generic_item.data = ItemData.new()
	var equipped_flask: GlassFlask = GlassFlask.new()
	equipped_flask.is_equipped = true
	actor.inventory = [flask, book, scroll, generic_item, equipped_flask]

	_begin_recorded_turn(turn_manager, actor)
	test_universe._on_inventory_item_activated(flask, MOUSE_BUTTON_LEFT)
	_expect(
			actions.calls == [&"drink"],
			"Double-left activation should drink a flask.")
	actions.calls.clear()
	_begin_recorded_turn(turn_manager, actor)
	test_universe._on_inventory_item_activated(book, MOUSE_BUTTON_LEFT)
	_expect(
			actions.calls == [&"read"],
			"Double-left activation should read a book.")
	actions.calls.clear()
	_begin_recorded_turn(turn_manager, actor)
	test_universe._on_inventory_item_activated(scroll, MOUSE_BUTTON_LEFT)
	_expect(
			actions.calls == [&"read"],
			"Double-left activation should read a scroll.")
	actions.calls.clear()
	_begin_recorded_turn(turn_manager, actor)
	test_universe._on_inventory_item_activated(
			generic_item, MOUSE_BUTTON_LEFT)
	_expect(
			actions.calls == [&"equip"],
			"Double-left activation should equip other items.")
	actions.succeeds = false
	actions.calls.clear()
	_begin_recorded_turn(turn_manager, actor)
	test_universe._on_inventory_item_activated(flask, MOUSE_BUTTON_LEFT)
	_expect(
			actions.calls == [&"drink"],
			"An unsuccessful drink should not fall back to equipping.")
	actions.calls.clear()
	_begin_recorded_turn(turn_manager, actor)
	test_universe._on_inventory_item_activated(book, MOUSE_BUTTON_LEFT)
	_expect(
			actions.calls == [&"read"],
			"An unsuccessful read should not fall back to equipping.")
	actions.succeeds = true
	actions.calls.clear()
	# Right-click drop/unequip routing moved to the item Action menu; see
	# item_menu_test.gd.

	test_universe.free()
	turn_manager.free()
	actions.free()
	if Journal.speaker == actor:
		Journal.speaker = null
	actor.free()
	flask.free()
	book.free()
	scroll.free()
	generic_item.free()
	equipped_flask.free()


## Drives the equip action with a real HUD to check the slot chooser: it only
## opens when several body slots fit, and choosing one passes that slot on.
func _test_equip_slot_choice_routing() -> void:
	var test_universe: Universe = Universe.new()
	var hud_scene: PackedScene = load("res://scenes/hud/hud.tscn")
	var dialog_hud: Hud = hud_scene.instantiate() as Hud
	add_child(dialog_hud)
	await get_tree().process_frame
	var actor: Entity = Entity.new()
	actor.is_playable = true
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
	actor.data = actor_data
	var ring_data: ItemData = load(
			"res://resources/items/rings/ring_of_might.tres")
	var ring: Item = Item.new()
	ring.data = ring_data
	var sword_data: WeaponData = load(
			"res://resources/items/weapons/long_sword.tres")
	var sword: Item = Item.new()
	sword.data = sword_data
	actor.inventory = [ring, sword]
	var turn_manager: TurnManager = TurnManager.new()
	var actions: InventoryActionRecorder = InventoryActionRecorder.new()
	turn_manager.actions = actions
	test_universe.current_player_entity = actor
	test_universe.turn_manager = turn_manager
	test_universe.hud = dialog_hud
	dialog_hud.choice_activated.connect(test_universe._on_choice_activated)

	_begin_recorded_turn(turn_manager, actor)
	test_universe._on_inventory_item_activated(ring, MOUSE_BUTTON_LEFT)
	await _wait_for_layout()
	_expect(
			actions.calls.is_empty() and dialog_hud.has_confirmation(),
			"Equipping an item with several compatible slots should ask for one.")
	var rows: Array[Dictionary] = dialog_hud.action_panel.get_rows()
	_expect(
			rows.size() == 3
			and rows[0].get("meta") == left_finger
			and rows[0].get("text") == "Left Finger"
			and rows[0].get("subtitle") == "Empty"
			and rows[1].get("meta") == right_finger
			and rows[1].get("text") == "Right Finger"
			and rows[2].get("meta") == &"cancel",
			"The equip slot chooser should list each compatible body part.")
	test_universe._on_choice_activated(right_finger)
	_expect(
			actions.calls == [&"equip"]
			and actions.equip_slots == [right_finger],
			"Choosing a body part should equip into that slot.")
	_expect(
			not dialog_hud.has_confirmation(),
			"Resolving the equip slot chooser should close it.")

	actions.calls.clear()
	actions.equip_slots.clear()
	_begin_recorded_turn(turn_manager, actor)
	test_universe._on_inventory_item_activated(sword, MOUSE_BUTTON_LEFT)
	_expect(
			actions.calls == [&"equip"] and actions.equip_slots == [null]
			and not dialog_hud.has_confirmation(),
			"A single-slot item should equip without asking.")

	actions.calls.clear()
	actions.equip_slots.clear()
	_begin_recorded_turn(turn_manager, actor)
	test_universe._on_inventory_item_activated(ring, MOUSE_BUTTON_LEFT)
	_expect(
			dialog_hud.has_confirmation(),
			"Equipping a ring again should reopen the slot chooser.")
	test_universe._on_choice_activated(&"cancel")
	_expect(
			actions.calls.is_empty() and not dialog_hud.has_confirmation(),
			"Cancelling the slot chooser should not equip anything.")

	dialog_hud.free()
	test_universe.free()
	turn_manager.free()
	actions.free()
	if Journal.speaker == actor:
		Journal.speaker = null
	actor.free()
	ring.free()
	sword.free()


func _begin_recorded_turn(turn_manager: TurnManager, actor: Entity) -> void:
	turn_manager.state = TurnManager.State.PLAYER
	turn_manager.current_actor = actor


func _wait_for_layout() -> void:
	for _frame: int in 4:
		await get_tree().process_frame


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)
