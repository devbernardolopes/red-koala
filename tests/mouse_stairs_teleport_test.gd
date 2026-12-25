extends Node

## Mouse stairs/teleport phase 1 acceptance: stairs and pads never fire on
## arrival, double-left-click walks then uses them (items first), a single
## right-click on the player's own tile opens the self panel, a right
## double-click on the own tile still enters ranged mode, a right-click
## on another entity opens its Info-only panel, and a queued take stack freed meanwhile
## (merged away or taken by another turn) does not strand the path move.

class MouseTestUniverse:
	extends Universe

	var cursor_tile: Vector2i = Vector2i.ZERO

	func _ready() -> void:
		# The test wires every member by hand; the scene _ready would need a
		# full game scene around it.
		pass

	func _world_tile_at_cursor() -> Vector2i:
		return cursor_tile

	func _known_tiles_for(_actor: Entity) -> Dictionary[Vector2i, bool]:
		var known: Dictionary[Vector2i, bool] = {}
		for x: int in range(-3, 11):
			for y: int in range(-3, 7):
				known[Vector2i(x, y)] = true
		return known


class MouseTestTurnManager:
	extends TurnManager

	var spent_actions: int = 0
	var test_board: Board = null

	func on_player_action() -> void:
		if state == State.PLAYER and actions and actions.has_acted():
			spent_actions += 1
		actions.begin_turn(current_actor)
		actions.board = test_board


