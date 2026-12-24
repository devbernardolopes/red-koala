extends Node

## Readable signs (phase 6b): a sign carries an authored message readable
## at a distance while it stands in the reader's lit field of view, through
## the right-click Action panel, shown in its own info panel. Reading is
## free (no turn) and gated by literacy, blindness, confusion and a seeing
## body part; the object Info panel never reveals the text. Signs break
## through the phase 6a object-HP system and stay as broken debris.
## Expectations derive from the authored scenes/materials.

class SignsTestUniverse:
	extends Universe

	func _ready() -> void:
		# The test wires every member by hand (see object_hp test).
		pass

	func _world_tile_at_cursor() -> Vector2i:
		return Vector2i.ZERO


class SignsTestTurnManager:
	extends TurnManager

	var test_board: Board = null
	var spent_actions: int = 0

	func on_player_action() -> void:
		if state == State.PLAYER and actions and actions.has_acted():
			spent_actions += 1
		actions.begin_turn(current_actor)
		actions.board = test_board


const MESSAGE: String = "Beware the mold beyond this post."
const DISTANT_MESSAGE: String = "Distant warning carved here."

var failures: PackedStringArray = []
var _universe: SignsTestUniverse = null
var _board: Board = null
var _hud: Hud = null
var _turn_manager: SignsTestTurnManager = null
var _actions: EntityActions = null
var _decals_node: Node2D = null
var _floor_data: TerrainData = null
var _wood: MaterialData = null
var _main_hand: AnatomyData = null
var _eyes: AnatomyData = null
var _reader: Entity = null
var _illiterate: Entity = null
var _blind_reader: Entity = null
var _confused_reader: Entity = null
var _eyeless_reader: Entity = null
var _blindness_property: PropertyData = null
var _choice_prompts: int = 0


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	await _test_signs()
	if failures.is_empty():
		print("Sign tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _load_terrain(filename: String) -> TerrainData:
	return load("res://resources/terrain/" + filename) as TerrainData


func _test_signs() -> void:
	var hud_scene: PackedScene = load("res://scenes/hud/hud.tscn") as PackedScene
	_main_hand = load(
			"res://resources/bodyparts/shared/main_hand.tres") as AnatomyData
	_eyes = load("res://resources/bodyparts/flesh/eyes.tres") as AnatomyData
	_floor_data = _load_terrain("dungeon_floor.tres")
	_wood = load("res://resources/materials/wood.tres") as MaterialData
	var literacy: SkillData = load(
			"res://resources/skills/literacy.tres") as SkillData
	var sign_scene: PackedScene = load(
			"res://scenes/decals/wooden_sign.tscn") as PackedScene
	_expect(hud_scene != null and _main_hand != null and _eyes != null
			and _floor_data != null and _wood != null and literacy != null
			and sign_scene != null,
			"Sign test content should load.")
	if not (hud_scene and _main_hand and _eyes and _floor_data and _wood
			and literacy and sign_scene):
		return

	_test_authored_scene(sign_scene)

	_reader = _make_reader("Reader", Vector2i(0, 0), true)
	_illiterate = _make_reader("Illiterate", Vector2i(0, 10), true)
	_blind_reader = _make_reader("BlindReader", Vector2i(0, 12), true)
	_confused_reader = _make_reader("ConfusedReader", Vector2i(0, 14), true)
	_eyeless_reader = _make_reader("EyelessReader", Vector2i(0, 16), false)

	_universe = SignsTestUniverse.new()
	_hud = hud_scene.instantiate() as Hud
	_hud.name = "Hud"
	_universe.add_child(_hud)
	var canvas_modulate: CanvasModulate = CanvasModulate.new()
	canvas_modulate.name = "CanvasModulate"
	_universe.add_child(canvas_modulate)
	var filters: CanvasLayer = CanvasLayer.new()
	filters.name = "Filters"
	_universe.add_child(filters)
	_turn_manager = SignsTestTurnManager.new()
	_turn_manager.name = "TurnManager"
	_universe.add_child(_turn_manager)

	var level: Level = Level.new()
	_universe.add_child(level)
	_board = Board.new()
	_board.name = "Board"
	level.add_child(_board)
	level.board = _board
	var items_node: Node2D = Node2D.new()
	items_node.name = "Items"
	level.add_child(items_node)
	_decals_node = Node2D.new()
	_decals_node.name = "Decals"
	level.add_child(_decals_node)
	var entities_node: Node2D = Node2D.new()
	entities_node.name = "Entities"
	level.add_child(entities_node)
	for actor: Entity in [_reader, _illiterate, _blind_reader,
			_confused_reader, _eyeless_reader]:
		entities_node.add_child(actor)

	_actions = EntityActions.new()
	_turn_manager.add_child(_actions)
	_actions.board = _board
	_actions.perception = Perception.new(_board)
	_actions.stun_chance = 0.0
	_actions.confusion_chance = 0.0
	_actions.fumble_chance = 0.0
	_turn_manager.actions = _actions
	_turn_manager.perception = _actions.perception
	_turn_manager.test_board = _board
	_actions.interaction_choices_requested.connect(_on_choice_prompt)

	add_child(_universe)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame

	level.board = _board
	level.ensure_references()
	_universe.hud = _hud
	_universe.turn_manager = _turn_manager
	_universe.active_level = level
	_universe.party = [_reader]
	_universe.current_player_entity = _reader
	_universe.held_move = HeldMove.new()
	Journal.speaker = _reader
	# Entering the tree reset pools/skills from the classless progression;
	# restore authored HP and teach the designated readers literacy.
	for actor: Entity in [_reader, _illiterate, _blind_reader,
			_confused_reader, _eyeless_reader]:
		actor.max_hit_points = 50
		actor.hit_points = 50
	for actor: Entity in [_reader, _blind_reader, _confused_reader,
			_eyeless_reader]:
		actor.skills[literacy] = 0
	_blindness_property = _grant_property(_blind_reader, &"blindness")
	_grant_property(_confused_reader, &"confusion")

	for row: int in [0, 2, 4, 10, 12, 14, 16, 20]:
		for x: int in range(0, 6):
			_board.set_terrain(Vector2i(x, row), _floor_data)
	for actor: Entity in [_reader, _illiterate, _blind_reader,
			_confused_reader, _eyeless_reader]:
		_board.place(actor, _actor_start(actor))

	var adjacent_sign: Sign = _make_sign(Vector2i(1, 0), MESSAGE)
	var distant_sign: Sign = _make_sign(Vector2i(3, 0), DISTANT_MESSAGE)
	_make_sign(Vector2i(3, 10), DISTANT_MESSAGE)
	_make_sign(Vector2i(1, 4), MESSAGE)

	_test_can_read_matrix(adjacent_sign)
	_test_empty_message()
	_test_adjacent_bump(adjacent_sign)
	_test_distance_interact(distant_sign)
	_test_secondary_click_panel(distant_sign)
	_test_revalidation(distant_sign)
	_test_info_hides_message(distant_sign)
	_test_sign_info_builder(distant_sign)
	_test_broken_sign()

	Input.action_release(&"right")
	Journal.speaker = null
	_universe.free()


func _actor_start(actor: Entity) -> Vector2i:
	if actor == _illiterate:
		return Vector2i(0, 10)
	if actor == _blind_reader:
		return Vector2i(0, 12)
	if actor == _confused_reader:
		return Vector2i(0, 14)
	if actor == _eyeless_reader:
		return Vector2i(0, 16)
	return Vector2i(0, 0)


func _begin(actor: Entity) -> void:
	_turn_manager.state = TurnManager.State.PLAYER
	_turn_manager.current_actor = actor
	_turn_manager.spent_actions = 0
	_actions.begin_turn(actor)
	_actions.board = _board
	Journal.clear()


func _on_choice_prompt(_entity: Entity, _target: Base,
		_choices: Array[Dictionary]) -> void:
	_choice_prompts += 1


func _make_reader(reader_name: String, origin: Vector2i, sees: bool) -> Entity:
	var race: RaceData = RaceData.new()
	var body: BodyData = BodyData.new()
	body.anatomy = [_main_hand]
	if sees:
		body.anatomy.append(_eyes)
	race.body = body
	var abilities: AbilityScores = AbilityScores.new()
	for code: StringName in AbilityScores.CODES:
		abilities.set_score(code, 10)
	var entity_data: EntityData = EntityData.new()
	entity_data.race = race
	entity_data.base_abilities = abilities
	var entity: Entity = Entity.new()
	entity.data = entity_data
	entity.display_name = reader_name
	entity.is_playable = true
	entity.walkable = false
	entity.team = Helper.EntityTeam.FRIEND
	entity.max_hit_points = 50
	entity.hit_points = 50
	entity.position = Board.tile_to_world(origin)
	var polygon: Polygon2D = Polygon2D.new()
	polygon.polygon = PackedVector2Array([
		Vector2(-8, -8), Vector2(8, -8), Vector2(8, 8), Vector2(-8, 8),
	])
	entity.add_child(polygon)
	return entity


func _make_sign(cell: Vector2i, text: String) -> Sign:
	var sign: Sign = Sign.new()
	sign.walkable = false
	sign.blocks_sight = false
	sign.object_material = _wood
	sign.max_hp = 10
	sign.message = text
	_decals_node.add_child(sign)
	_board.place(sign, cell)
	return sign


func _grant_property(entity: Entity, property_id: StringName) -> PropertyData:
	var property: PropertyData = PropertyData.new()
	property.id = property_id
	property.name = String(property_id).capitalize()
	entity.add_property(property)
	return property


func _metas(choices: Array[Dictionary]) -> Array[StringName]:
	var result: Array[StringName] = []
	for choice: Dictionary in choices:
		result.append(StringName(choice.get("meta", &"")))
	return result


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)


