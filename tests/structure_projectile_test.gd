extends Node

## Ranged, natural ranged, thrown-weapon and magic structure damage
## (phase 4b): a shot/throw/effect that stops at a breakable structure
## damages it through the shared typed-damage path — material scale,
## stage tiles, drops — with no attack roll, deferred until a flying
## projectile/thrown item arrives. Aiming can target breakable
## structures, including adjacent ones, while aiming short reaches
## nothing. Entity damage, ammo, fumbles and costs are unchanged.
## Expectations derive from the authored resources and the synthetic
## weapon/effect fields authored here.

class StructureProjectileUniverse:
	extends Universe

	func _ready() -> void:
		# The test wires every member by hand (see mouse_stairs test).
		pass

	func _world_tile_at_cursor() -> Vector2i:
		return Vector2i.ZERO


class StructureProjectileTurnManager:
	extends TurnManager

	var test_board: Board = null
	var spent_actions: int = 0

	func on_player_action() -> void:
		if state == State.PLAYER and actions and actions.has_acted():
			spent_actions += 1
		actions.begin_turn(current_actor)
		actions.board = test_board


const RANGED_CELL: Vector2i = Vector2i(3, 0)
const NATURAL_CELL: Vector2i = Vector2i(3, 2)
const THROW_CELL: Vector2i = Vector2i(3, 4)
const MAGIC_CELL: Vector2i = Vector2i(3, 6)
const FAR_BRICK_CELL: Vector2i = Vector2i(28, 8)
const FRONT_BRICK_CELL: Vector2i = Vector2i(3, 9)
const DIAGONAL_BRICK_CELL: Vector2i = Vector2i(2, 12)
const ADJACENT_BRICK_CELL: Vector2i = Vector2i(2, 13)
const FLASK_TARGET_CELL: Vector2i = Vector2i(3, 14)
const ARROW_HAND_CELL: Vector2i = Vector2i(3, 15)
const DEFERRED_CELL: Vector2i = Vector2i(3, 16)
const AIM_BRICK_CELL: Vector2i = Vector2i(2, 18)
const THROW_AIM_WALL_CELL: Vector2i = Vector2i(3, 20)

