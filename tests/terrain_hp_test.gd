extends Node

## Structure HP, typed damage, visual stages and drops (phase 4):
## breakable terrain has hit points scaled by its material's per-kind
## modifiers, shows damage-stage tiles for the latest damaging kind,
## can be authored pre-damaged by painting a stage tile, prompts only
## while intact, is struck directly by bumps/held keys once damaged,
## and drops its authored items on destruction whatever the source.
## Expectations derive from the authored terrain/material resources.

class TerrainHpTestUniverse:
	extends Universe

	func _ready() -> void:
		# The test wires every member by hand (see mouse_stairs test).
		pass

	func _world_tile_at_cursor() -> Vector2i:
		return Vector2i.ZERO


class TerrainHpTestTurnManager:
	extends TurnManager

	var test_board: Board = null
	var spent_actions: int = 0

	func on_player_action() -> void:
		if state == State.PLAYER and actions and actions.has_acted():
			spent_actions += 1
		actions.begin_turn(current_actor)
		actions.board = test_board


const BRICK_CELL: Vector2i = Vector2i(2, 0)
const SEEDED_ONE_CELL: Vector2i = Vector2i(2, 2)
const SEEDED_TWO_CELL: Vector2i = Vector2i(2, 4)
const WALL_CELL: Vector2i = Vector2i(2, 6)
const KIND_STAGE_CELL: Vector2i = Vector2i(2, 8)
const IMMUNE_CELL: Vector2i = Vector2i(2, 10)
const MERGE_CELL: Vector2i = Vector2i(2, 12)