func _test_authored_scene(sign_scene: PackedScene) -> void:
	var sign: Base = sign_scene.instantiate() as Base
	_expect(not sign.walkable and not sign.blocks_sight
			and sign.max_hp > 0 and sign.object_material == _wood,
			"The authored sign should be solid, sight-open, breakable wood.")
	sign.free()
	var level_scene: PackedScene = load(
			"res://scenes/levels/level_01.tscn") as PackedScene
	_expect(level_scene != null, "level_01 should load for the sign check.")
	if not level_scene:
		return
	var level_instance: Node = level_scene.instantiate()
	var authored_sign: Sign = level_instance.find_child(
			"WoodenSign", true, false) as Sign
	_expect(authored_sign != null
			and not authored_sign.message.strip_edges().is_empty(),
			"The level_01 sign should carry authored message text.")
	level_instance.free()


func _test_can_read_matrix(sign: Sign) -> void:
	_expect(sign.can_read(_reader),
			"A literate, sighted, clear-headed reader should read.")
	_expect(_metas(sign.get_interaction_choices(_reader))
			== [&"read", &"break", &"info"],
			"A readable adjacent sign should offer Read, Break, Info.")
	_expect(not sign.can_read(_illiterate)
			and not _metas(sign.get_interaction_choices(_illiterate)).has(&"read")
			and _metas(sign.get_interaction_choices(_illiterate)).has(&"info"),
			"An illiterate actor should get no Read (Info still shows).")
	_expect(not sign.can_read(_blind_reader)
			and not _metas(sign.get_interaction_choices(_blind_reader)).has(&"read"),
			"A blind reader should get no Read.")
	_expect(not sign.can_read(_confused_reader)
			and not _metas(sign.get_interaction_choices(_confused_reader)).has(&"read"),
			"A confused reader should get no Read.")
	_expect(not sign.can_read(_eyeless_reader)
			and not _metas(sign.get_interaction_choices(_eyeless_reader)).has(&"read"),
			"A reader with no seeing body part should get no Read.")


