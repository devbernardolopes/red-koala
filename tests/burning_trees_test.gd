extends Node

## Burning structures (phase 5b): a flammable breakable structure
## (a tree) caught by fire-kind damage from any source burns each
## round for dice fire damage, spreads to neighbouring flammable
## structures (never chaining within a round), is doused by water
## and cold triggers — including projectiles and magic stopping at
## its cell — and leaves a normal Blaze on its charred stump when
## fire destroys it, none when anything else does. Non-flammable
## brick never ignites. Expectations derive from the authored
## tree/wood/blaze resources; spread and burn dice are forced
## through the universe's live tuning exports.

var failures: PackedStringArray = []
var _universe: Universe = null
var _level: Level = null
var _board: Board = null
var _system: VolatileSystem = null
var _actions: EntityActions = null
var _ground_layer: TileMapLayer = null
var _underfoot_layer: TileMapLayer = null
var _walls_layer: TileMapLayer = null
var _tile_set: TileSet = null
var _tree_data: TerrainData = null
var _stump_data: TerrainData = null
var _charred_data: TerrainData = null
var _grass_data: TerrainData = null
var _floor_data: TerrainData = null
var _brick_data: TerrainData = null
var _blaze_data: VolatileData = null
var _steam_data: VolatileData = null
var _fire: ResistanceData = null
var _cold: ResistanceData = null
var _main_hand: AnatomyData = null
var _quiver: AnatomyData = null
var _player: Entity = null
var _equipment_items: Array[Item] = []