var failures: PackedStringArray = []
var _stairs_confirmation_count: int = 0
var _wait_actors: Array[Entity] = []
var _equipment_items: Array[Item] = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	await _test_mouse_stairs_and_pads()
	if failures.is_empty():
		print("Mouse stairs/teleport tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _test_mouse_stairs_and_pads() -> void:
	var bow_data: WeaponData = load(
			"res://resources/items/weapons/bow.tres") as WeaponData
	var arrow_data: WeaponData = load(
			"res://resources/items/weapons/arrow.tres") as WeaponData
	var main_hand: AnatomyData = load(
			"res://resources/bodyparts/shared/main_hand.tres") as AnatomyData
	var quiver: AnatomyData = load(
			"res://resources/bodyparts/shared/quiver.tres") as AnatomyData
	_expect(bow_data != null and arrow_data != null
			and main_hand != null and quiver != null,
			"Ranged loadout content should load.")
	if not bow_data or not arrow_data or not main_hand or not quiver:
		return

	# A take-capable, ranged-capable playable actor.
	var take_part: AnatomyData = AnatomyData.new()
	take_part.id = &"test_take_part"
	take_part.can_take_items = true
	take_part.can_throw_items = true
	var body: BodyData = BodyData.new()
	body.anatomy = [take_part, main_hand, quiver]
	var race: RaceData = RaceData.new()
	race.body = body
	var abilities: AbilityScores = AbilityScores.new()
	abilities.strength = 10
	var entity_data: EntityData = EntityData.new()
	entity_data.race = race
	entity_data.base_abilities = abilities

	var actor: Entity = _make_entity(entity_data, "Aria", true)
	var bow: Item = _make_equipment_item(bow_data)
	var arrow: Item = _make_equipment_item(arrow_data)
	_equip(actor, main_hand, bow)
	_equip(actor, quiver, arrow)
	var other: Entity = _make_entity(entity_data, "Goblin", false)

	# World: actor start (0,0), pad (3,0) linked to (7,0), stairs up (0,2),
	# another entity at (4,0), and a token resting on the pad.
	var universe: MouseTestUniverse = MouseTestUniverse.new()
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
	var turn_manager: MouseTestTurnManager = MouseTestTurnManager.new()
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

	var pad: TeleportPad = TeleportPad.new()
	pad.name = "PortalPad"
	decals_node.add_child(pad)
	board.place(pad, Vector2i(3, 0))
	var pad_destination: TeleportPad = TeleportPad.new()
	pad_destination.name = "PortalPadDest"
	decals_node.add_child(pad_destination)
	board.place(pad_destination, Vector2i(7, 0))
	pad.destination = pad_destination
	pad_destination.destination = pad
	var stairs: Stairs = Stairs.new()
	stairs.name = "StairsUp"
	stairs.direction = Helper.StairsDirection.UP
	decals_node.add_child(stairs)
	board.place(stairs, Vector2i(0, 2))

	entities_node.add_child(actor)
	board.place(actor, Vector2i.ZERO)
	entities_node.add_child(other)
	board.place(other, Vector2i(4, 0))
	var token: Item = _make_token(items_node)
	board.place(token, Vector2i(3, 0))

	var actions: EntityActions = EntityActions.new()
	turn_manager.add_child(actions)
	actions.perception = Perception.new(board)
	turn_manager.actions = actions
	turn_manager.perception = actions.perception
	turn_manager.test_board = board
	turn_manager.state = TurnManager.State.PLAYER
	turn_manager.current_actor = actor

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
	actions.stairs_confirmation_requested.connect(_record_stairs_confirmation)
	actions.stairs_confirmation_requested.connect(
			universe._on_stairs_confirmation_requested)
	actions.teleport_pad_confirmation_requested.connect(
			universe._on_teleport_pad_confirmation_requested)
	hud.choice_activated.connect(universe._on_choice_activated)
	hud.outside_right_double_click.connect(
			universe._on_outside_right_double_click)
	turn_manager.player_action_performed.connect(_record_wait)
	actions.begin_turn(actor)
	actions.board = board
	Journal.speaker = actor

	# Walking onto stairs by keyboard opens nothing.
	board.place(actor, Vector2i(0, 1))
	actions.begin_turn(actor)
	actions.bump(actor, Vector2i.DOWN)
	_expect(board.get_origin(actor) == Vector2i(0, 2),
			"A keyboard step onto stairs should simply move there.")
	_expect(_stairs_confirmation_count == 0 and not hud.has_confirmation(),
			"Walking onto stairs should open no panel.")

	# A single left-click path onto a pad just rests there.
	board.place(actor, Vector2i.ZERO)
	actions.begin_turn(actor)
	universe._start_path_move(Vector2i(3, 0))
	_drive_path(universe)
	_expect(board.get_origin(actor) == Vector2i(3, 0),
			"A single click path onto a pad should rest on it.")
	_expect(not universe._path_move_active,
			"The single click path should finish on arrival.")

	# Double-clicking a pad tile with items takes them first.
	board.place(actor, Vector2i.ZERO)
	actions.begin_turn(actor)
	universe._handle_world_double_click(Vector2i(3, 0))
	_expect(universe._path_move_active
			and universe._path_move_kind == Universe.PathMoveKind.TAKE_ITEMS,
			"Double-clicking items on a pad should take items first.")
	_drive_path(universe)
	_expect(actor.inventory.has(token)
			and board.get_origin(actor) == Vector2i(3, 0),
			"The double-click should take the item and stay on the pad.")
	_expect(not universe._path_move_active,
			"The take path should finish after taking.")

	# A queued stack freed before arrival is skipped by identity: the next
	# stack is still taken and the path finishes instead of raising on a
	# freed representative.
	var doomed_gold: Item = _make_gold(items_node, board, Vector2i(3, 0), 7)
	var survivor: Item = _make_token(items_node)
	board.place(survivor, Vector2i(3, 0))
	board.place(actor, Vector2i.ZERO)
	actions.begin_turn(actor)
	universe._handle_world_double_click(Vector2i(3, 0))
	_expect(universe._path_move_active
			and universe._path_move_kind == Universe.PathMoveKind.TAKE_ITEMS,
			"The double-click should queue both stacks for taking.")
	board.unregister(doomed_gold)
	doomed_gold.free()
	await _drive_path_over_frames(universe)
	_expect(actor.inventory.has(survivor) and not universe._path_move_active,
			"A stack freed before arrival should be skipped, not strand the path.")

	# Taking a stackable pile into a carried stack frees the ground node;
	# the following stack is still taken on a later frame.
	var carried_gold: Item = _make_carried_gold(5)
	actor.inventory.append(carried_gold)
	var carried_before: int = carried_gold.quantity
	var ground_gold: Item = _make_gold(items_node, board, Vector2i(3, 0), 7)
	var ground_gold_quantity: int = ground_gold.quantity
	var last_token: Item = _make_token(items_node)
	board.place(last_token, Vector2i(3, 0))
	board.place(actor, Vector2i.ZERO)
	actions.begin_turn(actor)
	universe._handle_world_double_click(Vector2i(3, 0))
	await _drive_path_over_frames(universe)
	_expect(carried_gold.quantity == carried_before + ground_gold_quantity
			and not is_instance_valid(ground_gold)
			and actor.inventory.has(last_token)
			and not universe._path_move_active,
			"A merged stack should free its ground node and still finish.")

	# A second double-click, now on the bare pad, uses it with no panel.
	universe._handle_world_double_click(Vector2i(3, 0))
	_expect(universe._path_move_active
			and universe._path_move_kind == Universe.PathMoveKind.TELEPORT_PAD
			and universe._path_move_target == pad
			and not hud.has_confirmation(),
			"Double-clicking bare pad tile should start a pad-use path.")
	var spent_before_pad_path: int = turn_manager.spent_actions
	_drive_path(universe)
	_expect(board.get_origin(actor) == Vector2i(7, 0),
			"Double-clicking the pad underfoot should teleport.")
	_expect(turn_manager.spent_actions == spent_before_pad_path + 1
			and actions.last_cost == TurnManager.ACTION_COST,
			"The pad use should spend exactly one action.")

	# Right-clicking another entity opens its Info-only Action panel:
	# no approach, no attack prompt, no turn spent.
	actions.begin_turn(actor)
	universe._on_world_secondary_clicked(Vector2i(4, 0), other)
	_expect(not universe._path_move_active
			and hud.has_confirmation()
			and universe._confirmation_kind
					== Universe.ConfirmationKind.ENTITY_ACTION
			and hud.action_panel.title == other.get_display_name()
			and _row_texts(hud) == ["Info", "Cancel"]
			and _row_metas(hud) == [&"info", &"cancel"]
			and not actions.has_acted()
			and board.get_origin(actor) == Vector2i(7, 0),
			"Right-clicking another entity should open its Info panel "
			+ "without moving or spending.")
	universe._dismiss_confirmation()

	_expect(Ranged.can_use(actor),
			"Precondition: the bow and arrow should enable ranged use.")

	# A single right-click on the own tile opens the self panel, items or not.
	board.place(actor, Vector2i(3, 0))
	var panel_token: Item = _make_token(items_node)
	board.place(panel_token, Vector2i(3, 0))
	universe.cursor_tile = Vector2i(3, 0)
	universe._unhandled_input(_mouse_event(MOUSE_BUTTON_RIGHT, false))
	_expect(hud.has_confirmation()
			and universe._confirmation_kind
					== Universe.ConfirmationKind.SELF_ACTION,
			"A single right-click on the own pad tile should open the "
			+ "self panel.")
	_expect(hud.action_panel.title == "Aria"
			and _row_texts(hud) == ["Wait", "Use teleport pad", "Cancel"]
			and _row_metas(hud) == [&"wait", &"use_teleport_pad", &"cancel"],
			"The self panel on a pad should offer Wait and Use teleport pad.")

	# The second press of a right double-click dismisses it into ranged mode.
	universe._unhandled_input(_mouse_event(MOUSE_BUTTON_RIGHT, true))
	_expect(not hud.has_confirmation()
			and universe._confirmation_kind == Universe.ConfirmationKind.NONE
			and universe.aim_controller.is_active(),
			"A right double-click on the own tile should enter ranged mode.")
	universe.aim_controller.cancel()

	# The same gesture through the HUD, as in the live game: Hud._input
	# runs before _unhandled_input and used to cancel the panel instead,
	# so the second press must arrive via the HUD relay.
	universe._unhandled_input(_mouse_event(MOUSE_BUTTON_RIGHT, false))
	_expect(hud.has_confirmation(),
			"Reopening through the universe should show the self panel.")
	var hud_handled: bool = hud._handle_mouse_click(
			Vector2(-1, -1), MOUSE_BUTTON_RIGHT, true)
	_expect(hud_handled and not hud.has_confirmation()
			and universe.aim_controller.is_active(),
			"A right double-click through the HUD should enter ranged mode.")
	universe.aim_controller.cancel()

	# Other confirmation kinds keep swallowing the right double-click.
	universe._on_attack_confirmation_requested(actor, other)
	universe._unhandled_input(_mouse_event(MOUSE_BUTTON_RIGHT, true))
	_expect(hud.has_confirmation()
			and universe._confirmation_kind == Universe.ConfirmationKind.ATTACK
			and not universe.aim_controller.is_active(),
			"A right double-click should not steal an attack confirmation.")
	universe._dismiss_confirmation()

	# Through the HUD, a right double-click outside another panel is the
	# usual cancelling dismissal and never enters ranged mode.
	universe._on_attack_confirmation_requested(actor, other)
	hud._handle_mouse_click(Vector2(-1, -1), MOUSE_BUTTON_RIGHT, true)
	_expect(not hud.has_confirmation()
			and not universe.aim_controller.is_active(),
			"A right double-click outside an attack panel should cancel via HUD.")

	# A single right-click on the own stairs tile opens the self panel.
	board.place(actor, Vector2i(0, 2))
	universe.cursor_tile = Vector2i(0, 2)
	universe._unhandled_input(_mouse_event(MOUSE_BUTTON_RIGHT, false))
	_expect(hud.has_confirmation()
			and universe._confirmation_kind
					== Universe.ConfirmationKind.SELF_ACTION,
			"A single right-click on the own stairs tile should open the "
			+ "self panel.")
	_expect(hud.action_panel.title == "Aria"
			and _row_texts(hud) == ["Wait", "Use stairs", "Cancel"]
			and _row_metas(hud) == [&"wait", &"use_stairs", &"cancel"],
			"The self panel on stairs should offer Wait and Use stairs.")
	universe._dismiss_confirmation()

	# Choosing Use teleport pad teleports directly and spends the turn.
	board.place(actor, Vector2i(3, 0))
	actions.begin_turn(actor)
	universe.cursor_tile = Vector2i(3, 0)
	universe._unhandled_input(_mouse_event(MOUSE_BUTTON_RIGHT, false))
	var spent_before_panel: int = turn_manager.spent_actions
	universe._on_choice_activated(&"use_teleport_pad")
	_expect(board.get_origin(actor) == Vector2i(7, 0)
			and not hud.has_confirmation()
			and turn_manager.spent_actions == spent_before_panel + 1,
			"Choosing Use teleport pad should teleport and spend one action.")

	# Double-clicking the own stairs tile starts a panel-free stairs path.
	board.place(actor, Vector2i(0, 2))
	universe._handle_world_double_click(Vector2i(0, 2))
	_expect(universe._path_move_active
			and universe._path_move_kind == Universe.PathMoveKind.STAIRS
			and universe._path_move_target == stairs
			and not hud.has_confirmation(),
			"Double-clicking bare stairs underfoot should start a stairs path.")
	universe._cancel_path_move()

	# take_stack refuses a freed item instead of raising on the typed read.
	var freed_token: Item = _make_token(items_node)
	var freed_items: Array[Item] = [freed_token]
	freed_token.free()
	await get_tree().process_frame
	board.place(actor, Vector2i.ZERO)
	actions.begin_turn(actor)
	_expect(not actions.take_stack(actor, freed_items)
			and not actions.has_acted(),
			"take_stack should refuse a freed item without raising or acting.")

	# Double-clicking the bare own tile still waits (checked last: the real
	# wait resolution advances the bare test turn manager).
	board.place(actor, Vector2i.ZERO)
	actions.begin_turn(actor)
	_wait_actors.clear()
	universe._handle_world_double_click(Vector2i.ZERO)
	_expect(_wait_actors.has(actor),
			"Double-clicking the bare own tile should wait.")

	Journal.speaker = null
	universe.free()
	for item: Item in _equipment_items:
		if is_instance_valid(item):
			item.free()


func _drive_path(universe: Universe) -> void:
	for _step: int in 40:
		if not universe._path_move_active:
			return
		universe._process_path_move(1.0)


## Like [_drive_path] but yields a frame per step so deferred frees
## (the queue_free of a merged take) land between takes, as in _process.
func _drive_path_over_frames(universe: Universe) -> void:
	for _step: int in 40:
		if not universe._path_move_active:
			return
		universe._process_path_move(1.0)
		await get_tree().process_frame


func _mouse_event(button_index: int, double_click: bool) -> InputEventMouseButton:
	var event: InputEventMouseButton = InputEventMouseButton.new()
	event.pressed = true
	event.button_index = button_index
	event.double_click = double_click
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


func _record_stairs_confirmation(
		_entity: Entity, _stairs: Stairs) -> void:
	_stairs_confirmation_count += 1


func _record_wait(actor: Entity) -> void:
	_wait_actors.append(actor)


func _make_entity(entity_data: EntityData, entity_name: String,
		playable: bool) -> Entity:
	var entity: Entity = Entity.new()
	entity.data = entity_data
	entity.display_name = entity_name
	entity.is_playable = playable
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


func _make_gold(parent_node: Node, target_board: Board, tile: Vector2i,
		amount: int) -> Item:
	var gold_scene: PackedScene = load(
			"res://scenes/items/currencies/gold_piece.tscn") as PackedScene
	var gold: Item = gold_scene.instantiate() as Item
	gold.quantity = amount
	parent_node.add_child(gold)
	target_board.place(gold, tile)
	return gold


## A carried (parentless, board-free) gold stack, as real takes leave them.
func _make_carried_gold(amount: int) -> Item:
	var gold_scene: PackedScene = load(
			"res://scenes/items/currencies/gold_piece.tscn") as PackedScene
	var gold: Item = gold_scene.instantiate() as Item
	gold.quantity = amount
	return gold


func _make_token(parent_node: Node) -> Item:
	var item: Item = Item.new()
	var item_data: ItemData = ItemData.new()
	item_data.name = "Token"
	item.data = item_data
	parent_node.add_child(item)
	return item


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