func _test_empty_message() -> void:
	var blank: Sign = _make_sign(Vector2i(3, 20), "")
	_expect(not blank.can_read(_reader)
			and not _metas(blank.get_interaction_choices(_reader)).has(&"read")
			and _metas(blank.get_interaction_choices(_reader)).has(&"info"),
			"A blank sign should offer no Read (Info still shows).")


func _test_adjacent_bump(sign: Sign) -> void:
	_board.place(_reader, Vector2i(0, 0))
	_begin(_reader)
	var prompts_before: int = _choice_prompts
	_expect(not _actions.bump(_reader, Vector2i.RIGHT),
			"Bumping an adjacent sign should prompt its choices.")
	_expect(_choice_prompts == prompts_before + 1
			and _board.get_origin(_reader) == Vector2i(0, 0),
			"The sign bump should prompt without moving the reader.")
	_begin(_reader)
	_expect(_actions.break_object(_reader, sign)
			and _actions.has_acted() and sign.get_current_hp() < 10,
			"Breaking a sign should strike it through the object path.")


func _test_distance_interact(sign: Sign) -> void:
	# Literate reader at distance 3 (in FOV 4, clear floor between).
	_board.place(_reader, Vector2i(0, 0))
	_begin(_reader)
	_expect(_actions.interact_with_object(_reader, sign, Sign.ACTION_READ),
			"Reading a visible sign at a distance should resolve.")
	_expect(not _actions.has_acted()
			and _board.get_origin(_reader) == Vector2i(0, 0),
			"Distance reading is free: no turn spent, no movement.")
	_begin(_reader)
	_expect(_actions.interact_with_object(_reader, sign, Sign.ACTION_INFO)
			and not _actions.has_acted(),
			"Inspecting a visible sign at a distance should also be free.")
	# Adjacent read resolves too.
	_board.place(_reader, Vector2i(2, 0))
	_begin(_reader)
	_expect(_actions.interact_with_object(_reader, sign, Sign.ACTION_READ)
			and not _actions.has_acted(),
			"Reading an adjacent sign should resolve for free.")
	# Illiterate actor at the same distance cannot read it.
	var illiterate_sign: Base = _board.get_damageable_object_at(Vector2i(3, 10))
	_board.place(_illiterate, Vector2i(0, 10))
	_begin(_illiterate)
	_expect(not _actions.interact_with_object(
					_illiterate, illiterate_sign, Sign.ACTION_READ),
			"An illiterate actor at a distance should not read the sign.")
	_board.place(_reader, Vector2i(0, 0))


