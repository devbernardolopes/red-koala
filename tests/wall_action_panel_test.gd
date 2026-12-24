extends Node

## Wall Action panel: right-clicking a visible structure terrain tile
## (a wall tile) opens its Action panel at once — Break when the terrain
## is breakable and the player stands next to it or can strike it within
## a reach weapon's clear line (phase 4c), Info always. Info opens
## the info modal with the terrain's tile preview and authored data, for
## free. A phasing player standing on the wall tile itself still gets the
## self Action panel instead. Expectations derive from the authored
## terrain resources.

class WallPanelTestUniverse:
	extends Universe

	var cursor_tile: Vector2i = Vector2i.ZERO

	func _ready() -> void:
		# The test wires every member by hand (see mouse_stairs test).
		pass

	func _world_tile_at_cursor() -> Vector2i:
		return cursor_tile


class WallPanelTestTurnManager:
	extends TurnManager

	var test_board: Board = null
	var spent_actions: int = 0

	func on_player_action() -> void:
		# Keep the same player turn open so panel actions can be told apart
		# from a spent turn by counting them here.
		if state == State.PLAYER and actions and actions.has_acted():
			spent_actions += 1
		actions.begin_turn(current_actor)
		actions.board = test_board


const WALL_CELL: Vector2i = Vector2i(1, 0)
const REACH_CELL: Vector2i = Vector2i(0, 2)
const BRICK_CELL: Vector2i = Vector2i(6, 0)
const TREE_CELL: Vector2i = Vector2i(1, 1)
const GROUND_CELL: Vector2i = Vector2i(0, 1)
const SYNTHETIC_CELL: Vector2i = Vector2i(4, 0)