var failures: PackedStringArray = []
var _universe: TerrainHpTestUniverse = null
var _board: Board = null
var _actor: Entity = null
var _turn_manager: TerrainHpTestTurnManager = null
var _actions: EntityActions = null
var _hud: Hud = null
var _walls_layer: TileMapLayer = null
var _items_node: Node2D = null
var _floor_data: TerrainData = null
var _wall_data: TerrainData = null
var _brick_data: TerrainData = null
var _rubble_data: TerrainData = null
var _sword_data: WeaponData = null
var _main_hand: AnatomyData = null
var _terrain_break_count: int = 0


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	await _test_terrain_hp()
	if failures.is_empty():
		print("Terrain HP tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _load_terrain(filename: String) -> TerrainData:
	return load("res://resources/terrain/" + filename) as TerrainData


func _test_terrain_hp() -> void:
	var main_hand: AnatomyData = load(
			"res://resources/bodyparts/shared/main_hand.tres") as AnatomyData
	var hud_scene: PackedScene = load("res://scenes/hud/hud.tscn") as PackedScene
	var unphasable_tiles: TileSet = load(
			"res://resources/tilesets/unphasable.tres") as TileSet
	_floor_data = _load_terrain("dungeon_floor.tres")
	_wall_data = _load_terrain("wall.tres")
	_brick_data = _load_terrain("brick_wall.tres")
	_rubble_data = _load_terrain("rubble.tres")
	_sword_data = load(
			"res://resources/items/weapons/long_sword.tres") as WeaponData
	var clay := _load_terrain("brick_wall.tres").material
	_expect(main_hand != null and hud_scene != null and unphasable_tiles != null
			and _floor_data != null and _wall_data != null
			and _brick_data != null and _rubble_data != null
			and _sword_data != null and clay != null,
			"Terrain HP test content should load.")
	if not (main_hand and hud_scene and unphasable_tiles and _floor_data
			and _wall_data and _brick_data and _rubble_data and _sword_data
			and clay):
		return
	_main_hand = main_hand
	_expect(_brick_data.max_hp > 0 and _brick_data.damage_stages.size() == 2
			and not _brick_data.drops.is_empty(),
			"Precondition: authored brick wall should carry HP, two "
			+ "damage stages and drops.")
	_expect(int(clay.damage_modifiers.get(&"bludgeon", 0)) < 0
			and int(clay.damage_modifiers.get(&"slash", 0)) > 0
			and int(clay.damage_modifiers.get(&"pierce", 0)) > 0,
			"Precondition: authored clay should weaken to bludgeon and "
			+ "resist slash/pierce.")

	var synth_stage: TerrainDamageStage = TerrainDamageStage.new()
	synth_stage.tile_source_id = _brick_data.tile_source_id
	synth_stage.tile_atlas_coords = Vector2i(5, 5)
	synth_stage.kind_tiles = {&"slash": Vector2i(9, 9)}
	var kind_terrain: TerrainData = TerrainData.new()
	kind_terrain.is_structure = true
	kind_terrain.walkable = false
	kind_terrain.blocks_sight = true
	kind_terrain.breakable = true
	kind_terrain.max_hp = 30
	kind_terrain.tile_source_id = _brick_data.tile_source_id
	kind_terrain.tile_atlas_coords = _brick_data.tile_atlas_coords
	kind_terrain.material = clay
	kind_terrain.damage_stages = [synth_stage]
	var immune_material: MaterialData = MaterialData.new()
	immune_material.damage_modifiers = {&"physical": 100, &"slash": -50}
	var immune_terrain: TerrainData = TerrainData.new()
	immune_terrain.is_structure = true
	immune_terrain.walkable = false
	immune_terrain.breakable = true
	immune_terrain.max_hp = 30
	immune_terrain.material = immune_material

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
	_actor = _make_entity(entity_data, "Aria")

	_universe = TerrainHpTestUniverse.new()
	_hud = hud_scene.instantiate() as Hud
	_hud.name = "Hud"
	_universe.add_child(_hud)
	var canvas_modulate: CanvasModulate = CanvasModulate.new()
	canvas_modulate.name = "CanvasModulate"
	_universe.add_child(canvas_modulate)
	var filters: CanvasLayer = CanvasLayer.new()
	filters.name = "Filters"
	_universe.add_child(filters)
	_turn_manager = TerrainHpTestTurnManager.new()
	_turn_manager.name = "TurnManager"
	_universe.add_child(_turn_manager)

	var level: Level = Level.new()
	_universe.add_child(level)
	_board = Board.new()
	_board.name = "Board"
	level.add_child(_board)
	level.board = _board
	var tile_set: TileSet = load(
			"res://resources/tilesets/terrain.tres") as TileSet
	var ground_layer: TileMapLayer = TileMapLayer.new()
	ground_layer.name = "Ground"
	ground_layer.tile_set = tile_set
	level.add_child(ground_layer)
	for x: int in range(-2, 9):
		for y: int in range(-2, 16):
			ground_layer.set_cell(Vector2i(x, y), _floor_data.tile_source_id,
					_floor_data.tile_atlas_coords)
	_walls_layer = TileMapLayer.new()
	_walls_layer.name = "Walls"
	_walls_layer.tile_set = tile_set
	level.add_child(_walls_layer)
	_walls_layer.set_cell(BRICK_CELL, _brick_data.tile_source_id,
			_brick_data.tile_atlas_coords)
	_walls_layer.set_cell(SEEDED_ONE_CELL, _brick_data.tile_source_id,
			_brick_data.damage_stages[0].tile_atlas_coords)
	_walls_layer.set_cell(SEEDED_TWO_CELL, _brick_data.tile_source_id,
			_brick_data.damage_stages[1].tile_atlas_coords)
	_walls_layer.set_cell(WALL_CELL, _wall_data.tile_source_id,
			_wall_data.tile_atlas_coords)
	var unphasable_layer: TileMapLayer = TileMapLayer.new()
	unphasable_layer.name = "Unphasable"
	unphasable_layer.tile_set = unphasable_tiles
	level.add_child(unphasable_layer)
	unphasable_layer.set_cell(SEEDED_TWO_CELL, 0, Vector2i.ZERO)
	_items_node = Node2D.new()
	_items_node.name = "Items"
	level.add_child(_items_node)
	var entities_node: Node2D = Node2D.new()
	entities_node.name = "Entities"
	level.add_child(entities_node)
	entities_node.add_child(_actor)
	_board.place(_actor, Vector2i.ZERO)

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
	_actions.terrain_break_confirmation_requested.connect(
			_universe._on_terrain_break_confirmation_requested)
	_actions.terrain_break_confirmation_requested.connect(
			func(_entity: Entity, _cell: Vector2i) -> void:
				_terrain_break_count += 1)
	Journal.speaker = _actor

	level.load_terrain()
	if not _board.terrain_changed.is_connected(level._on_board_terrain_changed):
		_board.terrain_changed.connect(level._on_board_terrain_changed)
	if not _board.terrain_destroyed.is_connected(level._on_board_terrain_destroyed):
		_board.terrain_destroyed.connect(level._on_board_terrain_destroyed)
	_board.set_terrain(KIND_STAGE_CELL, kind_terrain)
	_board.set_terrain(IMMUNE_CELL, immune_terrain)
	_board.set_terrain(MERGE_CELL, _brick_data)
	var pre_existing: Item = _make_clay_brick(2)
	_items_node.add_child(pre_existing)
	_board.place(pre_existing, MERGE_CELL)

	_test_seeded_and_stages()
	_test_modifiers(kind_terrain)
	_test_intact_no_prompt_and_info()
	_test_held_destruction()
	_test_phasing_passthrough_and_drops()
	_test_drop_merging()
	_test_marked_seeded()
	_test_stun_and_fumble()
	_test_wall_broken_into()

	Input.action_release(&"right")
	Journal.speaker = null
	_universe.free()


func _reset(tile: Vector2i, phasing: bool = false) -> void:
	_actor.is_phasing = phasing
	_board.place(_actor, tile)
	_turn_manager.state = TurnManager.State.PLAYER
	_turn_manager.current_actor = _actor
	_turn_manager.spent_actions = 0
	_actions.begin_turn(_actor)
	_actions.board = _board
	_terrain_break_count = 0
	if _hud.has_confirmation():
		_universe._dismiss_confirmation()
	if _hud.has_info_panel():
		_hud.close_info_panel()
	Journal.clear()


func _test_seeded_and_stages() -> void:
	var threshold_one: int = _board.stage_damage_threshold(_brick_data, 1)
	var threshold_two: int = _board.stage_damage_threshold(_brick_data, 2)
	_expect(_board.get_terrain_damage(SEEDED_ONE_CELL) == threshold_one
			and _board.get_damage_stage(SEEDED_ONE_CELL) == 1,
			"A cell painted with stage 1's tile should start pre-damaged "
			+ "at its threshold.")
	_expect(_board.get_terrain_damage(SEEDED_TWO_CELL) == threshold_two
			and _board.get_damage_stage(SEEDED_TWO_CELL) == 2,
			"A cell painted with stage 2's tile should start pre-damaged "
			+ "at its threshold.")
	_expect(_board.get_terrain_damage(BRICK_CELL) == 0
			and _board.get_damage_stage(BRICK_CELL) == 0
			and bool(_board.resolve_structure_tile(BRICK_CELL)
					.get("keep_variant", false)),
			"An undamaged brick should sit at stage 0 keeping variants.")
	_expect(_board.resolve_structure_tile(SEEDED_ONE_CELL)
					.get("atlas_coords") == Vector2i(1, 1)
			and _board.resolve_structure_tile(SEEDED_TWO_CELL)
					.get("atlas_coords") == Vector2i(2, 1),
			"Seeded cells should resolve to their painted stage tiles.")


func _test_modifiers(kind_terrain: TerrainData) -> void:
	var outcome: Dictionary = _board.damage_terrain_typed(
			KIND_STAGE_CELL, 10, &"slash")
	_expect(int(outcome["dealt"]) == 5 and not bool(outcome["destroyed"])
			and _board.get_terrain_damage(KIND_STAGE_CELL) == 5
			and _board.get_damage_stage(KIND_STAGE_CELL) == 0,
			"Slash against clay resistance should deal half damage.")
	outcome = _board.damage_terrain_typed(KIND_STAGE_CELL, 10, &"slash")
	_expect(int(outcome["dealt"]) == 5
			and _board.get_terrain_damage(KIND_STAGE_CELL) == 10
			and _board.get_damage_stage(KIND_STAGE_CELL) == 0,
			"Accumulated resisted damage should stay below the stage "
			+ "threshold.")
	outcome = _board.damage_terrain_typed(KIND_STAGE_CELL, 10, &"slash")
	_expect(int(outcome["dealt"]) == 5
			and _board.get_damage_stage(KIND_STAGE_CELL) == 1
			and _board.resolve_structure_tile(KIND_STAGE_CELL)
					.get("atlas_coords") == Vector2i(9, 9),
			"Reaching stage 1 by slash should show the slash-kind tile.")
	outcome = _board.damage_terrain_typed(KIND_STAGE_CELL, 1, &"bludgeon")
	_expect(int(outcome["dealt"]) == 2
			and _board.resolve_structure_tile(KIND_STAGE_CELL)
					.get("atlas_coords") == Vector2i(5, 5),
			"A bludgeon weakness strike should deal double and fall back "
			+ "to the generic stage tile.")
	outcome = _board.damage_terrain_typed(KIND_STAGE_CELL, 10, &"physical")
	_expect(int(outcome["dealt"]) == 10 and not bool(outcome["destroyed"]),
			"An unmodified kind should deal full damage.")

	_reset(Vector2i(1, 10), true)
	_expect(_actions.break_terrain(_actor, IMMUNE_CELL)
			and _actions.has_acted()
			and _board.get_terrain_damage(IMMUNE_CELL) == 0
			and _journal_has("had no effect"),
			"Immune terrain should take no damage, spend the action and "
			+ "journal no effect.")
	outcome = _board.damage_terrain_typed(IMMUNE_CELL, 10, &"slash")
	_expect(int(outcome["dealt"]) == 15
			and _board.get_terrain_damage(IMMUNE_CELL) == 15,
			"A negative modifier should scale damage up as a weakness.")
	_expect(kind_terrain == _board.get_structure(KIND_STAGE_CELL),
			"Precondition: the kind-stage cell should still stand.")


func _test_intact_no_prompt_and_info() -> void:
	_reset(Vector2i(1, 0))
	_expect(not _actions.bump(_actor, Vector2i.RIGHT)
			and not _actions.has_acted()
			and _board.get_origin(_actor) == Vector2i(1, 0)
			and _actor.facing == Helper.Facing.EAST
			and _terrain_break_count == 0 and not _hud.has_confirmation(),
			"Bumping an undamaged breakable wall should be refused "
			+ "silently, facing the wall, with no prompt.")

	var outcome: Dictionary = _board.damage_terrain_typed(
			BRICK_CELL, _board.stage_damage_threshold(_brick_data, 1), &"physical")
	_expect(int(outcome["dealt"]) > 0
			and _board.get_damage_stage(BRICK_CELL) == 1
			and _walls_layer.get_cell_atlas_coords(BRICK_CELL)
					== _brick_data.damage_stages[0].tile_atlas_coords,
			"Reaching stage 1 should repaint the stage tile.")
	_universe._open_terrain_info(BRICK_CELL)
	_expect(_hud.has_info_panel(),
			"Terrain info should open for the damaged brick.")
	var info_panel: HudInfoPanel = _hud.info_panel
	var damage_now: int = _board.get_terrain_damage(BRICK_CELL)
	_expect(_info_row_value(info_panel, "HP")
			== "%d / %d" % [_brick_data.max_hp - damage_now, _brick_data.max_hp],
			"The info panel should show current / max HP.")
	var expected_rows: Array = _expected_modifier_rows(_brick_data.material)
	_expect(_info_row_value(info_panel, "Weaknesses") == expected_rows[0]
			and _info_row_value(info_panel, "Resistances") == expected_rows[1],
			"The info panel should list material weaknesses and "
			+ "resistances.")
	_expect(_shown_tile_region(info_panel)
			== _expected_tile_region(_brick_data.tile_source_id,
					_brick_data.damage_stages[0].tile_atlas_coords),
			"The info panel should preview the tile currently shown.")
	_hud.close_info_panel()
	_universe._dismiss_confirmation()


func _test_held_destruction() -> void:
	_reset(Vector2i(1, 0))
	Input.action_release(&"right")
	_universe._unhandled_input(_action_event(&"right"))
	Input.action_press(&"right")
	_expect(_universe.held_move.active
			and _board.get_origin(_actor) == Vector2i(1, 0)
			and _board.get_terrain_damage(BRICK_CELL) > 0,
			"The first held press should strike the damaged wall.")
	var repeats: int = 0
	while _universe.held_move.active and repeats < 40:
		_universe._process_held_move(1.0)
		repeats += 1
	_expect(not _universe.held_move.active
			and _board.get_structure(BRICK_CELL) == null
			and _board.get_ground(BRICK_CELL) == _floor_data
			and _board.get_origin(_actor) == Vector2i(1, 0),
			"Held strikes should destroy the wall and stop without "
			+ "walking on.")
	_expect(_journal_has("broke")
			and _dropped_brick_quantity(BRICK_CELL) >= 3
			and _dropped_brick_quantity(BRICK_CELL) <= 6,
			"Destruction should journal the break and drop 3-6 clay "
			+ "bricks on the cell.")
	Input.action_release(&"right")


func _test_phasing_passthrough_and_drops() -> void:
	var threshold_one: int = _board.stage_damage_threshold(_brick_data, 1)
	_reset(Vector2i(1, 2), true)
	_expect(_actions.bump(_actor, Vector2i.RIGHT)
			and _board.get_origin(_actor) == SEEDED_ONE_CELL
			and _board.get_terrain_damage(SEEDED_ONE_CELL) == threshold_one
			and _terrain_break_count == 0 and not _hud.has_confirmation(),
			"A phasing bump into a damaged wall should pass through "
			+ "without striking or prompting.")
	var outcome: Dictionary = _board.damage_terrain_typed(
			SEEDED_ONE_CELL, _brick_data.max_hp, &"physical")
	_expect(bool(outcome["destroyed"])
			and _board.get_structure(SEEDED_ONE_CELL) == null
			and _board.get_ground(SEEDED_ONE_CELL) == _floor_data,
			"Typed damage should destroy the seeded wall and reveal "
			+ "the ground.")
	_expect(_dropped_brick_quantity(SEEDED_ONE_CELL) >= 3
			and _dropped_brick_quantity(SEEDED_ONE_CELL) <= 6,
			"Destruction by any damage source should drop the authored "
			+ "clay bricks.")


func _test_drop_merging() -> void:
	var before: int = _dropped_brick_quantity(MERGE_CELL)
	_expect(before == 2,
			"Precondition: the merge cell should hold the pre-placed "
			+ "stack of 2.")
	var outcome: Dictionary = _board.damage_terrain_typed(
			MERGE_CELL, _brick_data.max_hp, &"physical")
	_expect(bool(outcome["destroyed"])
			and _brick_stack_count(MERGE_CELL) == 1
			and _dropped_brick_quantity(MERGE_CELL) >= before + 3
			and _dropped_brick_quantity(MERGE_CELL) <= before + 6,
			"Drops should merge into the existing ground stack on the "
			+ "cell.")


func _test_marked_seeded() -> void:
	var damage_before: int = _board.get_terrain_damage(SEEDED_TWO_CELL)
	_reset(Vector2i(1, 4), true)
	_expect(_actions.bump(_actor, Vector2i.RIGHT)
			and _actions.has_acted()
			and _board.get_origin(_actor) == Vector2i(1, 4)
			and _board.get_terrain_damage(SEEDED_TWO_CELL) > damage_before
			and _terrain_break_count == 0 and not _hud.has_confirmation(),
			"A phasing bump into a marked damaged wall should strike it "
			+ "directly.")
	var outcome: Dictionary = _board.damage_terrain_typed(
			SEEDED_TWO_CELL, 100, &"bludgeon")
	_expect(bool(outcome["destroyed"])
			and _board.get_structure(SEEDED_TWO_CELL) == null,
			"Destroying the marked wall should need no mark clean-up.")
	_reset(Vector2i(1, 4), true)
	_expect(_actions.bump(_actor, Vector2i.RIGHT, false, false)
			and _board.get_origin(_actor) == SEEDED_TWO_CELL,
			"Phasing should pass onto the destroyed marked cell.")


func _test_stun_and_fumble() -> void:
	var stunned: PropertyData = load(
			"res://resources/properties/stunned.tres") as PropertyData
	_actor.add_property(stunned)
	_actions.stun_chance = 1.0
	_reset(Vector2i(1, 6))
	_expect(_actions.break_terrain(_actor, WALL_CELL)
			and _actions.has_acted()
			and _board.get_terrain_damage(WALL_CELL) == 0,
			"A stunned break attempt should spend the action and deal "
			+ "no damage.")
	_actions.stun_chance = 0.0
	_actor.remove_property(stunned)

	var fumbling: PropertyData = load(
			"res://resources/properties/fumbling.tres") as PropertyData
	var sword: Item = Item.new()
	sword.data = _sword_data
	_actor.inventory = [sword]
	_expect(_actor.equip(sword) == Entity.EquipResult.EQUIPPED,
			"Precondition: the sword fixture should equip.")
	_actor.add_property(fumbling)
	_actions.fumble_chance = 1.0
	_reset(Vector2i(1, 6))
	_expect(_actions.break_terrain(_actor, WALL_CELL)
			and _actions.has_acted()
			and _board.get_terrain_damage(WALL_CELL) == 0
			and not sword.is_equipped
			and _board.get_elements_at(Vector2i(1, 6)).has(sword),
			"A fumbled break attempt should spend the action, drop the "
			+ "weapon and deal no damage.")
	_actions.fumble_chance = 0.0
	_actor.remove_property(fumbling)
	_board.unregister(sword)
	sword.free()


func _test_wall_broken_into() -> void:
	var outcome: Dictionary = _board.damage_terrain_typed(
			WALL_CELL, _wall_data.max_hp, &"physical")
	_expect(bool(outcome["destroyed"])
			and _board.get_structure(WALL_CELL) == null
			and _board.get_ground(WALL_CELL) == _rubble_data,
			"Destroying the authored wall should apply its broken_into "
			+ "rubble.")


func _is_clay_brick(element: Base) -> bool:
	return (element is Item
			and (element as Item).get_item_data() != null
			and (element as Item).get_item_data().id == &"clay_brick")


func _dropped_brick_quantity(cell: Vector2i) -> int:
	var total: int = 0
	for element: Base in _board.get_elements_at(cell):
		if _is_clay_brick(element):
			total += (element as Item).quantity
	return total


func _brick_stack_count(cell: Vector2i) -> int:
	var count: int = 0
	for element: Base in _board.get_elements_at(cell):
		if _is_clay_brick(element):
			count += 1
	return count


func _make_clay_brick(quantity: int) -> Item:
	var scene: PackedScene = load(
			"res://scenes/items/weapons/clay_brick.tscn") as PackedScene
	var item: Item = scene.instantiate() as Item
	item.quantity = quantity
	return item


func _info_row_value(info_panel: HudInfoPanel, label_text: String) -> String:
	for row: Dictionary in info_panel.get_rows():
		if String(row.get("label", "")) == label_text:
			return String(row.get("value", ""))
	return "<missing>"


func _shown_tile_region(info_panel: HudInfoPanel) -> Rect2:
	var visual: TextureRect = info_panel._tile_visual as TextureRect
	if not visual or not visual.visible:
		return Rect2()
	var atlas: AtlasTexture = visual.texture as AtlasTexture
	return atlas.region if atlas else Rect2()


func _expected_tile_region(source_id: int, atlas_coords: Vector2i) -> Rect2:
	var tile_set: TileSet = _walls_layer.tile_set
	var source: TileSetAtlasSource = (
			tile_set.get_source(source_id) as TileSetAtlasSource)
	var region_size: Vector2i = source.texture_region_size
	if region_size == Vector2i.ZERO:
		region_size = tile_set.tile_size
	return Rect2(Vector2(atlas_coords * region_size), Vector2(region_size))


## [weaknesses, resistances] display strings derived from [param material]'s
## authored modifiers, in authored order.
func _expected_modifier_rows(material: MaterialData) -> Array:
	var weaknesses: Array[String] = []
	var resistances: Array[String] = []
	for kind_id: StringName in material.damage_modifiers.keys():
		var modifier: int = material.damage_modifiers[kind_id]
		var kind_name: String = String(kind_id).replace("_", " ").capitalize()
		if modifier < 0:
			weaknesses.append(kind_name)
		elif modifier >= 100:
			resistances.append("%s (immune)" % kind_name)
		elif modifier > 0:
			resistances.append("%s (%d%%)" % [kind_name, modifier])
	return [", ".join(weaknesses), ", ".join(resistances)]


func _journal_has(fragment: String) -> bool:
	for entry: String in Journal.entries:
		if entry.contains(fragment):
			return true
	return false


func _action_event(action: StringName) -> InputEventAction:
	var event: InputEventAction = InputEventAction.new()
	event.action = action
	event.pressed = true
	return event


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


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