func _panel_metas() -> Array[StringName]:
	var result: Array[StringName] = []
	for row_value: Variant in _hud.action_panel.get_rows():
		var row: Dictionary = row_value as Dictionary
		result.append(StringName(row.get("meta", &"")))
	return result


func _info_values_text() -> String:
	var text: String = ""
	for row: Dictionary in _hud.info_panel.get_rows():
		text += "%s=%s;" % [row.get("label", ""), row.get("value", "")]
	return text


func _test_secondary_click_panel(sign: Sign) -> void:
	_board.place(_reader, Vector2i(0, 0))
	_begin(_reader)
	_universe.current_player_entity = _reader
	_universe._on_world_secondary_clicked(Vector2i(3, 0), sign)
	_expect(_hud.has_confirmation(),
			"Right-clicking a visible distant sign should open its panel "
			+ "in place.")
	var metas: Array[StringName] = _panel_metas()
	_expect(metas.has(&"read") and metas.has(&"info")
			and not metas.has(&"break"),
			"The distant panel should offer Read and Info, not Break.")
	_expect(_board.get_origin(_reader) == Vector2i(0, 0),
			"Opening the distant panel should not move the reader.")
	_universe._resolve_confirmation(&"read")
	_expect(_hud.has_info_panel()
			and _info_values_text().contains(DISTANT_MESSAGE),
			"Resolving Read should open the message panel with the text.")
	_expect(_turn_manager.spent_actions == 0 and not _actions.has_acted(),
			"Reading through the panel should spend no turn.")
	_hud.close_info_panel()


func _test_revalidation(sign: Sign) -> void:
	_board.place(_reader, Vector2i(0, 0))
	_begin(_reader)
	_universe._on_world_secondary_clicked(Vector2i(3, 0), sign)
	if not _hud.has_confirmation():
		_expect(false, "Precondition: the distant panel should re-open.")
		return
	var gained_blindness: PropertyData = _grant_property(_reader, &"blindness")
	_universe._resolve_confirmation(&"read")
	_expect(not _hud.has_info_panel(),
			"Reading should refuse when the reader went blind after the "
			+ "panel opened.")
	_reader.remove_property(gained_blindness)
	_board.place(_reader, Vector2i(0, 0))


func _test_info_hides_message(sign: Sign) -> void:
	_board.place(_reader, Vector2i(0, 0))
	_begin(_reader)
	_universe._on_world_secondary_clicked(Vector2i(3, 0), sign)
	_universe._resolve_confirmation(&"info")
	_expect(_hud.has_info_panel()
			and not _info_values_text().contains(DISTANT_MESSAGE),
			"The object Info panel should never reveal the message.")
	_hud.close_info_panel()


func _test_sign_info_builder(sign: Sign) -> void:
	var data: Dictionary = SignInfoBuilder.build(sign)
	_expect(String(data.get("title", "")) == "Wooden Sign",
			"The read panel title should be the sign's display name.")
	var sections: Array = data.get("sections", [])
	_expect(sections.size() == 1,
			"The read panel should have exactly the Message section.")
	if sections.size() == 1:
		var rows: Array = (sections[0] as Dictionary).get("rows", [])
		_expect(rows.size() == 1
				and String((rows[0] as Dictionary).get("value", ""))
				== DISTANT_MESSAGE
				and bool((rows[0] as Dictionary).get("span", false)),
				"The read panel should carry the message as one span row.")


func _test_broken_sign() -> void:
	var sign: Base = _board.get_damageable_object_at(Vector2i(1, 4))
	_expect(sign != null and _board.is_projectile_solid(Vector2i(1, 4))
			and not _board.blocks_sight(Vector2i(1, 4)),
			"Precondition: a standing sign is projectile-solid but "
			+ "sight-open.")
	_board.place(_reader, Vector2i(0, 4))
	sign.damage_object_typed(99, &"fire", _reader)
	var broken_sign: Sign = sign as Sign
	_expect(broken_sign.is_broken() and broken_sign.walkable,
			"A destroyed sign should stay as walkable broken debris.")
	_expect(broken_sign.get_interaction_choices(_reader).is_empty()
			and not broken_sign.can_read(_reader),
			"A broken sign should offer nothing and read as nothing.")
	_expect(not _board.is_projectile_solid(Vector2i(1, 4)),
			"Debris should let projectiles through.")