var failures: PackedStringArray = []
var _floor_data: TerrainData = null
var _grass_data: TerrainData = null
var _wall_data: TerrainData = null
var _brick_data: TerrainData = null
var _tree_data: TerrainData = null
var _phasing: PropertyData = null
var _tile_set: TileSet = null
var _synthetic: TerrainData = null


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	await _test_wall_panel()
	if failures.is_empty():
		print("Wall action panel tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _load_terrain(filename: String) -> TerrainData:
	return load("res://resources/terrain/" + filename) as TerrainData


func _test_wall_panel() -> void:
	var main_hand: AnatomyData = load(
			"res://resources/bodyparts/shared/main_hand.tres") as AnatomyData
	var hud_scene: PackedScene = load("res://scenes/hud/hud.tscn") as PackedScene
	_floor_data = _load_terrain("dungeon_floor.tres")
	_grass_data = _load_terrain("grass.tres")
	_wall_data = _load_terrain("wall.tres")
	_brick_data = _load_terrain("brick_wall.tres")
	_tree_data = _load_terrain("tree.tres")
	_phasing = load(
			"res://resources/properties/phasing.tres") as PropertyData
	_tile_set = load("res://resources/tilesets/terrain.tres") as TileSet
	_expect(main_hand != null and hud_scene != null and _floor_data != null
			and _grass_data != null and _wall_data != null
			and _brick_data != null and _tree_data != null
			and _phasing != null and _tile_set != null,
			"Wall panel test content should load.")
	if not (main_hand and hud_scene and _floor_data and _grass_data
			and _wall_data and _brick_data and _tree_data and _phasing
			and _tile_set):
		return
	_expect(_wall_data.is_structure and _wall_data.breakable
			and not _wall_data.description.is_empty()
			and _wall_data.material != null,
			"Precondition: the authored wall should be a breakable structure "
			+ "with a description and a material.")

	# A breakable structure with DC 1, so any break roll destroys it.
	_synthetic = TerrainData.new()
	_synthetic.is_structure = true
	_synthetic.breakable = true
	_synthetic.max_hp = 1
	_synthetic.tile_source_id = _brick_data.tile_source_id
	_synthetic.tile_atlas_coords = _brick_data.tile_atlas_coords

	var race: RaceData = RaceData.new()
	var body: BodyData = BodyData.new()
	body.anatomy = [main_hand]
	race.body = body
	var abilities: AbilityScores = AbilityScores.new()
	for code: StringName in AbilityScores.CODES:
		abilities.set_score(code, 10)
	var entity_data: EntityData = EntityData.new()
	entity_data.race = race
	entity_data.base_abilities = abilities
	var actor: Entity = _make_entity(entity_data, "Aria")

	var universe: WallPanelTestUniverse = WallPanelTestUniverse.new()
	var hud: Hud = hud_scene.instantiate() as Hud
	hud.name = "Hud"
	universe.add_child(hud)
	var canvas_modulate: CanvasModulate = CanvasModulate.new()
	canvas_modulate.name = "CanvasModulate"
	universe.add_child(canvas_modulate)
	var filters: CanvasLayer = CanvasLayer.new()
	filters.name = "Filters"
	universe.add_child(filters)
	var turn_manager: WallPanelTestTurnManager = WallPanelTestTurnManager.new()
	turn_manager.name = "TurnManager"
	universe.add_child(turn_manager)

	var level: Level = Level.new()
	universe.add_child(level)
	var board: Board = Board.new()
	board.name = "Board"
	level.add_child(board)
	level.board = board
	var ground_layer: TileMapLayer = TileMapLayer.new()
	ground_layer.name = "Ground"
	ground_layer.tile_set = _tile_set
	level.add_child(ground_layer)
	var walls_layer: TileMapLayer = TileMapLayer.new()
	walls_layer.name = "Walls"
	walls_layer.tile_set = _tile_set
	level.add_child(walls_layer)
	var entities_node: Node2D = Node2D.new()
	entities_node.name = "Entities"
	level.add_child(entities_node)
	entities_node.add_child(actor)
	board.place(actor, Vector2i.ZERO)

	var actions: EntityActions = EntityActions.new()
	turn_manager.add_child(actions)
	actions.board = board
	actions.perception = Perception.new(board)
	actions.stun_chance = 0.0
	actions.confusion_chance = 0.0
	turn_manager.actions = actions
	turn_manager.perception = actions.perception
	turn_manager.test_board = board

	add_child(universe)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame

	level.board = board
	level.ensure_references()
	universe.hud = hud
	universe.turn_manager = turn_manager
	universe.active_level = level
	universe.party = [actor]
	universe.current_player_entity = actor
	universe.held_move = HeldMove.new()
	hud.choice_activated.connect(universe._on_choice_activated)
	# Universe._ready (skipped by this fixture) connects the world
	# secondary-click signal to its handler.
	universe.world_secondary_clicked.connect(universe._on_world_secondary_clicked)
	Journal.speaker = actor

	var fixture: Dictionary = {
		"universe": universe,
		"board": board,
		"actor": actor,
		"turn_manager": turn_manager,
		"actions": actions,
		"hud": hud,
	}

	# Adjacent authored wall: Break and Info, opened at once, and Info
	# shows the wall's tile, description, material and break data for free.
	_reset_scenario(fixture, Vector2i.ZERO)
	_right_click(fixture, WALL_CELL)
	_expect(universe._confirmation_kind == Universe.ConfirmationKind.TERRAIN_ACTION
			and hud.has_confirmation()
			and hud.action_panel.title == _wall_data.name
			and _row_metas(hud) == [&"break", &"info", &"cancel"],
			"Right-clicking an adjacent breakable wall should open its "
			+ "Action panel with Break and Info.")
	_expect(not universe._path_move_active
			and board.get_origin(actor) == Vector2i.ZERO,
			"The wall panel should open at once, without walking anywhere.")
	universe._on_choice_activated(&"info")
	_expect(hud.has_info_panel() and not hud.has_confirmation()
			and turn_manager.spent_actions == 0,
			"Info should dismiss the panel, open the modal and spend no turn.")
	var info_panel: HudInfoPanel = hud.info_panel
	_expect(info_panel.get_title_text() == _wall_data.name,
			"The wall info panel should be titled with the terrain name.")
	_expect(_info_row_value(info_panel, "Description") == _wall_data.description,
			"The wall info panel should show the authored description.")
	_expect(_info_row_value(info_panel, "Material")
			== _expected_material_name(_wall_data.material),
			"The wall info panel should show the authored material.")
	_expect(_info_row_value(info_panel, "HP")
			== "%d / %d" % [_wall_data.max_hp, _wall_data.max_hp],
			"The wall info panel should show current / max HP.")
	_expect(_tile_visual_region(info_panel) == _expected_tile_region(_wall_data),
			"The wall info panel should preview the wall's tile.")
	hud.close_info_panel()

	# A distant breakable wall offers no Break (it cannot be struck from
	# here), only Info; Cancel spends nothing.
	_reset_scenario(fixture, Vector2i.ZERO)
	_right_click(fixture, BRICK_CELL)
	_expect(universe._confirmation_kind == Universe.ConfirmationKind.TERRAIN_ACTION
			and hud.action_panel.title == _brick_data.name
			and _row_metas(hud) == [&"info", &"cancel"],
			"Right-clicking a distant breakable wall should offer Info only.")
	universe._on_choice_activated(&"cancel")
	_expect(not hud.has_confirmation() and not hud.has_info_panel()
			and turn_manager.spent_actions == 0
			and board.get_structure(BRICK_CELL) == _brick_data,
			"Cancelling the wall panel should spend nothing and break nothing.")

	# A breakable tree next door offers Break like any structure, and
	# breaking it from the panel spends the turn in place (phase 5a:
	# trees are breakable now).
	_reset_scenario(fixture, Vector2i.ZERO)
	_right_click(fixture, TREE_CELL)
	_expect(universe._confirmation_kind == Universe.ConfirmationKind.TERRAIN_ACTION
			and hud.action_panel.title == _tree_data.name
			and _row_metas(hud) == [&"break", &"info", &"cancel"],
			"Right-clicking an adjacent breakable tree should offer Break.")
	universe._on_choice_activated(&"break")
	_expect(turn_manager.spent_actions == 1
			and board.get_origin(actor) == Vector2i.ZERO
			and board.get_terrain_damage(TREE_CELL) > 0,
			"Breaking the tree from the panel should spend one turn "
			+ "and damage it without moving.")

	# Plain ground opens no panel.
	_reset_scenario(fixture, Vector2i.ZERO)
	_right_click(fixture, GROUND_CELL)
	_expect(not hud.has_confirmation() and not hud.has_info_panel(),
			"Right-clicking plain ground should open no panel.")

	# Break from the panel spends the turn and destroys the structure,
	# revealing the ground beneath it.
	_reset_scenario(fixture, Vector2i(SYNTHETIC_CELL.x, SYNTHETIC_CELL.y + 1))
	_right_click(fixture, SYNTHETIC_CELL)
	_expect(_row_metas(hud) == [&"break", &"info", &"cancel"],
			"An adjacent breakable structure should offer Break.")
	universe._on_choice_activated(&"break")
	_expect(turn_manager.spent_actions == 1
			and board.get_structure(SYNTHETIC_CELL) == null
			and board.get_ground(SYNTHETIC_CELL) == _grass_data
			and board.get_terrain(SYNTHETIC_CELL) == _grass_data
			and not hud.has_confirmation(),
			"Breaking from the panel should spend one turn and reveal "
			+ "the ground.")

	# Reach panel: with the authored spear (reach 2) equipped, a
	# breakable wall at distance 2 offers Break, and resolving it
	# strikes from where the actor stands, without moving.
	var spear_data: WeaponData = load(
			"res://resources/items/weapons/spear.tres") as WeaponData
	_expect(spear_data != null, "The authored spear should load.")
	if spear_data:
		var spear_item: Item = Item.new()
		spear_item.data = spear_data
		actor.inventory = [spear_item]
		_expect(actor.equip(spear_item) == Entity.EquipResult.EQUIPPED
				and actor.get_melee_reach() == spear_data.reach,
				"Precondition: the spear should equip with its "
				+ "authored reach.")
		_reset_scenario(fixture, Vector2i.ZERO)
		board.set_terrain(REACH_CELL, _floor_data)
		board.set_terrain(REACH_CELL, _brick_data)
		_right_click(fixture, REACH_CELL)
		_expect(universe._confirmation_kind
						== Universe.ConfirmationKind.TERRAIN_ACTION
				and hud.action_panel.title == _brick_data.name
				and _row_metas(hud) == [&"break", &"info", &"cancel"]
				and not universe._path_move_active
				and board.get_origin(actor) == Vector2i.ZERO,
				"Right-clicking a breakable wall within spear reach "
				+ "should offer Break at once.")
		universe._on_choice_activated(&"break")
		_expect(turn_manager.spent_actions == 1
				and board.get_origin(actor) == Vector2i.ZERO
				and _journal_has("hits " + _brick_data.name)
				and not hud.has_confirmation(),
				"Breaking at reach from the panel should spend one "
				+ "turn, strike the wall and not move.")

		# A structure between blocks the reach: Info only.
		_reset_scenario(fixture, Vector2i.ZERO)
		board.set_terrain(GROUND_CELL, _floor_data)
		board.set_terrain(GROUND_CELL, _brick_data)
		board.set_terrain(REACH_CELL, _floor_data)
		board.set_terrain(REACH_CELL, _brick_data)
		_right_click(fixture, REACH_CELL)
		_expect(hud.action_panel.title == _brick_data.name
				and _row_metas(hud) == [&"info", &"cancel"],
				"A breakable wall behind another structure should "
				+ "offer Info only.")
		universe._on_choice_activated(&"cancel")

		# Beyond the spear's reach: Info only.
		_reset_scenario(fixture, Vector2i.ZERO)
		board.set_terrain(Vector2i(0, 3), _floor_data)
		board.set_terrain(Vector2i(0, 3), _brick_data)
		_right_click(fixture, Vector2i(0, 3))
		_expect(_row_metas(hud) == [&"info", &"cancel"],
				"A breakable wall beyond spear reach should offer "
				+ "Info only.")
		universe._on_choice_activated(&"cancel")

		# Resolution re-checks reach: a panel opened in reach cannot
		# break from out of reach once the actor has moved away.
		_reset_scenario(fixture, Vector2i.ZERO)
		board.set_terrain(REACH_CELL, _floor_data)
		board.set_terrain(REACH_CELL, _brick_data)
		_right_click(fixture, REACH_CELL)
		_expect(_row_metas(hud) == [&"break", &"info", &"cancel"],
				"Precondition: the in-reach panel should offer Break.")
		board.place(actor, Vector2i(0, 5))
		universe._on_choice_activated(&"break")
		_expect(turn_manager.spent_actions == 0
				and board.get_origin(actor) == Vector2i(0, 5)
				and board.get_terrain_damage(REACH_CELL) == 0
				and not hud.has_confirmation(),
				"Resolving Break from out of reach should strike "
				+ "nothing and spend nothing.")

		# Reach 1 (unarmed again): distance 2 offers Info only, the
		# adjacent wall keeps its Break.
		actor.equip(spear_item)
		_expect(actor.get_melee_reach() == 1,
				"Precondition: unequipping the spear should leave "
				+ "reach 1.")
		_reset_scenario(fixture, Vector2i.ZERO)
		board.set_terrain(REACH_CELL, _floor_data)
		board.set_terrain(REACH_CELL, _brick_data)
		_right_click(fixture, REACH_CELL)
		_expect(_row_metas(hud) == [&"info", &"cancel"],
				"At reach 1, a wall at distance 2 should offer "
				+ "Info only.")
		universe._on_choice_activated(&"cancel")
		board.set_terrain(Vector2i(0, 3), _floor_data)
		_reset_scenario(fixture, Vector2i.ZERO)
		_right_click(fixture, WALL_CELL)
		_expect(_row_metas(hud) == [&"break", &"info", &"cancel"],
				"At reach 1, an adjacent breakable wall should "
				+ "keep its Break.")
		universe._on_choice_activated(&"cancel")

	# A phasing player standing on the wall tile gets the self panel, not
	# the wall panel.
	_reset_scenario(fixture, WALL_CELL)
	actor.add_property(_phasing)
	_right_click(fixture, WALL_CELL)
	_expect(universe._confirmation_kind
					== Universe.ConfirmationKind.SELF_ACTION
			and _row_metas(hud).has(&"wait")
			and not _row_metas(hud).has(&"break")
			and not _row_metas(hud).has(&"info"),
			"Right-clicking the phasing player's own wall tile should open "
			+ "the self Action panel.")
	universe._dismiss_confirmation()
	universe._on_world_secondary_clicked(WALL_CELL, null)
	_expect(not hud.has_confirmation(),
			"The world secondary-click handler should never open the wall "
			+ "panel for the tile the player stands on.")
	actor.remove_property(_phasing)

	Journal.speaker = null
	universe.free()


func _reset_scenario(fixture: Dictionary, actor_tile: Vector2i) -> void:
	var universe: Universe = fixture["universe"] as Universe
	var board: Board = fixture["board"] as Board
	var actor: Entity = fixture["actor"] as Entity
	var turn_manager: WallPanelTestTurnManager = (
			fixture["turn_manager"] as WallPanelTestTurnManager)
	var actions: EntityActions = fixture["actions"] as EntityActions
	var hud: Hud = fixture["hud"] as Hud
	universe._cancel_held_move()
	if hud.has_confirmation():
		universe._dismiss_confirmation()
	if hud.has_info_panel():
		hud.close_info_panel()
	turn_manager.spent_actions = 0
	turn_manager.state = TurnManager.State.PLAYER
	turn_manager.current_actor = actor
	board.set_terrain(WALL_CELL, _floor_data)
	board.set_terrain(WALL_CELL, _wall_data)
	board.set_terrain(BRICK_CELL, _floor_data)
	board.set_terrain(BRICK_CELL, _brick_data)
	board.set_terrain(TREE_CELL, _grass_data)
	board.set_terrain(TREE_CELL, _tree_data)
	board.set_terrain(GROUND_CELL, _floor_data)
	board.set_terrain(SYNTHETIC_CELL, _grass_data)
	board.set_terrain(SYNTHETIC_CELL, _synthetic)
	board.place(actor, actor_tile)
	actions.begin_turn(actor)
	actions.board = board
	Journal.clear()


func _right_click(fixture: Dictionary, tile: Vector2i) -> void:
	var universe: WallPanelTestUniverse = (
			fixture["universe"] as WallPanelTestUniverse)
	universe.cursor_tile = tile
	var event: InputEventMouseButton = InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_RIGHT
	event.pressed = true
	event.double_click = false
	universe._unhandled_input(event)


func _row_metas(hud: Hud) -> Array[StringName]:
	var result: Array[StringName] = []
	for row: Dictionary in hud.action_panel.get_rows():
		result.append(row.get("meta") as StringName)
	return result


func _info_row_value(info_panel: HudInfoPanel, label_text: String) -> String:
	for row: Dictionary in info_panel.get_rows():
		if String(row.get("label", "")) == label_text:
			return String(row.get("value", ""))
	return "<missing>"


func _tile_visual_region(info_panel: HudInfoPanel) -> Rect2:
	var visual: TextureRect = info_panel._tile_visual as TextureRect
	if not visual or not visual.visible:
		return Rect2()
	var atlas: AtlasTexture = visual.texture as AtlasTexture
	return atlas.region if atlas else Rect2()


func _expected_tile_region(terrain: TerrainData) -> Rect2:
	var source: TileSetAtlasSource = (
			_tile_set.get_source(terrain.tile_source_id) as TileSetAtlasSource)
	var region_size: Vector2i = source.texture_region_size
	if region_size == Vector2i.ZERO:
		region_size = _tile_set.tile_size
	return Rect2(
			Vector2(terrain.tile_atlas_coords * region_size),
			Vector2(region_size))


func _expected_material_name(material: MaterialData) -> String:
	if not material:
		return ""
	if not material.name.is_empty():
		return material.name
	return String(material.id).replace("_", " ").capitalize()


func _make_entity(entity_data: EntityData, entity_name: String) -> Entity:
	var entity: Entity = Entity.new()
	entity.data = entity_data
	entity.display_name = entity_name
	entity.is_playable = true
	entity.walkable = false
	entity.team = Helper.EntityTeam.FRIEND
	var polygon: Polygon2D = Polygon2D.new()
	polygon.polygon = PackedVector2Array([
		Vector2(-8, -8), Vector2(8, -8), Vector2(8, 8), Vector2(-8, 8),
	])
	entity.add_child(polygon)
	return entity


func _journal_has(fragment: String) -> bool:
	for entry: String in Journal.entries:
		if entry.contains(fragment):
			return true
	return false


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