var failures: PackedStringArray = []
var _universe: StructureProjectileUniverse = null
var _board: Board = null
var _hud: Hud = null
var _turn_manager: StructureProjectileTurnManager = null
var _actions: EntityActions = null
var _items_node: Node2D = null
var _floor_data: TerrainData = null
var _brick_data: TerrainData = null
var _wall_data: TerrainData = null
var _ranged_actor: Entity = null
var _natural_actor: Entity = null
var _throw_actor: Entity = null
var _magic_actor: Entity = null
var _flight_actor: Entity = null
var _main_hand: AnatomyData = null
var _quiver: AnatomyData = null
var _synth_terrain: TerrainData = null
var _synth_dagger_data: WeaponData = null
var _clay_brick_scene: PackedScene = null
var _wand: Wand = null


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	await _test_structure_projectiles()
	if failures.is_empty():
		print("Structure projectile tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _load_terrain(filename: String) -> TerrainData:
	return load("res://resources/terrain/" + filename) as TerrainData


func _test_structure_projectiles() -> void:
	var hud_scene: PackedScene = load("res://scenes/hud/hud.tscn") as PackedScene
	_main_hand = load(
			"res://resources/bodyparts/shared/main_hand.tres") as AnatomyData
	_quiver = load(
			"res://resources/bodyparts/shared/quiver.tres") as AnatomyData
	_floor_data = _load_terrain("dungeon_floor.tres")
	_brick_data = _load_terrain("brick_wall.tres")
	_wall_data = _load_terrain("wall.tres")
	var slash_data: DamageData = load(
			"res://resources/damages/slash.tres") as DamageData
	var bow_data: WeaponData = load(
			"res://resources/items/weapons/bow.tres") as WeaponData
	var arrow_data: WeaponData = load(
			"res://resources/items/weapons/arrow.tres") as WeaponData
	var clay_brick_scene: PackedScene = load(
			"res://scenes/items/weapons/clay_brick.tscn") as PackedScene
	_clay_brick_scene = clay_brick_scene
	var fire_scene: PackedScene = load(
			"res://scenes/projectiles/fire_projectile.tscn") as PackedScene
	var arrow_scene: PackedScene = load(
			"res://scenes/items/weapons/arrow.tscn") as PackedScene
	var flask_scene: PackedScene = load(
			"res://scenes/items/tools/glass_flask.tscn") as PackedScene
	_expect(hud_scene != null and _main_hand != null and _quiver != null
			and _floor_data != null and _brick_data != null
			and _wall_data != null and slash_data != null and bow_data != null
			and arrow_data != null and clay_brick_scene != null
			and fire_scene != null and arrow_scene != null
			and flask_scene != null,
			"Structure projectile test content should load.")
	if not (hud_scene and _main_hand and _quiver and _floor_data
			and _brick_data and _wall_data and slash_data and bow_data
			and arrow_data and clay_brick_scene and fire_scene
			and arrow_scene and flask_scene):
		return
	_expect(arrow_data.requires_weapon,
			"Precondition: arrows should require a launcher.")

	# One synthetic breakable structure: 12 HP, one stage at 6 damage
	# (generic (5,5); slash (9,9), pierce (8,8)), clay-like modifiers,
	# dropping a fixed stack of 2 clay bricks.
	var synth_material: MaterialData = MaterialData.new()
	synth_material.damage_modifiers = {&"slash": -100, &"pierce": 50}
	var synth_stage: TerrainDamageStage = TerrainDamageStage.new()
	synth_stage.tile_source_id = _brick_data.tile_source_id
	synth_stage.tile_atlas_coords = Vector2i(5, 5)
	synth_stage.kind_tiles = {&"slash": Vector2i(9, 9), &"pierce": Vector2i(8, 8)}
	var drop_entry: LoadoutEntry = LoadoutEntry.new()
	drop_entry.scene = clay_brick_scene
	drop_entry.min_quantity = 2
	drop_entry.max_quantity = 2
	_synth_terrain = TerrainData.new()
	_synth_terrain.is_structure = true
	_synth_terrain.walkable = false
	_synth_terrain.blocks_sight = true
	_synth_terrain.breakable = true
	_synth_terrain.max_hp = 12
	_synth_terrain.tile_source_id = _brick_data.tile_source_id
	_synth_terrain.tile_atlas_coords = _brick_data.tile_atlas_coords
	_synth_terrain.material = synth_material
	_synth_terrain.damage_stages = [synth_stage]
	_synth_terrain.drops = [drop_entry]

	# Synthetic 1d1 weapons with fixed bonuses, for exact damage.
	var synth_arrow_data: WeaponData = WeaponData.new()
	synth_arrow_data.damage_dice = 1
	synth_arrow_data.damage_sides = 1
	synth_arrow_data.damage_bonus = 1
	synth_arrow_data.damage_type = load(
			"res://resources/damages/pierce.tres") as DamageData
	synth_arrow_data.ranged = true
	synth_arrow_data.requires_weapon = true
	var synth_bow_data: WeaponData = WeaponData.new()
	synth_bow_data.damage_dice = 1
	synth_bow_data.damage_sides = 1
	synth_bow_data.projectiles = [synth_arrow_data] as Array[WeaponData]
	synth_bow_data.ranged = true
	synth_bow_data.requires_all_slots = true
	_synth_dagger_data = WeaponData.new()
	_synth_dagger_data.damage_dice = 1
	_synth_dagger_data.damage_sides = 1
	_synth_dagger_data.damage_bonus = 1
	_synth_dagger_data.damage_type = slash_data
	_synth_dagger_data.requires_weapon = false

	var natural_attack: NaturalAttackData = NaturalAttackData.new()
	natural_attack.damage_dice = 1
	natural_attack.damage_sides = 1
	natural_attack.damage_bonus = 2
	natural_attack.damage_type = slash_data
	natural_attack.ranged = true
	natural_attack.min_range = 8
	natural_attack.max_range = 8

	_ranged_actor = _make_actor("Archer", [_main_hand, _quiver], Vector2i(0, 0))
	var ranged_bow: Item = _make_item(synth_bow_data)
	var ranged_arrows: Item = _make_item(synth_arrow_data)
	ranged_arrows.quantity = 30
	_ranged_actor.inventory = [ranged_arrows]
	_equip(_ranged_actor, _main_hand, ranged_bow)
	_equip(_ranged_actor, _quiver, ranged_arrows)
	_natural_actor = _make_actor(
			"Spitter", [_main_hand], Vector2i(0, 2), natural_attack)
	var throw_part: AnatomyData = AnatomyData.new()
	throw_part.id = &"test_throw_part"
	throw_part.can_throw_items = true
	_throw_actor = _make_actor("Thrower", [_main_hand, throw_part],
			Vector2i(0, 4))
	_magic_actor = _make_actor("Caster", [_main_hand], Vector2i(0, 6))
	var effect: MysticEffectData = MysticEffectData.new()
	effect.kind = MagicEffectData.Kind.DAMAGE
	effect.target_kind = Helper.SpellTarget.DIRECTION
	effect.dice = 1
	effect.sides = 1
	effect.bonus = 2
	effect.damage_type = slash_data
	effect.min_range = 8
	effect.max_range = 8
	var wand_data: WandData = WandData.new()
	wand_data.name = "Test Wand"
	wand_data.max_charges = 99
	wand_data.effects = [effect] as Array[MysticEffectData]
	wand_data.projectile_scene = fire_scene
	_wand = Wand.new()
	_wand.data = wand_data
	_wand.charges = 99
	_equip(_magic_actor, _main_hand, _wand)
	_flight_actor = _make_actor("Flyer", [_main_hand, _quiver], Vector2i(0, 16))
	var flight_bow: Item = _make_item(bow_data)
	var flight_arrows: Item = arrow_scene.instantiate() as Item
	flight_arrows.quantity = 5
	_flight_actor.inventory = [flight_arrows]
	_equip(_flight_actor, _main_hand, flight_bow)
	_equip(_flight_actor, _quiver, flight_arrows)

	_universe = StructureProjectileUniverse.new()
	_hud = hud_scene.instantiate() as Hud
	_hud.name = "Hud"
	_universe.add_child(_hud)
	var canvas_modulate: CanvasModulate = CanvasModulate.new()
	canvas_modulate.name = "CanvasModulate"
	_universe.add_child(canvas_modulate)
	var filters: CanvasLayer = CanvasLayer.new()
	filters.name = "Filters"
	_universe.add_child(filters)
	_turn_manager = StructureProjectileTurnManager.new()
	_turn_manager.name = "TurnManager"
	_universe.add_child(_turn_manager)

	var level: Level = Level.new()
	_universe.add_child(level)
	_board = Board.new()
	_board.name = "Board"
	level.add_child(_board)
	level.board = _board
	_items_node = Node2D.new()
	_items_node.name = "Items"
	level.add_child(_items_node)
	var entities_node: Node2D = Node2D.new()
	entities_node.name = "Entities"
	level.add_child(entities_node)
	for actor: Entity in [_ranged_actor, _natural_actor, _throw_actor,
			_magic_actor, _flight_actor]:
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

	add_child(_universe)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame

	level.board = _board
	level.ensure_references()
	_universe.hud = _hud
	_universe.turn_manager = _turn_manager
	_universe.active_level = level
	_universe.party = [_ranged_actor]
	_universe.current_player_entity = _ranged_actor
	_universe.held_move = HeldMove.new()
	Journal.speaker = _ranged_actor
	if not _board.terrain_destroyed.is_connected(level._on_board_terrain_destroyed):
		_board.terrain_destroyed.connect(level._on_board_terrain_destroyed)

	for synth_cell: Vector2i in [RANGED_CELL, NATURAL_CELL, THROW_CELL,
			MAGIC_CELL, DEFERRED_CELL]:
		_board.set_terrain(synth_cell, _floor_data)
		_board.set_terrain(synth_cell, _synth_terrain)
	for brick_cell: Vector2i in [FAR_BRICK_CELL, FRONT_BRICK_CELL,
			DIAGONAL_BRICK_CELL, ADJACENT_BRICK_CELL, FLASK_TARGET_CELL,
			ARROW_HAND_CELL, AIM_BRICK_CELL, THROW_AIM_WALL_CELL]:
		_board.set_terrain(brick_cell, _floor_data)
		_board.set_terrain(brick_cell, _brick_data)
	_board.set_terrain(Vector2i(2, 11), _wall_data)
	var dummy: Entity = _make_actor("Dummy", [_main_hand], Vector2i(1, 9))
	entities_node.add_child(dummy)
	dummy.team = Helper.EntityTeam.FOE
	_board.place(dummy, Vector2i(1, 9))

	for actor: Entity in [_ranged_actor, _natural_actor, _throw_actor,
			_magic_actor, _flight_actor]:
		_board.place(actor, _actor_start(actor))

	# Proficient with the bow (set after the actors entered the tree, since
	# _init_values clears skills on ready): unskilled would subtract 1
	# from the authored arrow's 1d6 damage, so a natural 1 dealt no
	# structure damage at all and the arrival assertions below failed
	# about one run in three.
	if arrow_data.category:
		_flight_actor.skills[arrow_data.category] = 0

	_test_ranged_source()
	_test_natural_source()
	_test_throw_source()
	_test_magic_source()
	_test_out_of_range_and_front()
	_test_diagonal_and_adjacent()
	_test_non_weapon_throws(flask_scene, arrow_scene)
	await _test_deferred_arrival()
	_test_aiming()

	Input.action_release(&"right")
	Journal.speaker = null
	_universe.free()


func _actor_start(actor: Entity) -> Vector2i:
	if actor == _ranged_actor:
		return Vector2i(0, 0)
	if actor == _natural_actor:
		return Vector2i(0, 2)
	if actor == _throw_actor:
		return Vector2i(0, 4)
	if actor == _magic_actor:
		return Vector2i(0, 6)
	return Vector2i(0, 16)


func _begin(actor: Entity) -> void:
	_turn_manager.state = TurnManager.State.PLAYER
	_turn_manager.current_actor = actor
	_turn_manager.spent_actions = 0
	_actions.begin_turn(actor)
	_actions.board = _board
	Journal.clear()


## Hits [param cell] with [param fire] (called as [code]fire(actor)[/code])
## until its structure is destroyed, asserting the stage-1 kind tile at
## the first crossing. Returns the hits taken.
func _destroy_by_hits(actor: Entity, cell: Vector2i,
		expected_kind_tile: Vector2i, fire: Callable) -> int:
	var hits: int = 0
	var saw_kind_tile: bool = false
	while _board.get_structure(cell) != null and hits < 60:
		_begin(actor)
		_expect(bool(fire.call(actor)),
				"Each shot/throw/zap should spend its action.")
		hits += 1
		if (_board.get_damage_stage(cell) == 1 and not saw_kind_tile
				and _board.get_structure(cell) != null):
			saw_kind_tile = true
			_expect(_board.resolve_structure_tile(cell).get("atlas_coords")
					== expected_kind_tile,
					"Stage 1 should show the latest kind's tile.")
	_expect(saw_kind_tile,
			"Repeated hits should cross into stage 1 before destruction.")
	_expect(_board.get_structure(cell) == null
			and _board.get_ground(cell) == _floor_data,
			"The structure should be destroyed revealing its ground.")
	_expect(_clay_brick_quantity(cell) == 2,
			"Destruction should drop the authored fixed stack of 2.")
	return hits


func _test_ranged_source() -> void:
	_board.place(_ranged_actor, Vector2i(0, 0))
	_begin(_ranged_actor)
	_expect(_actions.fire_ranged(_ranged_actor, Vector2i.RIGHT),
			"The ranged shot should spend its action.")
	_expect(_board.get_terrain_damage(RANGED_CELL) == 1,
			"One pierce shot (raw 2, clay-like 50%% resist) should deal 1.")
	var remaining: int = _destroy_by_hits(_ranged_actor, RANGED_CELL,
			Vector2i(8, 8), Callable(self, "_fire_ranged_once"))
	_expect(remaining + 1 == 12,
			"Pierce shots dealing 1 should need 12 hits for 12 HP.")


func _fire_ranged_once(actor: Entity) -> bool:
	return _actions.fire_ranged(actor, Vector2i.RIGHT)


func _test_natural_source() -> void:
	_board.place(_natural_actor, Vector2i(0, 2))
	var hits: int = _destroy_by_hits(_natural_actor, NATURAL_CELL,
			Vector2i(9, 9), Callable(self, "_fire_natural_once"))
	_expect(hits == 2,
			"Natural shots (raw 3, slash weakness) should deal 6 each.")


func _fire_natural_once(actor: Entity) -> bool:
	return _actions.fire_natural_ranged(actor, Vector2i.RIGHT)


func _test_throw_source() -> void:
	_board.place(_throw_actor, Vector2i(0, 4))
	var hits: int = _destroy_by_hits(_throw_actor, THROW_CELL,
			Vector2i(9, 9), Callable(self, "_throw_dagger_once"))
	_expect(hits == 3,
			"Thrown daggers (raw 2, slash weakness) should deal 4 each.")


func _make_dagger() -> Item:
	var dagger: Item = _clay_brick_scene.instantiate() as Item
	dagger.data = _synth_dagger_data
	return dagger


func _throw_dagger_once(actor: Entity) -> bool:
	var dagger: Item = _make_dagger()
	actor.inventory.append(dagger)
	return _actions.throw_item(actor, dagger, THROW_CELL)


func _test_magic_source() -> void:
	_board.place(_magic_actor, Vector2i(0, 6))
	var hits: int = _destroy_by_hits(_magic_actor, MAGIC_CELL,
			Vector2i(9, 9), Callable(self, "_zap_once"))
	_expect(hits == 2,
			"Magic zaps (roll 3, slash weakness) should deal 6 each.")


func _zap_once(actor: Entity) -> bool:
	return _actions.zap_wand(actor, _wand, Vector2i.RIGHT)


func _test_out_of_range_and_front() -> void:
	_board.place(_ranged_actor, Vector2i(0, 8))
	_begin(_ranged_actor)
	_expect(_actions.fire_ranged(_ranged_actor, Vector2i.RIGHT)
			and _actions.has_acted()
			and _board.get_terrain_damage(FAR_BRICK_CELL) == 0,
			"A shot out of range should spend its action and not reach "
			+ "the far wall.")

	_board.place(_ranged_actor, Vector2i(0, 9))
	_begin(_ranged_actor)
	_actions.fire_ranged(_ranged_actor, Vector2i.RIGHT)
	_expect(_board.get_terrain_damage(FRONT_BRICK_CELL) == 0,
			"A shot stopped by the entity in front should not damage "
			+ "the wall behind it.")


func _test_diagonal_and_adjacent() -> void:
	_board.place(_ranged_actor, Vector2i(1, 11))
	var arrows_before: int = _arrow_total()
	_begin(_ranged_actor)
	_expect(not _actions.fire_ranged(_ranged_actor, Vector2i(1, 1))
			and not _actions.has_acted()
			and _arrow_total() == arrows_before
			and _board.get_terrain_damage(DIAGONAL_BRICK_CELL) == 0,
			"A diagonal shot past a solid corner should refuse for free "
			+ "and spend no ammo.")

	_board.place(_ranged_actor, Vector2i(1, 13))
	_begin(_ranged_actor)
	_expect(_actions.fire_ranged(_ranged_actor, Vector2i.RIGHT)
			and _board.get_terrain_damage(ADJACENT_BRICK_CELL) > 0,
			"An adjacent shot should damage the adjacent wall.")


func _test_non_weapon_throws(flask_scene: PackedScene,
		arrow_scene: PackedScene) -> void:
	_board.place(_throw_actor, Vector2i(0, 14))
	var flask: Item = flask_scene.instantiate() as Item
	_throw_actor.inventory.append(flask)
	_begin(_throw_actor)
	_expect(_actions.throw_item(_throw_actor, flask, FLASK_TARGET_CELL)
			and _board.get_terrain_damage(FLASK_TARGET_CELL) == 0,
			"Throwing a flask should do no structure damage.")

	_board.place(_throw_actor, Vector2i(0, 15))
	var arrow: Item = arrow_scene.instantiate() as Item
	_throw_actor.inventory.append(arrow)
	_begin(_throw_actor)
	_expect(_actions.throw_item(_throw_actor, arrow, ARROW_HAND_CELL)
			and _board.get_terrain_damage(ARROW_HAND_CELL) == 0,
			"Throwing an arrow by hand should do no structure damage.")


func _test_deferred_arrival() -> void:
	_actions.universe = _universe
	_universe.current_player_entity = _flight_actor
	_board.place(_flight_actor, Vector2i(0, 16))
	_begin(_flight_actor)
	_expect(_actions.fire_ranged(_flight_actor, Vector2i.RIGHT),
			"The flight shot should spend its action.")
	_expect(_actions.has_pending_impacts()
			and _board.get_terrain_damage(DEFERRED_CELL) == 0,
			"Structure damage should wait for the projectile to arrive.")
	_actions.flush_pending_impacts()
	_expect(not _actions.has_pending_impacts()
			and _board.get_terrain_damage(DEFERRED_CELL) > 0,
			"Structure damage should land when the projectile arrives.")


func _test_aiming() -> void:
	# Ranged aim: the adjacent brick is a valid aim tile and commits.
	_universe.current_player_entity = _flight_actor
	_board.place(_flight_actor, Vector2i(1, 18))
	_begin(_flight_actor)
	_turn_manager.current_actor = _flight_actor
	var aim: AimController = _universe.aim_controller
	aim.start_ranged()
	_expect(aim.is_active() and aim._valid_tiles.has(AIM_BRICK_CELL),
			"Ranged aim should offer the adjacent breakable wall tile.")
	aim.handle_click(AIM_BRICK_CELL)
	_actions.flush_pending_impacts()
	_expect(_board.get_terrain_damage(AIM_BRICK_CELL) > 0,
			"Clicking the adjacent wall in ranged aim should damage it.")
	aim.cancel()

	# Throw aim: short throws land short; the wall tile itself commits
	# and damages.
	_universe.current_player_entity = _throw_actor
	_board.place(_throw_actor, Vector2i(0, 20))
	var short_dagger: Item = _make_dagger()
	_throw_actor.inventory.append(short_dagger)
	_begin(_throw_actor)
	aim.start_throw(_throw_actor, short_dagger, &"inventory")
	_expect(aim.is_active()
			and aim._valid_tiles.has(THROW_AIM_WALL_CELL)
			and aim._valid_tiles.has(Vector2i(2, 20)),
			"Throw aim should offer both the short tile and the wall tile.")
	aim.handle_click(Vector2i(2, 20))
	_actions.flush_pending_impacts()
	_expect(_board.get_terrain_damage(THROW_AIM_WALL_CELL) == 0,
			"A throw aimed short of the wall should not reach it.")
	var wall_dagger: Item = _make_dagger()
	_throw_actor.inventory.append(wall_dagger)
	_begin(_throw_actor)
	aim.start_throw(_throw_actor, wall_dagger, &"inventory")
	aim.handle_click(THROW_AIM_WALL_CELL)
	_actions.flush_pending_impacts()
	_expect(_board.get_terrain_damage(THROW_AIM_WALL_CELL) > 0,
			"A throw aimed at the wall should damage it on arrival.")
	aim.cancel()


func _arrow_total() -> int:
	var total: int = 0
	for item: Item in _ranged_actor.inventory:
		if item.data is WeaponData and (item.data as WeaponData).requires_weapon:
			total += item.quantity
	return total


func _clay_brick_quantity(cell: Vector2i) -> int:
	var total: int = 0
	for element: Base in _board.get_elements_at(cell):
		if (element is Item
				and (element as Item).get_item_data() != null
				and (element as Item).get_item_data().id == &"clay_brick"):
			total += (element as Item).quantity
	return total


func _make_actor(actor_name: String, anatomy: Array[AnatomyData],
		origin: Vector2i, natural_attack: NaturalAttackData = null) -> Entity:
	var race: RaceData = RaceData.new()
	var body: BodyData = BodyData.new()
	body.anatomy = anatomy
	race.body = body
	if natural_attack:
		race.natural_attacks = [natural_attack]
	var abilities: AbilityScores = AbilityScores.new()
	for code: StringName in AbilityScores.CODES:
		abilities.set_score(code, 10)
	var entity_data: EntityData = EntityData.new()
	entity_data.race = race
	entity_data.base_abilities = abilities
	var entity: Entity = Entity.new()
	entity.data = entity_data
	entity.display_name = actor_name
	entity.is_playable = true
	entity.walkable = false
	entity.team = Helper.EntityTeam.FRIEND
	entity.max_hit_points = 50
	entity.hit_points = 50
	var polygon: Polygon2D = Polygon2D.new()
	polygon.polygon = PackedVector2Array([
		Vector2(-8, -8), Vector2(8, -8), Vector2(8, 8), Vector2(-8, 8),
	])
	entity.add_child(polygon)
	return entity


func _make_item(item_data: ItemData) -> Item:
	var item: Item = Item.new()
	item.data = item_data
	return item


func _equip(entity: Entity, part: AnatomyData, item: Item) -> void:
	var slot_items: Array = entity.equipment.get(part, [])
	slot_items.append(item)
	entity.equipment[part] = slot_items
	item.is_equipped = true


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