const SRC_BOARD: Vector2i = Vector2i(2, 0)
const SRC_MELEE: Vector2i = Vector2i(2, 2)
const SRC_MAGIC: Vector2i = Vector2i(4, 4)
const SRC_NATURAL: Vector2i = Vector2i(4, 6)
const SRC_THROWN: Vector2i = Vector2i(4, 8)
const BURN_TREE: Vector2i = Vector2i(2, 10)
const SPREAD_SOURCE: Vector2i = Vector2i(5, 12)
const SPREAD_CHAIN: Vector2i = Vector2i(7, 12)
const GROUND_BLAZE_CELL: Vector2i = Vector2i(1, 14)
const GROUND_SPREAD_TREE: Vector2i = Vector2i(2, 14)
const NO_SPREAD_A: Vector2i = Vector2i(1, 16)
const NO_SPREAD_B: Vector2i = Vector2i(2, 16)
const DOUSE_WATER_TREE: Vector2i = Vector2i(8, 18)
const DOUSE_SHOT_TREE: Vector2i = Vector2i(5, 18)
const DOUSE_FLASK_TREE: Vector2i = Vector2i(2, 20)
const DOUSE_ZAP_TREE: Vector2i = Vector2i(4, 22)
const AFTERMATH_FIRE_TREE: Vector2i = Vector2i(2, 24)
const AFTERMATH_FRESH_TREE: Vector2i = Vector2i(5, 24)
const CHOP_TREE: Vector2i = Vector2i(2, 26)
const PHASING_TREE: Vector2i = Vector2i(5, 26)
const BRICK_CELL: Vector2i = Vector2i(2, 28)
const BRICK_NEIGHBOUR_TREE: Vector2i = Vector2i(2, 27)


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_setup_world()
	_test_ignition_sources()
	_test_burning_and_stages()
	_test_no_spread_at_zero()
	_test_spread_and_no_chaining()
	_test_ground_blaze_spread()
	_test_dousing()
	_test_aftermath_and_chopping()
	_test_phasing_creature()
	_test_brick_never_ignites()
	_test_journal()
	Journal.speaker = null
	_universe.free()
	for item: Item in _equipment_items:
		if is_instance_valid(item):
			item.free()
	if failures.is_empty():
		print("Burning tree tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _load_terrain(filename: String) -> TerrainData:
	return load("res://resources/terrain/" + filename) as TerrainData


func _setup_world() -> void:
	_tile_set = load("res://resources/tilesets/terrain.tres") as TileSet
	_tree_data = _load_terrain("tree.tres")
	_stump_data = _load_terrain("tree_stump.tres")
	_charred_data = _load_terrain("charred_stump.tres")
	_grass_data = _load_terrain("grass.tres")
	_floor_data = _load_terrain("dungeon_floor.tres")
	_brick_data = _load_terrain("brick_wall.tres")
	_blaze_data = load(
			"res://resources/volatiles/blaze.tres") as VolatileData
	_steam_data = load(
			"res://resources/volatiles/steam.tres") as VolatileData
	_fire = load("res://resources/resistances/fire.tres") as ResistanceData
	_cold = load("res://resources/resistances/cold.tres") as ResistanceData
	_main_hand = load(
			"res://resources/bodyparts/shared/main_hand.tres") as AnatomyData
	_quiver = load(
			"res://resources/bodyparts/shared/quiver.tres") as AnatomyData
	_universe = Universe.new()
	# Deterministic burning: fixed 1-point dice (wood doubles fire),
	# spread forced per section through the live exports.
	_universe.fire_burn_dice_count = 1
	_universe.fire_burn_dice_sides = 1
	_universe.fire_spread_chance = 0.0
	_level = Level.new()
	_universe.add_child(_level)
	_board = Board.new()
	_board.name = "Board"
	_level.add_child(_board)
	_level.board = _board
	_ground_layer = _make_layer("Ground")
	_underfoot_layer = _make_layer("Underfoot")
	_walls_layer = _make_layer("Walls")
	for x: int in range(-3, 28):
		for y: int in range(-3, 30):
			_ground_layer.set_cell(Vector2i(x, y),
					_floor_data.tile_source_id, _floor_data.tile_atlas_coords)
	for cell: Vector2i in [
			SRC_BOARD, SRC_MELEE, SRC_MAGIC, SRC_NATURAL, SRC_THROWN,
			BURN_TREE, DOUSE_WATER_TREE, DOUSE_SHOT_TREE, DOUSE_FLASK_TREE,
			DOUSE_ZAP_TREE, AFTERMATH_FIRE_TREE, AFTERMATH_FRESH_TREE,
			CHOP_TREE, PHASING_TREE, NO_SPREAD_A, NO_SPREAD_B,
			GROUND_SPREAD_TREE, BRICK_NEIGHBOUR_TREE]:
		_plant(cell, cell.x % 9)
	for neighbour: Vector2i in Board.NEIGHBOURS:
		_plant(SPREAD_SOURCE + neighbour, neighbour.x + 5)
	_plant(SPREAD_SOURCE, 6)
	_plant(SPREAD_CHAIN, 7)
	_walls_layer.set_cell(BRICK_CELL, _brick_data.tile_source_id,
			_brick_data.tile_atlas_coords)
	_level.ensure_references()
	_system = VolatileSystem.new()
	_universe.add_child(_system)
	_system.setup(_universe)
	_universe.volatile_system = _system
	_system.connect_board(_board)
	_level.setup(_universe)
	_actions = EntityActions.new()
	_universe.add_child(_actions)
	_actions.universe = null
	_actions.board = _board
	_actions.perception = Perception.new(_board)
	_player = _make_entity(Vector2i(-2, 0), true, 40, [_main_hand])


func _make_layer(layer_name: String) -> TileMapLayer:
	var layer: TileMapLayer = TileMapLayer.new()
	layer.name = layer_name
	layer.tile_set = _tile_set
	_level.add_child(layer)
	return layer


func _plant(cell: Vector2i, variant: int) -> void:
	_ground_layer.set_cell(cell, _grass_data.tile_source_id,
			_grass_data.tile_atlas_coords)
	_walls_layer.set_cell(cell, _tree_data.tile_source_id,
			Vector2i(variant, _tree_data.tile_atlas_coords.y))


func _plant_extra(cell: Vector2i, variant: int) -> void:
	_board.set_terrain(cell, _grass_data)
	_board.set_structure_variant_column(cell, variant)
	_board.set_terrain(cell, _tree_data)


func _test_ignition_sources() -> void:
	_expect(_tree_data.material != null and _tree_data.material.flammable
			and _universe.fire_spread_chance == 0.0,
			"Precondition: trees are flammable and spread is forced off.")
	# Central board path.
	_board.damage_terrain_typed(SRC_BOARD, 1, &"fire")
	_expect(_blaze_count(SRC_BOARD) == 1
			and _board.get_structure(SRC_BOARD) == _tree_data
			and _board.get_terrain_damage(SRC_BOARD) > 0
			and _blaze_at(SRC_BOARD).z_index
					== VolatileData.OVERHEAD_Z_INDEX,
			"Board fire damage should ignite the tree, drawn overhead.")
	# Melee: a fire-element sword through break_terrain.
	var melee_actor: Entity = _make_entity(Vector2i(1, 2), false, 10,
			[_main_hand])
	var fire_sword_data: WeaponData = _synth_weapon(_fire)
	_equip_direct(melee_actor, _main_hand, fire_sword_data)
	_begin_action(melee_actor)
	_expect(_actions.break_terrain(melee_actor, SRC_MELEE)
			and _blaze_count(SRC_MELEE) == 1
			and _board.get_structure(SRC_MELEE) == _tree_data,
			"A melee fire strike should ignite the tree.")
	# Magic: a fire ray wand zap stopped by the tree.
	var caster: Entity = _make_entity(Vector2i(1, 4), false, 10, [_main_hand])
	var fire_wand: Wand = _make_ray_wand(_fire)
	_equip_item(caster, _main_hand, fire_wand)
	_begin_action(caster)
	_expect(_actions.zap_wand(caster, fire_wand, Vector2i.RIGHT)
			and _blaze_count(SRC_MAGIC) == 1,
			"A fire zap stopped at the tree should ignite it.")
	# Natural ranged fire.
	var spitter: Entity = _make_entity(Vector2i(1, 6), false, 10, [_main_hand])
	var spit: NaturalAttackData = NaturalAttackData.new()
	spit.ranged = true
	spit.min_range = 3
	spit.max_range = 3
	spit.damage_dice = 1
	spit.damage_sides = 1
	spit.damage_element = _fire
	spit.damage_type = load(
			"res://resources/damages/pierce.tres") as DamageData
	(spitter.data as EntityData).race.natural_attacks = [spit]
	_begin_action(spitter)
	_expect(_actions.fire_natural_ranged(spitter, Vector2i.RIGHT, spit)
			and _blaze_count(SRC_NATURAL) == 1,
			"A natural fire shot stopped at the tree should ignite it.")
	# Thrown fire weapon.
	var thrower: Entity = _make_thrower(Vector2i(1, 8), 10)
	var dagger: Item = Item.new()
	dagger.data = _synth_weapon(_fire)
	_equipment_items.append(dagger)
	thrower.inventory = [dagger]
	_begin_action(thrower)
	_expect(_actions.throw_item(thrower, dagger, SRC_THROWN)
			and _blaze_count(SRC_THROWN) == 1,
			"A thrown fire weapon stopped at the tree should ignite it.")


func _test_burning_and_stages() -> void:
	_universe.fire_spread_chance = 0.0
	_board.damage_terrain_typed(BURN_TREE, 1, &"fire")
	var damage_before: int = _board.get_terrain_damage(BURN_TREE)
	_expect(_blaze_count(BURN_TREE) == 1,
			"Precondition: the burn tree should be alight.")
	for _round: int in range(4):
		_system.tick_round()
	var gained: int = _board.get_terrain_damage(BURN_TREE) - damage_before
	_expect(gained == 8
			and _board.get_damage_stage(BURN_TREE) == 1
			and _blaze_count(BURN_TREE) == 1,
			"Four rounds should deal 2 fire each (wood doubles 1d1), "
			+ "reach stage 1 and never count the flames down (%d)."
			% gained)
	var stage: TerrainDamageStage = _tree_data.damage_stages[0]
	_expect(_board.resolve_structure_tile(BURN_TREE).get("atlas_coords")
					== Vector2i(BURN_TREE.x % 9,
							stage.kind_tiles[&"fire"].y)
			and _painted_coords(_walls_layer, BURN_TREE)
					== Vector2i(BURN_TREE.x % 9,
							stage.kind_tiles[&"fire"].y),
			"The burning tree should show its scorched stage-1 tile "
			+ "in its painted variant column.")


func _test_no_spread_at_zero() -> void:
	_board.damage_terrain_typed(NO_SPREAD_A, 1, &"fire")
	for _round: int in range(3):
		_system.tick_round()
	_expect(_blaze_count(NO_SPREAD_A) == 1
			and _blaze_count(NO_SPREAD_B) == 0,
			"With spread chance 0 a neighbour should never ignite.")


func _test_spread_and_no_chaining() -> void:
	_universe.fire_spread_chance = 1.0
	_board.damage_terrain_typed(SPREAD_SOURCE, 1, &"fire")
	_system.tick_round()
	var all_lit: bool = true
	for neighbour: Vector2i in Board.NEIGHBOURS:
		if _blaze_count(SPREAD_SOURCE + neighbour) != 1:
			all_lit = false
	_expect(all_lit and _blaze_count(SPREAD_CHAIN) == 0,
			"Spread 1 should ignite all 8 neighbours, not the "
			+ "next cell beyond them, in one round.")
	_expect(_board.get_terrain_damage(SPREAD_SOURCE + Vector2i.RIGHT) == 0,
			"A cell ignited by spread should not burn in the same round.")
	_system.tick_round()
	_expect(_blaze_count(SPREAD_CHAIN) == 1
			and _board.get_terrain_damage(SPREAD_CHAIN) == 0,
			"The chain cell should ignite next round and likewise "
			+ "wait a round to burn.")
	_universe.fire_spread_chance = 0.0


func _test_ground_blaze_spread() -> void:
	_universe.fire_spread_chance = 1.0
	_system.spawn(_level, GROUND_BLAZE_CELL, _blaze_data, 3, 3)
	_system.tick_round()
	_expect(_blaze_count(GROUND_SPREAD_TREE) == 1,
			"A ground Blaze should spread to its flammable neighbour.")
	_universe.fire_spread_chance = 0.0


func _test_dousing() -> void:
	# Water trigger: flames out into steam, burning stops.
	_board.damage_terrain_typed(DOUSE_WATER_TREE, 1, &"fire")
	_expect(_blaze_count(DOUSE_WATER_TREE) == 1,
			"Precondition: the water tree should be alight.")
	_expect(_system.trigger(_level, [DOUSE_WATER_TREE],
					VolatileTriggers.WATER)
			and _blaze_count(DOUSE_WATER_TREE) == 0
			and _steam_count(DOUSE_WATER_TREE) == 1,
			"Water should douse the tree into steam on its cell.")
	var damage_now: int = _board.get_terrain_damage(DOUSE_WATER_TREE)
	_system.tick_round()
	_expect(_board.get_terrain_damage(DOUSE_WATER_TREE) == damage_now,
			"A doused tree should not keep burning.")
	# Cold item shot stopping at the tree douses it (and damages it).
	_board.damage_terrain_typed(DOUSE_SHOT_TREE, 1, &"fire")
	var archer: Entity = _make_entity(Vector2i(1, 18), false, 10,
			[_main_hand, _quiver])
	_arm_archer(archer)
	_begin_action(archer)
	var shot_damage_before: int = _board.get_terrain_damage(DOUSE_SHOT_TREE)
	_expect(_actions.fire_ranged(archer, Vector2i.RIGHT)
			and _blaze_count(DOUSE_SHOT_TREE) == 0
			and _steam_count(DOUSE_SHOT_TREE) == 0
			and _board.get_terrain_damage(DOUSE_SHOT_TREE)
					== shot_damage_before + 1,
			"A cold shot stopped at the tree should douse it.")
	# Water flask thrown at the tree splashes the blocked cell too.
	_board.damage_terrain_typed(DOUSE_FLASK_TREE, 1, &"fire")
	var thrower: Entity = _make_thrower(Vector2i(1, 20), 40)
	var flask: GlassFlask = _make_flask()
	thrower.inventory = [flask]
	_begin_action(thrower)
	_expect(_actions.throw_item(thrower, flask, DOUSE_FLASK_TREE)
			and _blaze_count(DOUSE_FLASK_TREE) == 0
			and _steam_count(DOUSE_FLASK_TREE) == 1,
			"A water flask breaking at the tree should douse it "
			+ "into steam.")
	# Cold magic ray stopped at the tree douses it.
	_board.damage_terrain_typed(DOUSE_ZAP_TREE, 1, &"fire")
	var caster: Entity = _make_entity(Vector2i(1, 22), false, 10, [_main_hand])
	var cold_wand: Wand = _make_ray_wand(_cold)
	_equip_item(caster, _main_hand, cold_wand)
	_begin_action(caster)
	_expect(_actions.zap_wand(caster, cold_wand, Vector2i.RIGHT)
			and _blaze_count(DOUSE_ZAP_TREE) == 0
			and _steam_count(DOUSE_ZAP_TREE) == 0,
			"A cold zap stopped at the tree should douse it.")


func _test_aftermath_and_chopping() -> void:
	# Burned down by fire ticks: huge burn dice collapse it at once.
	_board.damage_terrain_typed(AFTERMATH_FIRE_TREE, 1, &"fire")
	_universe.fire_burn_dice_count = 20
	_system.tick_round()
	_universe.fire_burn_dice_count = 1
	_expect(_board.get_structure(AFTERMATH_FIRE_TREE) == _charred_data
			and _blaze_count(AFTERMATH_FIRE_TREE) == 1
			and _blaze_at(AFTERMATH_FIRE_TREE).z_index
					== VolatileData.GROUND_Z_INDEX,
			"A tree burned down by fire should leave a normal "
			+ "ground Blaze on its charred stump.")
	var remaining: int = _blaze_at(AFTERMATH_FIRE_TREE).remaining_turns
	_expect(remaining >= 1 and remaining <= 3,
			"The aftermath Blaze should roll the usual 1-3 rounds.")
	for _round: int in range(3):
		_system.tick_round()
	_expect(_blaze_count(AFTERMATH_FIRE_TREE) == 0,
			"The aftermath Blaze should count down and expire.")
	# One-hit fire kill of a never-burning tree leaves one too.
	_board.damage_terrain_typed(AFTERMATH_FRESH_TREE, 100, &"fire")
	_expect(_board.get_structure(AFTERMATH_FRESH_TREE) == _charred_data
			and _blaze_count(AFTERMATH_FRESH_TREE) == 1,
			"A tree destroyed by fire at once should leave a Blaze "
			+ "on its charred stump.")
	# Chopping a burning tree removes the flames with it.
	_board.damage_terrain_typed(CHOP_TREE, 1, &"fire")
	_expect(_blaze_count(CHOP_TREE) == 1,
			"Precondition: the chop tree should be alight.")
	var chopper: Entity = _make_entity(Vector2i(1, 26), false, 10, [_main_hand])
	var chop_data: WeaponData = _synth_weapon(null)
	chop_data.damage_bonus = 100
	_equip_direct(chopper, _main_hand, chop_data)
	_begin_action(chopper)
	_expect(_actions.break_terrain(chopper, CHOP_TREE)
			and _board.get_structure(CHOP_TREE) == _stump_data
			and _blaze_count(CHOP_TREE) == 0,
			"Chopping a burning tree down should leave a plain "
			+ "stump with no flames.")


func _test_phasing_creature() -> void:
	var victim: Entity = _make_entity(PHASING_TREE, false, 10, [_main_hand])
	victim.is_phasing = true
	var neighbour: Entity = _make_entity(PHASING_TREE + Vector2i.RIGHT,
			false, 10, [_main_hand])
	_board.damage_terrain_typed(PHASING_TREE, 1, &"fire")
	_expect(_blaze_count(PHASING_TREE) == 1
			and victim.hit_points < 50
			and neighbour.hit_points == 50,
			"Only the entity inside the burning cell should take "
			+ "the flames, not its neighbour.")
	var hp_now: int = victim.hit_points
	_system.apply_round_effects(victim)
	_expect(victim.hit_points < hp_now,
			"The phasing entity should keep taking Blaze damage "
			+ "each round it stays inside.")


func _test_brick_never_ignites() -> void:
	_board.damage_terrain_typed(BRICK_CELL, 10, &"fire")
	_expect(_blaze_count(BRICK_CELL) == 0
			and _system.spawn(_level, BRICK_CELL, _blaze_data) == null
			and _system.spawn(_level, BRICK_CELL, _steam_data) == null,
			"A brick wall should never ignite or hold fire volatiles.")
	_universe.fire_spread_chance = 1.0
	_board.damage_terrain_typed(BRICK_NEIGHBOUR_TREE, 1, &"fire")
	_system.tick_round()
	_universe.fire_spread_chance = 0.0
	_expect(_blaze_count(BRICK_NEIGHBOUR_TREE) == 1
			and _blaze_count(BRICK_CELL) == 0,
			"Fire should not spread onto the neighbouring brick wall.")


func _test_journal() -> void:
	var fog: FogOfWar = FogOfWar.new()
	fog.name = "FogOfWar"
	_level.add_child(fog)
	var fog_full: TileMapLayer = TileMapLayer.new()
	fog_full.name = "FogFull"
	fog_full.tile_set = load(
			"res://resources/tilesets/dungeon_fog.tres") as TileSet
	fog_full.set_cell(Vector2i.ZERO, 0, Vector2i.ZERO)
	fog.add_child(fog_full)
	_level.fog_of_war = fog
	fog.setup(_level)
	fog.refresh()
	var visible_tree: Vector2i = Vector2i(-1, 1)
	_plant_extra(visible_tree, 0)
	Journal.clear()
	_board.damage_terrain_typed(visible_tree, 1, &"fire")
	_expect(_journal_has("Tree catches fire."),
			"A visible ignition should journal (got %s)."
			% str(Journal.entries))
	var far_tree: Vector2i = Vector2i(24, 24)
	_plant_extra(far_tree, 0)
	Journal.clear()
	_board.damage_terrain_typed(far_tree, 1, &"fire")
	_expect(_blaze_count(far_tree) == 1 and Journal.entries.is_empty(),
			"An unseen ignition should journal nothing (got %s)."
			% str(Journal.entries))
	# Burns down, visible.
	var doomed: Vector2i = Vector2i(-1, 2)
	_plant_extra(doomed, 1)
	_board.damage_terrain_typed(doomed, 1, &"fire")
	Journal.clear()
	_universe.fire_burn_dice_count = 20
	_system.tick_round()
	_universe.fire_burn_dice_count = 1
	_expect(_board.get_structure(doomed) == _charred_data
			and _journal_has("Tree burns down."),
			"A visible tree burning down should journal (got %s)."
			% str(Journal.entries))
	# Put out, visible.
	Journal.clear()
	_system.trigger(_level, [visible_tree], VolatileTriggers.WATER)
	_expect(Journal.entries.has(
					"The flames are put out, hissing into steam."),
			"Putting out a visible tree should journal (got %s)."
			% str(Journal.entries))


func _synth_weapon(element: ResistanceData) -> WeaponData:
	var data: WeaponData = WeaponData.new()
	data.damage_dice = 1
	data.damage_sides = 1
	data.damage_bonus = 0
	data.damage_element = element
	data.damage_type = load(
			"res://resources/damages/slash.tres") as DamageData
	data.requires_weapon = false
	return data


func _make_ray_wand(element: ResistanceData) -> Wand:
	var effect: MysticEffectData = MysticEffectData.new()
	effect.kind = MagicEffectData.Kind.DAMAGE
	effect.target_kind = Helper.SpellTarget.DIRECTION
	effect.min_range = 5
	effect.max_range = 5
	effect.dice = 1
	effect.sides = 1
	effect.damage_type = load(
			"res://resources/damages/harm.tres") as DamageData
	effect.damage_element = element
	var wand_data: WandData = WandData.new()
	wand_data.name = "Test Ray Wand"
	wand_data.max_charges = 10
	wand_data.effects = [effect]
	wand_data.projectile_scene = load(
			"res://scenes/projectiles/fire_projectile.tscn") as PackedScene
	var wand: Wand = Wand.new()
	wand.data = wand_data
	wand.charges = 5
	_level.add_child(wand)
	return wand


func _equip_item(entity: Entity, part: AnatomyData, item: Item) -> void:
	var slot_items: Array = entity.equipment.get(part, [])
	slot_items.append(item)
	entity.equipment[part] = slot_items
	item.is_equipped = true


func _arm_archer(archer: Entity) -> void:
	var arrow_data: WeaponData = WeaponData.new()
	arrow_data.damage_dice = 1
	arrow_data.damage_sides = 1
	arrow_data.damage_bonus = 0
	arrow_data.damage_type = load(
			"res://resources/damages/pierce.tres") as DamageData
	arrow_data.damage_element = _cold
	arrow_data.ranged = true
	arrow_data.requires_weapon = true
	var bow_data: WeaponData = WeaponData.new()
	bow_data.damage_dice = 1
	bow_data.damage_sides = 1
	bow_data.projectiles = [arrow_data] as Array[WeaponData]
	bow_data.ranged = true
	bow_data.requires_all_slots = true
	bow_data.requires_weapon = false
	_equip_direct(archer, _main_hand, bow_data)
	var arrows: Item = Item.new()
	arrows.data = arrow_data
	arrows.quantity = 10
	_equipment_items.append(arrows)
	archer.inventory = [arrows]
	var quiver_items: Array = archer.equipment.get(_quiver, [])
	quiver_items.append(arrows)
	archer.equipment[_quiver] = quiver_items
	arrows.is_equipped = true


func _make_thrower(cell: Vector2i, strength: int) -> Entity:
	var throw_part: AnatomyData = AnatomyData.new()
	throw_part.id = &"test_throw_part"
	throw_part.can_throw_items = true
	return _make_entity(cell, false, strength, [_main_hand, throw_part])


func _make_flask() -> GlassFlask:
	var scene: PackedScene = load(
			"res://scenes/items/tools/glass_flask.tscn") as PackedScene
	var flask: GlassFlask = scene.instantiate() as GlassFlask
	var water: ConsumableData = load(
			"res://resources/items/potions/potion_of_water.tres") \
			as ConsumableData
	flask.set_liquid(water)
	flask.liquid_amount = 100
	return flask


func _equip_direct(entity: Entity, part: AnatomyData,
		item_data: ItemData) -> Item:
	var item: Item = Item.new()
	item.data = item_data
	_equipment_items.append(item)
	var slot_items: Array = entity.equipment.get(part, [])
	slot_items.append(item)
	entity.equipment[part] = slot_items
	item.is_equipped = true
	return item


func _begin_action(actor: Entity) -> void:
	_actions.begin_turn(actor)
	_actions.board = _board


func _make_entity(cell: Vector2i, playable: bool, strength: int,
		anatomy: Array[AnatomyData]) -> Entity:
	var entity: Entity = Entity.new()
	entity.walkable = false
	entity.is_playable = playable
	var body: BodyData = BodyData.new()
	body.anatomy = anatomy
	var race: RaceData = RaceData.new()
	race.body = body
	race.ability_caps = AbilityScores.new()
	for code: StringName in AbilityScores.CODES:
		race.ability_caps.set_score(code, 50)
	var abilities: AbilityScores = AbilityScores.new()
	for code: StringName in AbilityScores.CODES:
		abilities.set_score(code, 10)
	abilities.set_score(&"STR", strength)
	var entity_data: EntityData = EntityData.new()
	entity_data.race = race
	entity_data.base_abilities = abilities
	entity.data = entity_data
	entity._update_abilities()
	entity.max_hit_points = 50
	entity.hit_points = 50
	_level.add_child(entity)
	_board.place(entity, cell)
	if playable:
		_player = entity
		_universe.party = [entity]
		_universe.active_level = _level
		_universe.current_player_entity = entity
		Journal.speaker = entity
	return entity


func _blaze_at(cell: Vector2i) -> Volatile:
	for volatile: Volatile in _board.get_volatiles_at(cell):
		var data: VolatileData = volatile.get_volatile_data()
		if data and data.id == &"blaze":
			return volatile
	return null


func _blaze_count(cell: Vector2i) -> int:
	var count: int = 0
	for volatile: Volatile in _board.get_volatiles_at(cell):
		var data: VolatileData = volatile.get_volatile_data()
		if data and data.id == &"blaze":
			count += 1
	return count


func _steam_count(cell: Vector2i) -> int:
	var count: int = 0
	for volatile: Volatile in _board.get_volatiles_at(cell):
		var data: VolatileData = volatile.get_volatile_data()
		if data and data.id == &"steam":
			count += 1
	return count


func _painted_coords(layer: TileMapLayer, cell: Vector2i) -> Vector2i:
	return layer.get_cell_atlas_coords(cell)


func _journal_has(fragment: String) -> bool:
	for entry: String in Journal.entries:
		if entry.contains(fragment):
			return true
	return false


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
