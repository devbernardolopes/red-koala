extends Node

## Tile Action panel: right-clicking a visible tile with another entity
## opens its Info-only panel (the Info modal shows the essential state:
## description, race, level, HP, challenge rating, skills, transients
## and afflictions) for free. Right-clicking a tile holding several
## elements (an entity, ground item stacks, a structure) opens a picker
## listing them all first; choosing one opens that element's own panel.
## A lone ground item opens its remote Info-only panel directly. The
## player's own tile still opens the self panel.

class TilePanelTestUniverse:
	extends Universe

	var cursor_tile: Vector2i = Vector2i.ZERO

	func _ready() -> void:
		pass

	func _world_tile_at_cursor() -> Vector2i:
		return cursor_tile


class TilePanelTestTurnManager:
	extends TurnManager

	var test_board: Board = null
	var spent_actions: int = 0

	func on_player_action() -> void:
		if state == State.PLAYER and actions and actions.has_acted():
			spent_actions += 1
		actions.begin_turn(current_actor)
		actions.board = test_board


const FOE_CELL: Vector2i = Vector2i(2, 0)
const ITEM_CELL: Vector2i = Vector2i(3, 0)

var failures: PackedStringArray = []
var _universe: TilePanelTestUniverse = null
var _board: Board = null
var _hud: Hud = null
var _turn_manager: TilePanelTestTurnManager = null
var _actions: EntityActions = null
var _actor: Entity = null
var _foe: Entity = null
var _items_node: Node2D = null
var _floor_data: TerrainData = null
var _wall_data: TerrainData = null
var _placed_items: Array[Item] = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	await _test_tile_action_panel()
	if failures.is_empty():
		print("Tile action panel tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _test_tile_action_panel() -> void:
	var main_hand: AnatomyData = load(
			"res://resources/bodyparts/shared/main_hand.tres") as AnatomyData
	var hud_scene: PackedScene = load("res://scenes/hud/hud.tscn") as PackedScene
	var gold_data: ItemData = load(
			"res://resources/items/currencies/gold_piece.tres") as ItemData
	var sword_data: WeaponData = load(
			"res://resources/items/weapons/long_sword.tres") as WeaponData
	var skill_data: SkillData = load(
			"res://resources/skills/literacy.tres") as SkillData
	_floor_data = load("res://resources/terrain/dungeon_floor.tres") as TerrainData
	_wall_data = load("res://resources/terrain/wall.tres") as TerrainData
	var tile_set: TileSet = load("res://resources/tilesets/terrain.tres") as TileSet
	_expect(main_hand != null and hud_scene != null and gold_data != null
			and sword_data != null and skill_data != null
			and _floor_data != null and _wall_data != null and tile_set != null,
			"Tile panel test content should load.")
	if (not main_hand or not hud_scene or not gold_data or not sword_data
			or not skill_data or not _floor_data or not _wall_data
			or not tile_set):
		return

	_actor = _make_entity(_make_entity_data(main_hand, null, ""), "Aria", true)
	var foe_race: RaceData = RaceData.new()
	foe_race.name = "Goblinfolk"
	foe_race.body = _make_body(main_hand)
	_foe = _make_entity(
			_make_entity_data(main_hand, foe_race, "A test goblin."),
			"Goblin", false)
	_foe.level = 3

	_universe = TilePanelTestUniverse.new()
	_hud = hud_scene.instantiate() as Hud
	_hud.name = "Hud"
	_universe.add_child(_hud)
	var canvas_modulate: CanvasModulate = CanvasModulate.new()
	canvas_modulate.name = "CanvasModulate"
	_universe.add_child(canvas_modulate)
	var filters: CanvasLayer = CanvasLayer.new()
	filters.name = "Filters"
	_universe.add_child(filters)
	_turn_manager = TilePanelTestTurnManager.new()
	_turn_manager.name = "TurnManager"
	_universe.add_child(_turn_manager)

	var level: Level = Level.new()
	_universe.add_child(level)
	_board = Board.new()
	_board.name = "Board"
	level.add_child(_board)
	level.board = _board
	var ground_layer: TileMapLayer = TileMapLayer.new()
	ground_layer.name = "Ground"
	ground_layer.tile_set = tile_set
	level.add_child(ground_layer)
	var walls_layer: TileMapLayer = TileMapLayer.new()
	walls_layer.name = "Walls"
	walls_layer.tile_set = tile_set
	level.add_child(walls_layer)
	var entities_node: Node2D = Node2D.new()
	entities_node.name = "Entities"
	level.add_child(entities_node)
	entities_node.add_child(_actor)
	entities_node.add_child(_foe)
	_items_node = Node2D.new()
	_items_node.name = "Items"
	level.add_child(_items_node)
	_board.place(_actor, Vector2i.ZERO)
	_board.place(_foe, FOE_CELL)

	_actions = EntityActions.new()
	_turn_manager.add_child(_actions)
	_actions.board = _board
	_actions.perception = Perception.new(_board)
	_actions.stun_chance = 0.0
	_actions.confusion_chance = 0.0
	_turn_manager.actions = _actions
	_turn_manager.perception = _actions.perception
	_turn_manager.test_board = _board

	add_child(_universe)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame

	level.board = _board
	level.ensure_references()
	_universe.hud = _hud
	_universe.turn_manager = _turn_manager
	_universe.active_level = level
	_universe.party = [_actor]
	_universe.current_player_entity = _actor
	_universe.held_move = HeldMove.new()
	_hud.choice_activated.connect(_universe._on_choice_activated)
	_universe.world_secondary_clicked.connect(
			_universe._on_world_secondary_clicked)
	Journal.speaker = _actor
	# Assigned after _ready: _init_values rebuilds the skill set there.
	_foe.skills[skill_data] = 2
	var transient_property: PropertyData = PropertyData.new()
	transient_property.id = &"test_haste"
	transient_property.name = "Test Haste"
	var transient_effect: TransientEffectData = TransientEffectData.new()
	transient_effect.properties = [transient_property]
	_foe.active_transient_effects.append({
		"effect": transient_effect, "turns_remaining": 3})
	var affliction: AfflictionData = AfflictionData.new()
	affliction.id = &"test_affliction"
	affliction.name = "Test Affliction"
	_foe.afflictions.append(affliction)
	_foe.take_damage(2, _actor)

	# A lone visible entity: Info-only panel, free modal with essentials.
	_reset_scenario()
	_right_click(FOE_CELL)
	_expect(_universe._confirmation_kind
					== Universe.ConfirmationKind.ENTITY_ACTION
			and _hud.has_confirmation()
			and _hud.action_panel.title == _foe.get_display_name()
			and _row_metas() == [&"info", &"cancel"]
			and not _universe._path_move_active
			and _turn_manager.spent_actions == 0,
			"Right-clicking a lone entity should open its Info-only "
			+ "panel without moving or spending.")
	_universe._on_choice_activated(&"info")
	var info_panel: HudInfoPanel = _hud.info_panel
	_expect(_hud.has_info_panel() and not _hud.has_confirmation()
			and _turn_manager.spent_actions == 0,
			"Entity Info should dismiss the panel, open the modal "
			+ "and spend no turn.")
	_expect(info_panel.get_title_text() == _foe.get_display_name()
			and _info_row_value("Description") == "A test goblin."
			and _info_row_value("Race") == "Goblinfolk"
			and _info_row_value("Level") == str(_foe.level)
			and _info_row_value("HP") == "%d / %d" % [
					_foe.hit_points, _foe.max_hit_points]
			and _info_row_value("Challenge rating") == _cr_text(_foe)
			and _info_row_value("MP") == "<missing>",
			"The entity info modal should show description, race, "
			+ "level, HP and challenge rating (MP omitted at max 0).")
	var skill_label: String = (
			skill_data.name if not skill_data.name.is_empty()
			else String(skill_data.id).replace("_", " ").capitalize())
	_expect(String(_info_row_value(skill_label)).contains("2")
			and _info_row_value("Test Haste") == "3 turns"
			and _info_row_value("Test Affliction") == "",
			"The entity info modal should show the skill level, the "
			+ "transient with its duration, and the affliction.")
	_hud.close_info_panel()

	# Entity plus a grouped gold stack and a sword on one tile: the
	# picker lists the entity and both stacks (gold copies grouped).
	_reset_scenario()
	var gold_a: Item = _make_ground_item(gold_data, 3, FOE_CELL)
	var gold_b: Item = _make_ground_item(gold_data, 2, FOE_CELL)
	var sword_item: Item = _make_ground_item(sword_data, 1, FOE_CELL)
	_right_click(FOE_CELL)
	var picker_texts: Array[String] = _row_texts()
	_expect(_universe._confirmation_kind
					== Universe.ConfirmationKind.TILE_PICKER
			and _hud.has_confirmation()
			and _hud.action_panel.title == "Tile"
			and picker_texts.size() == 4
			and picker_texts[0] == _foe.get_display_name()
			and picker_texts[1].contains(gold_a.get_panel_name())
			and String(_hud.action_panel.get_rows()[1].get("suffix", "")) == "×5"
			and picker_texts[2].contains(sword_item.get_panel_name())
			and _row_metas() == [&"tile_pick_0", &"tile_pick_1",
					&"tile_pick_2", &"cancel"],
			"A multi-element tile should open a picker listing the "
			+ "entity and each item stack (copies grouped).")
	_universe._on_choice_activated(&"tile_pick_0")
	_expect(_universe._confirmation_kind
					== Universe.ConfirmationKind.ENTITY_ACTION
			and _hud.action_panel.title == _foe.get_display_name()
			and _turn_manager.spent_actions == 0,
			"Choosing the entity in the picker should open its panel.")
	_universe._on_choice_activated(&"cancel")
	_expect(not _hud.has_confirmation() and _turn_manager.spent_actions == 0,
			"Cancelling the entity panel should spend nothing.")

	# Choosing the gold stack opens its remote Info-only item panel;
	# Info shows the grouped quantity for free.
	_reset_scenario()
	gold_a = _make_ground_item(gold_data, 3, FOE_CELL)
	gold_b = _make_ground_item(gold_data, 2, FOE_CELL)
	_make_ground_item(sword_data, 1, FOE_CELL)
	_right_click(FOE_CELL)
	var gold_index: int = _row_index_containing(gold_a.get_panel_name())
	_universe._on_choice_activated(
			StringName("tile_pick_%d" % gold_index))
	_expect(_universe._confirmation_kind
					== Universe.ConfirmationKind.ITEM_ACTION
			and _hud.action_panel.title == gold_a.get_panel_name()
			and _row_metas() == [&"info", &"cancel"],
			"Choosing a distant ground stack should open its "
			+ "Info-only item panel.")
	_universe._on_choice_activated(&"info")
	_expect(_hud.info_panel.get_title_text() == gold_a.get_panel_name()
			and _info_row_value("Quantity") == "5"
			and _turn_manager.spent_actions == 0,
			"Ground item Info should show the grouped quantity "
			+ "and spend nothing.")
	_hud.close_info_panel()

	# Picker Cancel closes everything for free.
	_reset_scenario()
	_make_ground_item(gold_data, 1, FOE_CELL)
	_make_ground_item(sword_data, 1, FOE_CELL)
	_right_click(FOE_CELL)
	_expect(_universe._confirmation_kind
					== Universe.ConfirmationKind.TILE_PICKER,
			"Precondition: the picker should open for two stacks.")
	_universe._on_choice_activated(&"cancel")
	_expect(not _hud.has_confirmation() and _turn_manager.spent_actions == 0,
			"Cancelling the picker should spend nothing.")

	# A lone ground stack opens the remote Info-only panel directly.
	_reset_scenario()
	var lone_gold: Item = _make_ground_item(gold_data, 4, ITEM_CELL)
	_right_click(ITEM_CELL)
	_expect(_universe._confirmation_kind
					== Universe.ConfirmationKind.ITEM_ACTION
			and _hud.action_panel.title == lone_gold.get_panel_name()
			and _row_metas() == [&"info", &"cancel"],
			"A lone distant ground item should open its Info-only "
			+ "panel directly, with no picker.")
	_universe._on_choice_activated(&"cancel")

	# Entity on a structure tile: picker includes the terrain, titled
	# after it, and the terrain keeps its own panel. The synthetic
	# structure does not block sight, so the foe on it stays visible.
	_reset_scenario()
	var structure: TerrainData = TerrainData.new()
	structure.name = "Test Structure"
	structure.is_structure = true
	structure.walkable = false
	_board.set_terrain(FOE_CELL, _floor_data)
	_board.set_terrain(FOE_CELL, structure)
	_right_click(FOE_CELL)
	_expect(_universe._confirmation_kind
					== Universe.ConfirmationKind.TILE_PICKER
			and _hud.action_panel.title == structure.name
			and _row_texts() == [_foe.get_display_name(), structure.name, "Cancel"],
			"The picker on a structure tile should list the entity "
			+ "and the terrain, titled after the terrain.")
	var terrain_index: int = _row_index_containing(structure.name)
	_universe._on_choice_activated(
			StringName("tile_pick_%d" % terrain_index))
	_expect(_universe._confirmation_kind
					== Universe.ConfirmationKind.TERRAIN_ACTION
			and _hud.action_panel.title == structure.name
			and _row_metas() == [&"info", &"cancel"],
			"Choosing the terrain should open its panel "
			+ "(Info only for an unbreakable structure).")
	_universe._on_choice_activated(&"cancel")

	# A stale picker entry (the entity moved away meanwhile) is refused.
	_reset_scenario()
	_make_ground_item(gold_data, 1, FOE_CELL)
	_right_click(FOE_CELL)
	_board.place(_foe, Vector2i(5, 0))
	_universe._on_choice_activated(&"tile_pick_0")
	_expect(not _hud.has_confirmation() and _turn_manager.spent_actions == 0,
			"Choosing a picker entry that left the tile should open "
			+ "nothing and spend nothing.")

	# A concealed entity is not offered at all.
	_reset_scenario()
	_foe.concealed = true
	_right_click(FOE_CELL)
	_expect(not _hud.has_confirmation() and not _hud.has_info_panel(),
			"Right-clicking a tile whose only element is a concealed "
			+ "entity should open no panel.")
	_foe.concealed = false

	# The player's own tile (items or not) still opens the self panel.
	_reset_scenario()
	_make_ground_item(gold_data, 1, Vector2i.ZERO)
	_right_click(Vector2i.ZERO)
	_expect(_universe._confirmation_kind
					== Universe.ConfirmationKind.SELF_ACTION
			and _row_metas().has(&"wait")
			and not _row_metas().has(&"info"),
			"Right-clicking the player's own tile should still open "
			+ "the self panel.")
	_universe._dismiss_confirmation()

	Journal.speaker = null
	_universe.free()


func _reset_scenario() -> void:
	_universe._cancel_held_move()
	if _hud.has_confirmation():
		_universe._dismiss_confirmation()
	if _hud.has_info_panel():
		_hud.close_info_panel()
	for item: Item in _placed_items:
		if is_instance_valid(item):
			_board.unregister(item)
			_items_node.remove_child(item)
			item.free()
	_placed_items.clear()
	_turn_manager.spent_actions = 0
	_turn_manager.state = TurnManager.State.PLAYER
	_turn_manager.current_actor = _actor
	for cell: Vector2i in [Vector2i.ZERO, Vector2i(1, 0), FOE_CELL,
			ITEM_CELL, Vector2i(5, 0)]:
		_board.set_terrain(cell, _floor_data)
	_foe.concealed = false
	_board.place(_actor, Vector2i.ZERO)
	_board.place(_foe, FOE_CELL)
	_actions.begin_turn(_actor)
	_actions.board = _board
	Journal.clear()


func _right_click(tile: Vector2i) -> void:
	_universe.cursor_tile = tile
	var event: InputEventMouseButton = InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_RIGHT
	event.pressed = true
	event.double_click = false
	_universe._unhandled_input(event)


func _make_ground_item(item_data: ItemData, quantity: int,
		tile: Vector2i) -> Item:
	var item: Item = Item.new()
	item.data = item_data
	if quantity > 1:
		item.quantity = quantity
	_items_node.add_child(item)
	_board.place(item, tile)
	_placed_items.append(item)
	return item


func _row_metas() -> Array[StringName]:
	var result: Array[StringName] = []
	for row: Dictionary in _hud.action_panel.get_rows():
		result.append(row.get("meta") as StringName)
	return result


func _row_texts() -> Array[String]:
	var result: Array[String] = []
	for row: Dictionary in _hud.action_panel.get_rows():
		result.append(String(row.get("text", "")))
	return result


func _row_index_containing(fragment: String) -> int:
	var rows: Array[Dictionary] = _hud.action_panel.get_rows()
	for row_index: int in rows.size():
		if String(rows[row_index].get("text", "")).contains(fragment):
			return row_index
	return -1


func _info_row_value(label_text: String) -> String:
	for row: Dictionary in _hud.info_panel.get_rows():
		if String(row.get("label", "")) == label_text:
			return String(row.get("value", ""))
	return "<missing>"


func _cr_text(entity: Entity) -> String:
	var rating: float = Challenge.challenge_rating(entity)
	if rating == floorf(rating):
		return str(int(rating))
	return str(rating)


func _make_body(main_hand: AnatomyData) -> BodyData:
	var body: BodyData = BodyData.new()
	body.anatomy = [main_hand]
	return body


func _make_entity_data(main_hand: AnatomyData, race: RaceData,
		description: String) -> EntityData:
	var entity_race: RaceData = race
	if not entity_race:
		entity_race = RaceData.new()
		entity_race.body = _make_body(main_hand)
	var abilities: AbilityScores = AbilityScores.new()
	for code: StringName in AbilityScores.CODES:
		abilities.set_score(code, 10)
	var entity_data: EntityData = EntityData.new()
	entity_data.race = entity_race
	entity_data.base_abilities = abilities
	entity_data.description = description
	return entity_data


func _make_entity(entity_data: EntityData, entity_name: String,
		playable: bool) -> Entity:
	var entity: Entity = Entity.new()
	entity.data = entity_data
	entity.display_name = entity_name
	entity.is_playable = playable
	entity.walkable = false
	entity.team = (
			Helper.EntityTeam.FRIEND if playable
			else Helper.EntityTeam.FOE)
	var polygon: Polygon2D = Polygon2D.new()
	polygon.polygon = PackedVector2Array([
		Vector2(-8, -8), Vector2(8, -8), Vector2(8, 8), Vector2(-8, 8),
	])
	entity.add_child(polygon)
	return entity


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
