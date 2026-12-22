extends Node

## Jumping (phase 3): leap over the middle tile to the predicted/real
## landing, fall short onto the middle when the target is blocked,
## hard refusals for free, JUMP_ENERGY_COST energy, hazard confirmation
## from the predicted landing only, confusion redirect, and the jump
## aim overlays. Expectations derive from authored resources.

class JumpTestUniverse:
	extends Universe

	var cursor_tile: Vector2i = Vector2i.ZERO

	func _ready() -> void:
		# The test wires every member by hand (see mouse_stairs test).
		pass

	func _world_tile_at_cursor() -> Vector2i:
		return cursor_tile


class CountingTurnManager:
	extends TurnManager

	var spent_actions: int = 0

	func on_player_action() -> void:
		if state == State.PLAYER and actions and actions.has_acted():
			spent_actions += 1


var failures: PackedStringArray = []
var _jump_hazard_requests: Array[Dictionary] = []
var _floor_data: TerrainData = null
var _lava_data: TerrainData = null
var _wall_data: TerrainData = null
var _boards: Board = null


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	await _test_jumping()
	if failures.is_empty():
		print("Jumping tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _test_jumping() -> void:
	var main_hand: AnatomyData = load(
			"res://resources/bodyparts/shared/main_hand.tres") as AnatomyData
	_floor_data = load(
			"res://resources/terrain/dungeon_floor.tres") as TerrainData
	_lava_data = load("res://resources/terrain/lava.tres") as TerrainData
	_wall_data = load("res://resources/terrain/wall.tres") as TerrainData
	var jumping_prop: PropertyData = load(
			"res://resources/properties/jumping.tres") as PropertyData
	var stunned_prop: PropertyData = load(
			"res://resources/properties/stunned.tres") as PropertyData
	var flight_prop: PropertyData = load(
			"res://resources/properties/flight.tres") as PropertyData
	var levitation_prop: PropertyData = load(
			"res://resources/properties/levitation.tres") as PropertyData
	var paralysis_prop: PropertyData = load(
			"res://resources/properties/paralysis.tres") as PropertyData
	var confusion_prop: PropertyData = load(
			"res://resources/properties/confusion.tres") as PropertyData
	_expect(main_hand != null and _floor_data != null and _lava_data != null
			and _wall_data != null and jumping_prop != null
			and stunned_prop != null and flight_prop != null
			and levitation_prop != null and paralysis_prop != null
			and confusion_prop != null,
			"Jumping test content should load.")
	if (not main_hand or not _floor_data or not _lava_data or not _wall_data
			or not jumping_prop or not stunned_prop or not flight_prop
			or not levitation_prop or not paralysis_prop
			or not confusion_prop):
		return
	_expect(jumping_prop.id == &"jumping",
			"The jumping property resource should carry its id.")

	var universe: JumpTestUniverse = JumpTestUniverse.new()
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
	_boards = board
	var entities_node: Node2D = Node2D.new()
	entities_node.name = "Entities"
	level.add_child(entities_node)
	var decals_node: Node2D = Node2D.new()
	decals_node.name = "Decals"
	level.add_child(decals_node)

	var actions: EntityActions = EntityActions.new()
	turn_manager.add_child(actions)
	actions.board = board
	actions.perception = Perception.new(board)
	actions.universe = universe
	turn_manager.actions = actions
	turn_manager.perception = actions.perception
	actions.jump_hazard_confirmation_requested.connect(
			func(entity: Entity, direction: Vector2i, title: String) -> void:
				_jump_hazard_requests.append({
					"entity": entity, "direction": direction, "title": title}))

	add_child(universe)
	await get_tree().process_frame
	await get_tree().process_frame

	level.board = board
	universe.hud = hud
	universe.turn_manager = turn_manager
	universe.active_level = level

	var actor: Entity = _make_actor(
			entities_node, main_hand, [jumping_prop], "Aria")
	universe.party = [actor]
	universe.current_player_entity = actor
	hud.choice_activated.connect(universe._on_choice_activated)
	Journal.speaker = actor

	_test_basic_and_fallbacks(universe, hud, turn_manager, actions, actor, level, decals_node)
	_test_diagonals(actions, actor, level, decals_node)
	_test_middle_blocked_and_pass_over(actions, actor, level, decals_node)
	_test_refusals(actions, actor, level, entities_node, main_hand,
			jumping_prop, stunned_prop, flight_prop, levitation_prop,
			paralysis_prop)
	_test_confusion(actions, actor, level, entities_node, main_hand,
			jumping_prop, confusion_prop)
	_test_hazard_prompts(universe, actions, actor, level)
	await _test_aim_and_panel(
			universe, hud, turn_manager, actions, actor, level,
			entities_node, main_hand, jumping_prop, stunned_prop)

	Journal.speaker = null
	universe.free()


func _test_basic_and_fallbacks(universe: JumpTestUniverse, hud: Hud,
		turn_manager: CountingTurnManager, actions: EntityActions,
		actor: Entity, level: Level, decals_node: Node2D) -> void:
	var board: Board = _boards
	_begin_turn(universe, turn_manager, actions, actor)
	_reset_area(Vector2i.ZERO)
	board.place(actor, Vector2i.ZERO)
	Journal.clear()
	_expect(actions.jump(actor, Vector2i.RIGHT),
			"An open jump should perform.")
	_expect(board.get_origin(actor) == Vector2i(2, 0)
			and actions.has_acted()
			and actions.last_cost == EntityActions.JUMP_ENERGY_COST,
			"An open jump should land on the target for JUMP_ENERGY_COST.")
	_expect(_journal_contains("leaps") and not _journal_contains("falls short"),
			"An open jump should journal the leap.")

	# Wall terrain on the target: fall short onto the middle.
	_begin_turn(universe, turn_manager, actions, actor)
	_reset_area(Vector2i.ZERO)
	board.place(actor, Vector2i.ZERO)
	board.set_terrain(Vector2i(2, 0), _wall_data)
	Journal.clear()
	_expect(actions.jump(actor, Vector2i.RIGHT)
			and board.get_origin(actor) == Vector2i(1, 0)
			and _journal_contains("falls short"),
			"A wall on the target should land on the middle, falling short.")

	# A creature on the target: same fallback.
	_begin_turn(universe, turn_manager, actions, actor)
	_reset_area(Vector2i.ZERO)
	board.place(actor, Vector2i.ZERO)
	var creature: Entity = _make_raw_entity(level)
	board.place(creature, Vector2i(2, 0))
	_expect(actions.jump(actor, Vector2i.RIGHT)
			and board.get_origin(actor) == Vector2i(1, 0),
			"A creature on the target should land on the middle.")
	board.unregister(creature)
	creature.free()

	# A crate on the target: same fallback.
	_begin_turn(universe, turn_manager, actions, actor)
	_reset_area(Vector2i.ZERO)
	board.place(actor, Vector2i.ZERO)
	var crate: Crate = Crate.new()
	crate.walkable = false
	decals_node.add_child(crate)
	board.place(crate, Vector2i(2, 0))
	_expect(actions.jump(actor, Vector2i.RIGHT)
			and board.get_origin(actor) == Vector2i(1, 0),
			"A crate on the target should land on the middle.")
	board.unregister(crate)
	crate.free()

	# No floor on the target (outside the floored area): fall short.
	_begin_turn(universe, turn_manager, actions, actor)
	_reset_area(Vector2i(8, 0))
	board.set_terrain(Vector2i(10, 0), null)
	board.place(actor, Vector2i(8, 0))
	_expect(board.get_terrain(Vector2i(10, 0)) == null
			and actions.jump(actor, Vector2i.RIGHT)
			and board.get_origin(actor) == Vector2i(9, 0),
			"A floorless target should land on the middle.")


func _test_diagonals(actions: EntityActions, actor: Entity, level: Level,
		decals_node: Node2D) -> void:
	var board: Board = _boards
	# Diagonal success with both legs' corners clear.
	_begin_turn_no_tm(actions, actor)
	_reset_area(Vector2i(0, 4))
	board.place(actor, Vector2i(0, 4))
	_expect(actions.jump(actor, Vector2i(1, 1))
			and board.get_origin(actor) == Vector2i(2, 6),
			"A clear diagonal jump should land on the diagonal target.")

	# First-leg corner blocked: invalid, refused for free.
	_begin_turn_no_tm(actions, actor)
	_reset_area(Vector2i(0, 4))
	board.place(actor, Vector2i(0, 4))
	board.set_terrain(Vector2i(1, 4), _wall_data)
	var plan: Dictionary = actions.plan_jump(actor, Vector2i(1, 1))
	_expect(not bool(plan.get("valid", true))
			and not actions.jump(actor, Vector2i(1, 1))
			and not actions.has_acted()
			and board.get_origin(actor) == Vector2i(0, 4),
			"A blocked first-leg corner should refuse the jump for free.")

	# Second-leg corner blocked: fall short onto the middle.
	_begin_turn_no_tm(actions, actor)
	_reset_area(Vector2i(0, 4))
	board.place(actor, Vector2i(0, 4))
	board.set_terrain(Vector2i(2, 5), _wall_data)
	plan = actions.plan_jump(actor, Vector2i(1, 1))
	_expect(bool(plan.get("valid", false))
			and not bool(plan.get("lands_on_target", true))
			and (plan.get("landing") as Vector2i) == Vector2i(1, 5)
			and actions.jump(actor, Vector2i(1, 1))
			and board.get_origin(actor) == Vector2i(1, 5),
			"A blocked second-leg corner should land on the middle.")


func _test_middle_blocked_and_pass_over(actions: EntityActions,
		actor: Entity, level: Level, decals_node: Node2D) -> void:
	var board: Board = _boards
	# Middle blocked (wall terrain): refuse, spend nothing.
	_begin_turn_no_tm(actions, actor)
	_reset_area(Vector2i(0, 8))
	board.place(actor, Vector2i(0, 8))
	board.set_terrain(Vector2i(1, 8), _wall_data)
	_expect(not actions.jump(actor, Vector2i.RIGHT)
			and not actions.has_acted()
			and board.get_origin(actor) == Vector2i(0, 8),
			"A blocked middle should refuse the jump and spend nothing.")

	# Passed-over lava does nothing; landing is clean floor.
	_begin_turn_no_tm(actions, actor)
	_reset_area(Vector2i(0, 8))
	board.place(actor, Vector2i(0, 8))
	board.set_terrain(Vector2i(1, 8), _lava_data)
	actor.hit_points = actor.max_hit_points
	_expect(actions.jump(actor, Vector2i.RIGHT)
			and board.get_origin(actor) == Vector2i(2, 8)
			and actor.hit_points == actor.max_hit_points
			and actor.trapped_in == null,
			"Leaping over lava should land clean with no harm.")

	# Passed-over hole does nothing: no trap, no fill.
	_begin_turn_no_tm(actions, actor)
	_reset_area(Vector2i(0, 8))
	board.place(actor, Vector2i(0, 8))
	var hole: Hole = Hole.new()
	hole.concealed = false
	decals_node.add_child(hole)
	board.place(hole, Vector2i(1, 8))
	_expect(actions.jump(actor, Vector2i.RIGHT)
			and board.get_origin(actor) == Vector2i(2, 8)
			and actor.trapped_in == null
			and not hole.filled,
			"Leaping over a hole should neither trap nor fill it.")
	board.unregister(hole)
	hole.free()


func _test_refusals(actions: EntityActions, actor: Entity, level: Level,
		entities_node: Node2D, main_hand: AnatomyData,
		jumping_prop: PropertyData, stunned_prop: PropertyData,
		flight_prop: PropertyData, levitation_prop: PropertyData,
		paralysis_prop: PropertyData) -> void:
	var board: Board = _boards
	_reset_area(Vector2i(0, 12))
	var cases: Array[Dictionary] = [
		{"props": [jumping_prop, stunned_prop], "reason": "STUNNED"},
		{"props": [jumping_prop, flight_prop], "reason": "FLYING"},
		{"props": [jumping_prop, levitation_prop], "reason": "LEVITATING"},
		{"props": [jumping_prop, paralysis_prop], "reason": "PARALYZED"},
	]
	for case_data: Dictionary in cases:
		var case_actor: Entity = _make_actor(
				entities_node, main_hand, case_data["props"], "Case")
		board.place(case_actor, Vector2i(0, 12))
		_expect(case_actor.can_jump() == false
				and case_actor.get_jump_refusal() == case_data["reason"],
				"Jump refusal should be %s." % case_data["reason"])
		Journal.clear()
		actions.begin_turn(case_actor)
		_expect(not actions.jump(case_actor, Vector2i.RIGHT)
				and not actions.has_acted()
				and board.get_origin(case_actor) == Vector2i(0, 12)
				and _journal_contains("can't jump"),
				"A %s jump should refuse for free with a journal line."
				% case_data["reason"])
		board.unregister(case_actor)
		case_actor.free()

	# Trapped in a hole.
	_begin_turn_no_tm(actions, actor)
	board.place(actor, Vector2i(0, 12))
	var trap_hole: Hole = Hole.new()
	actor.trapped_in = trap_hole
	_expect(not actor.can_jump() and actor.get_jump_refusal() == "TRAPPED"
			and not actions.jump(actor, Vector2i.RIGHT)
			and not actions.has_acted(),
			"A trapped jump should refuse for free.")
	actor.trapped_in = null
	trap_hole.free()

	# Overloaded encumbrance.
	actor.encumbrance_level = Encumbrance.EncumbranceLevel.OVERLOADED
	_begin_turn_no_tm(actions, actor)
	_expect(not actor.can_jump()
			and actor.get_jump_refusal() == "TOO HEAVY"
			and not actions.jump(actor, Vector2i.RIGHT)
			and not actions.has_acted(),
			"An overloaded jump should refuse for free.")
	actor.encumbrance_level = Encumbrance.EncumbranceLevel.NONE

	# No jumping property at all.
	var plain_actor: Entity = _make_actor(entities_node, main_hand, [], "Plain")
	board.place(plain_actor, Vector2i(0, 12))
	_expect(not plain_actor.can_jump()
			and plain_actor.get_jump_refusal() == "CAN'T JUMP",
			"Without jumping, the refusal should name the missing property.")
	actions.begin_turn(plain_actor)
	_expect(not actions.jump(plain_actor, Vector2i.RIGHT)
			and not actions.has_acted(),
			"A jump without the property should spend nothing.")
	board.unregister(plain_actor)
	plain_actor.free()


func _test_confusion(actions: EntityActions, actor: Entity, level: Level,
		entities_node: Node2D, main_hand: AnatomyData,
		jumping_prop: PropertyData, confusion_prop: PropertyData) -> void:
	var board: Board = _boards
	var mind: AnatomyData = load(
			"res://resources/bodyparts/shared/mind.tres") as AnatomyData
	_expect(mind != null and mind.can_be_confused,
			"The mind part should allow confusion.")
	var confused: Entity = _make_actor(
			entities_node, main_hand, [jumping_prop, confusion_prop], "Dizzy",
			[mind])
	_reset_area(Vector2i(0, 16))
	board.place(confused, Vector2i(0, 16))
	actions.confusion_chance = 1.0
	actions.begin_turn(confused)
	Journal.clear()
	var jumped: bool = actions.jump(confused, Vector2i.RIGHT)
	var landed: Vector2i = board.get_origin(confused)
	actions.confusion_chance = 0.25
	_expect(jumped and actions.has_acted() and actions.last_move_redirected
			and landed != Vector2i(2, 16) and landed != Vector2i(0, 16)
			and _journal_contains("stumbles"),
			"Confusion should replace the jump with a redirected step.")
	board.unregister(confused)
	confused.free()


func _test_hazard_prompts(universe: JumpTestUniverse,
		actions: EntityActions, actor: Entity, level: Level) -> void:
	var board: Board = _boards
	# Known lava target: prompt first, nothing spent; accepting leaps in.
	_begin_turn_no_tm(actions, actor)
	_reset_area(Vector2i(0, 20))
	board.place(actor, Vector2i(0, 20))
	board.set_terrain(Vector2i(2, 20), _lava_data)
	_jump_hazard_requests.clear()
	_expect(not actions.jump(actor, Vector2i.RIGHT)
			and not actions.has_acted()
			and board.get_origin(actor) == Vector2i(0, 20)
			and _jump_hazard_requests.size() == 1
			and String(_jump_hazard_requests[0].get("title", ""))
					== _lava_data.name,
			"A known lava landing should prompt and spend nothing.")
	_expect(actions.jump(actor, Vector2i.RIGHT, true)
			and board.get_origin(actor) == Vector2i(2, 20),
			"Accepting should leap into the lava.")

	# Hidden wall on the target with a hazardous middle: the prediction
	# is the (unknown) target, so no prompt; the real landing is the
	# middle lava.
	_begin_turn_no_tm(actions, actor)
	_reset_area(Vector2i(0, 20))
	board.place(actor, Vector2i(0, 20))
	board.set_terrain(Vector2i(1, 20), _lava_data)
	var fog: FogOfWar = FogOfWar.new()
	level.add_child(fog)
	level.fog_of_war = fog
	fog._explored[Vector2i(0, 20)] = true
	fog._explored[Vector2i(1, 20)] = true
	var hidden_wall: Wall = Wall.new()
	hidden_wall.walkable = false
	level.add_child(hidden_wall)
	board.place(hidden_wall, Vector2i(2, 20))
	_jump_hazard_requests.clear()
	var plan: Dictionary = actions.plan_jump(actor, Vector2i.RIGHT)
	_expect(bool(plan.get("valid", false))
			and (plan.get("predicted_landing") as Vector2i) == Vector2i(2, 20)
			and (plan.get("landing") as Vector2i) == Vector2i(1, 20)
			and actions.jump(actor, Vector2i.RIGHT)
			and _jump_hazard_requests.is_empty()
			and board.get_origin(actor) == Vector2i(1, 20),
			"An unknown blocked target should predict the target, show "
			+ "no prompt, and land on the hazardous middle.")
	board.unregister(hidden_wall)
	hidden_wall.free()
	level.fog_of_war = null
	fog.free()
	# Known blocked target predicts the middle (visible wall terrain).
	_begin_turn_no_tm(actions, actor)
	_reset_area(Vector2i(0, 20))
	board.place(actor, Vector2i(0, 20))
	board.set_terrain(Vector2i(2, 20), _wall_data)
	plan = actions.plan_jump(actor, Vector2i.RIGHT)
	_expect((plan.get("predicted_landing") as Vector2i) == Vector2i(1, 20),
			"A known blocked target should predict the middle.")


func _test_aim_and_panel(universe: JumpTestUniverse, hud: Hud,
		turn_manager: CountingTurnManager, actions: EntityActions,
		actor: Entity, level: Level, entities_node: Node2D,
		main_hand: AnatomyData, jumping_prop: PropertyData,
		stunned_prop: PropertyData) -> void:
	var board: Board = _boards
	# Panel: Jump row present and enabled for a jumping actor.
	_begin_turn(universe, turn_manager, actions, actor)
	_reset_area(Vector2i(0, 24))
	board.place(actor, Vector2i(0, 24))
	universe._unhandled_input(_action_event(&"action_menu"))
	var jump_row: Dictionary = _find_row(hud, &"jump")
	_expect(hud.has_confirmation()
			and universe._confirmation_kind
					== Universe.ConfirmationKind.SELF_ACTION
			and not jump_row.is_empty()
			and not bool(jump_row.get("dim", true)),
			"The self panel should offer an enabled Jump row.")
	# Activating it enters jump aim for free.
	var spent_before: int = turn_manager.spent_actions
	universe._on_choice_activated(&"jump")
	_expect(universe.aim_controller.is_active()
			and universe.aim_controller.get_kind() == AimController.Kind.JUMP
			and turn_manager.spent_actions == spent_before,
			"Choosing Jump should enter aim mode without spending.")
	# Every open direction predicts its target tile (8 overlays).
	_expect(universe.aim_controller.get_valid_tiles().size() == 8
			and universe.aim_controller.get_valid_tiles().has(Vector2i(2, 24))
			and _visible_jump_overlays(universe) == 8
			and universe.aim_controller._jump_overlays[0].overlay_color
					== AimController.JUMP_OVERLAY_COLOR,
			"Jump aim should mark the predicted landing tiles.")
	# Clicking the adjacent tile commits that direction.
	universe.aim_controller.handle_click(Vector2i(1, 24))
	_expect(board.get_origin(actor) == Vector2i(2, 24)
			and not universe.aim_controller.is_active()
			and turn_manager.spent_actions == spent_before + 1,
			"Clicking the adjacent tile should leap that direction.")

	# Keyboard direction commit.
	_begin_turn(universe, turn_manager, actions, actor)
	board.place(actor, Vector2i(0, 24))
	_expect(universe.aim_controller.start_jump(),
			"Jump aim should start directly.")
	universe.aim_controller.fire_direction(Vector2i.UP)
	_expect(board.get_origin(actor) == Vector2i(0, 22)
			and not universe.aim_controller.is_active(),
			"A direction key should leap that direction.")

	# Right-click cancels aim for free.
	_begin_turn(universe, turn_manager, actions, actor)
	board.place(actor, Vector2i(0, 24))
	universe.aim_controller.start_jump()
	universe.cursor_tile = Vector2i(0, 24)
	var consumed: bool = universe.aim_controller.handle_input(
			_mouse_event(MOUSE_BUTTON_RIGHT, false))
	_expect(consumed and not universe.aim_controller.is_active()
			and board.get_origin(actor) == Vector2i(0, 24),
			"Right-click should cancel jump aim without spending.")

	# Dimmed Jump row for a stunned jumper: refusal, panel stays open.
	var stunned_actor: Entity = _make_actor(
			entities_node, main_hand, [jumping_prop, stunned_prop], "Stunned")
	board.place(stunned_actor, Vector2i(4, 24))
	_begin_turn(universe, turn_manager, actions, stunned_actor)
	universe.current_player_entity = stunned_actor
	universe._unhandled_input(_action_event(&"action_menu"))
	jump_row = _find_row(hud, &"jump")
	_expect(not jump_row.is_empty()
			and bool(jump_row.get("dim", false))
			and String(jump_row.get("refusal", "")) == "STUNNED",
			"A stunned jumper's Jump row should be dimmed with its reason.")
	Journal.clear()
	spent_before = turn_manager.spent_actions
	universe._on_choice_activated(&"jump")
	_expect(hud.has_confirmation()
			and not universe.aim_controller.is_active()
			and turn_manager.spent_actions == spent_before
			and _journal_contains("STUNNED"),
			"Activating dimmed Jump should refuse and keep the panel open.")
	universe._dismiss_confirmation()
	universe.current_player_entity = actor
	board.unregister(stunned_actor)
	stunned_actor.free()


func _begin_turn(universe: Universe, turn_manager: CountingTurnManager,
		actions: EntityActions, actor: Entity) -> void:
	turn_manager.state = TurnManager.State.PLAYER
	turn_manager.current_actor = actor
	actions.begin_turn(actor)


func _begin_turn_no_tm(actions: EntityActions, actor: Entity) -> void:
	actions.begin_turn(actor)


func _reset_area(center: Vector2i) -> void:
	for dx: int in range(-3, 12):
		for dy: int in range(-3, 4):
			_boards.set_terrain(center + Vector2i(dx, dy), _floor_data)


func _journal_contains(fragment: String) -> bool:
	for entry: String in Journal.entries:
		if entry.contains(fragment):
			return true
	return false


func _find_row(hud: Hud, meta: StringName) -> Dictionary:
	for row_value: Variant in hud.action_panel.get_rows():
		var row: Dictionary = row_value as Dictionary
		if row.get("meta") == meta:
			return row
	return {}


func _visible_jump_overlays(universe: Universe) -> int:
	var count: int = 0
	for overlay: MouseTileOverlay in universe.aim_controller._jump_overlays:
		if overlay.visible:
			count += 1
	return count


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


func _make_actor(parent_node: Node, main_hand: AnatomyData,
		properties: Array, actor_name: String,
		extra_anatomy: Array = []) -> Entity:
	var race: RaceData = RaceData.new()
	var body: BodyData = BodyData.new()
	var anatomy: Array[AnatomyData] = [main_hand]
	for part_value: Variant in extra_anatomy:
		anatomy.append(part_value as AnatomyData)
	body.anatomy = anatomy
	race.body = body
	var abilities: AbilityScores = AbilityScores.new()
	for code: StringName in AbilityScores.CODES:
		abilities.set_score(code, 10)
	var entity_data: EntityData = EntityData.new()
	entity_data.race = race
	entity_data.base_abilities = abilities
	for property_value: Variant in properties:
		entity_data.properties.append(property_value as PropertyData)
	var entity: Entity = Entity.new()
	entity.data = entity_data
	entity.display_name = actor_name
	entity.is_playable = true
	entity.walkable = false
	entity.team = Helper.EntityTeam.FRIEND
	var polygon: Polygon2D = Polygon2D.new()
	polygon.polygon = PackedVector2Array([
		Vector2(-8, -8), Vector2(8, -8), Vector2(8, 8), Vector2(-8, 8),
	])
	entity.add_child(polygon)
	parent_node.add_child(entity)
	return entity


func _make_raw_entity(parent_node: Node) -> Entity:
	var entity: Entity = Entity.new()
	entity.display_name = "Creature"
	entity.walkable = false
	entity.team = Helper.EntityTeam.FOE
	var polygon: Polygon2D = Polygon2D.new()
	polygon.polygon = PackedVector2Array([
		Vector2(-8, -8), Vector2(8, -8), Vector2(8, 8), Vector2(-8, 8),
	])
	entity.add_child(polygon)
	parent_node.add_child(entity)
	return entity


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
