extends Node

var failures: PackedStringArray = []

var _universe: Universe = null
var _level: Level = null
var _board: Board = null
var _system: VolatileSystem = null
var _fog: FogOfWar = null
var _floor: TerrainData = null
var _wall: TerrainData = null
var _blaze: VolatileData = null
var _steam: VolatileData = null
var _cold: ResistanceData = null
var _fire: ResistanceData = null
var _actions: EntityActions = null
var _main_hand: AnatomyData = null
var _player: Entity = null


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_setup_world()
	_test_transforms()
	_test_path_triggers_without_effect()
	_test_water_flask()
	_test_cold_ray()
	_test_journal_gating()
	Journal.speaker = null
	_universe.free()
	if failures.is_empty():
		print("Volatile interaction tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _setup_world() -> void:
	_floor = load("res://resources/terrain/dungeon_floor.tres") as TerrainData
	_wall = load("res://resources/terrain/wall.tres") as TerrainData
	_blaze = load("res://resources/volatiles/blaze.tres") as VolatileData
	_steam = load("res://resources/volatiles/steam.tres") as VolatileData
	_cold = load("res://resources/resistances/cold.tres") as ResistanceData
	_fire = load("res://resources/resistances/fire.tres") as ResistanceData
	_main_hand = load(
			"res://resources/bodyparts/shared/main_hand.tres") as AnatomyData
	_universe = Universe.new()
	_level = Level.new()
	_universe.add_child(_level)
	_board = Board.new()
	_board.name = "Board"
	_level.add_child(_board)
	_level.board = _board
	for x: int in range(-2, 12):
		for y: int in range(-2, 8):
			_board.set_terrain(Vector2i(x, y), _floor)
	_level.ensure_references()
	_system = VolatileSystem.new()
	_universe.add_child(_system)
	_system.setup(_universe)
	_universe.volatile_system = _system
	_system.connect_board(_board)
	_actions = EntityActions.new()
	_universe.add_child(_actions)
	# No universe on the actions: off-tree test universes have no HUD
	# for after_item_change refreshes (the volatile hooks resolve
	# their universe from the level instead).
	_actions.universe = null
	_player = _make_entity(Vector2i.ZERO, true, 40)


func _test_transforms() -> void:
	# Three stacked Blazes + water -> one Steam of duration 1-3.
	var cell: Vector2i = Vector2i(2, 2)
	for _index: int in 3:
		_system.spawn(_level, cell, _blaze, 3, 3)
	_expect(_blaze_count(cell) == 3, "Setup should stack three Blazes.")
	Dice.seed_rng(4242)
	_expect(_system.trigger(_level, [cell], VolatileTriggers.WATER),
			"Water over Blazes should report a change.")
	_expect(_blaze_count(cell) == 0,
			"Water should remove every matching Blaze.")
	var steams: Array[Volatile] = _steam_at(cell)
	_expect(steams.size() == 1,
			"N Blazes + water should yield exactly one Steam (got %d)."
			% steams.size())
	if steams.size() == 1:
		_expect(steams[0].remaining_turns >= 1
				and steams[0].remaining_turns <= 3,
				"Steam from Blaze should last 1-3 rounds (got %d)."
				% steams[0].remaining_turns)
	# Steam + water does nothing.
	_expect(not _system.trigger(_level, [cell], VolatileTriggers.WATER)
			and _steam_at(cell).size() == 1,
			"Water over Steam should change nothing.")
	# Steam + cold -> removed.
	_expect(_system.trigger(_level, [cell], VolatileTriggers.for_element(_cold))
			and _steam_at(cell).is_empty(),
			"Cold should disperse Steam.")
	# Blaze + cold -> removed, no Steam.
	var cold_cell: Vector2i = Vector2i(3, 2)
	_system.spawn(_level, cold_cell, _blaze, 3, 3)
	_system.trigger(_level, [cold_cell], VolatileTriggers.COLD)
	_expect(_blaze_count(cold_cell) == 0 and _steam_at(cold_cell).is_empty(),
			"Cold should kill a Blaze without steam.")
	# An elementless trigger changes nothing.
	var fire_cell: Vector2i = Vector2i(4, 2)
	_system.spawn(_level, fire_cell, _blaze, 3, 3)
	_expect(not _system.trigger(_level, [fire_cell], VolatileTriggers.for_element(_fire))
			and _blaze_count(fire_cell) == 1,
			"A fire trigger over a Blaze should change nothing.")


## Regression: natural ranged attacks call apply_path_triggers
## without an effect. The empty spawn list must stay typed, and the
## element trigger must still fire with no spawns behind it.
func _test_path_triggers_without_effect() -> void:
	var cell: Vector2i = Vector2i(6, 2)
	_system.spawn(_level, cell, _blaze, 3, 3)
	_system.spawn(_level, cell, _steam, 3, 3)
	Volatiles.apply_path_triggers(_level, [cell], _cold)
	_expect(_blaze_count(cell) == 0 and _steam_at(cell).is_empty(),
			"Cold without an effect should clear Blaze and Steam, "
			+ "spawning nothing.")
	var fire_cell: Vector2i = Vector2i(7, 2)
	_system.spawn(_level, fire_cell, _blaze, 3, 3)
	Volatiles.apply_path_triggers(_level, [fire_cell], _fire)
	_expect(_blaze_count(fire_cell) == 1,
			"Fire without an effect should change nothing and spawn nothing.")


func _test_water_flask() -> void:
	var water: ConsumableData = load(
			"res://resources/items/potions/potion_of_water.tres") as ConsumableData
	_expect(water != null and water.splash_triggers == [&"water"],
			"Potion of Water should splash the water trigger.")
	var other: ConsumableData = load(
			"res://resources/items/potions/potion_of_speed.tres") as ConsumableData
	var cell: Vector2i = Vector2i(2, 4)
	_system.spawn(_level, cell, _blaze, 3, 3)
	# Another liquid: nothing happens.
	_resolve_break(_player, _make_flask(other, 100), null, cell)
	_expect(_blaze_count(cell) == 1 and _steam_at(cell).is_empty(),
			"A broken flask of another liquid should not convert the Blaze.")
	# Empty water flask: nothing happens.
	_resolve_break(_player, _make_flask(water, 0), null, cell)
	_expect(_blaze_count(cell) == 1 and _steam_at(cell).is_empty(),
			"An empty flask should not splash.")
	# Unbroken (weak thrower): nothing happens.
	var weak: Entity = _make_entity(Vector2i(5, 4), false, 9)
	_resolve_break(weak, _make_flask(water, 100), null, cell)
	_expect(_blaze_count(cell) == 1 and _steam_at(cell).is_empty(),
			"An unbroken flask should not splash.")
	# Broken water flask striking an entity standing on the Blaze.
	var victim: Entity = _make_entity(cell, false, 10)
	_resolve_break(_player, _make_flask(water, 100), victim, cell)
	_expect(_blaze_count(cell) == 0 and _steam_at(cell).size() == 1,
			"A water flask hitting an entity on a Blaze should convert it "
			+ "(blaze %d, steam %d, chance %.2f)."
			% [_blaze_count(cell), _steam_at(cell).size(),
					Throwing.flask_break_chance(_player)])


func _test_cold_ray() -> void:
	var caster: Entity = _make_entity(Vector2i(0, 1), false, 10)
	caster.display_name = "Caster"
	var wand: Wand = _make_ray_wand(_cold, Vector2i(0, 1))
	_equip(caster, wand)
	for x: int in range(0, 4):
		_system.spawn(_level, Vector2i(x, 1), _blaze, 3, 3)
	_system.spawn(_level, Vector2i(5, 1), _blaze, 3, 3)
	_system.spawn(_level, Vector2i(2, 1), _steam, 3, 3)
	_board.set_terrain(Vector2i(4, 1), _wall)
	var target: Entity = _make_entity(Vector2i(3, 1), false, 10)
	_begin_action(caster)
	_expect(_actions.zap_wand(caster, wand, Vector2i.RIGHT),
			"A cold zap should succeed.")
	_expect(_blaze_count(Vector2i(0, 1)) == 1,
			"The caster's own cell should keep its Blaze.")
	_expect(_blaze_count(Vector2i(1, 1)) == 0
			and _blaze_count(Vector2i(2, 1)) == 0
			and _steam_at(Vector2i(2, 1)).is_empty(),
			"Cold should clear Blaze and Steam on traversed cells.")
	_expect(_blaze_count(Vector2i(3, 1)) == 0,
			"Cold should clear the impact cell.")
	_expect(_blaze_count(Vector2i(5, 1)) == 1,
			"Cold should not reach past the wall.")
	# A fire ray over Steam changes nothing.
	var steam_cell: Vector2i = Vector2i(6, 4)
	_system.spawn(_level, steam_cell, _steam, 3, 3)
	var fire_wand: Wand = _make_ray_wand(_fire, steam_cell)
	var fire_caster: Entity = _make_entity(Vector2i(5, 4), false, 10)
	_equip(fire_caster, fire_wand)
	_begin_action(fire_caster)
	_expect(_actions.zap_wand(fire_caster, fire_wand, Vector2i.RIGHT),
			"A fire zap should succeed.")
	_expect(_steam_at(steam_cell).size() == 1,
			"A fire ray over Steam should change nothing.")


func _test_journal_gating() -> void:
	_fog = FogOfWar.new()
	_fog.name = "FogOfWar"
	_level.add_child(_fog)
	var fog_full: TileMapLayer = TileMapLayer.new()
	fog_full.name = "FogFull"
	fog_full.tile_set = load("res://resources/tilesets/dungeon_fog.tres") as TileSet
	fog_full.set_cell(Vector2i.ZERO, 0, Vector2i.ZERO)
	_fog.add_child(fog_full)
	_level.fog_of_war = _fog
	_fog.setup(_level)
	_fog.refresh()
	Journal.clear()
	var near_cell: Vector2i = Vector2i(1, 0)
	_system.spawn(_level, near_cell, _blaze, 3, 3)
	_system.trigger(_level, [near_cell], VolatileTriggers.WATER)
	_expect(Journal.entries.has("The flames are put out, hissing into steam."),
			"A visible water conversion should journal (got %s)."
			% str(Journal.entries))
	Journal.clear()
	var far_cell: Vector2i = Vector2i(10, 6)
	_system.spawn(_level, far_cell, _blaze, 3, 3)
	_system.trigger(_level, [far_cell], VolatileTriggers.WATER)
	_expect(Journal.entries.is_empty(),
			"An unseen water conversion should not journal (got %s)."
			% str(Journal.entries))


func _resolve_break(actor: Entity, flask: GlassFlask, hit_target: Entity,
		landing: Vector2i) -> void:
	_actions._resolve_flask_break(actor, flask, _level, hit_target, landing, null)


func _make_flask(liquid: ConsumableData, amount: int) -> GlassFlask:
	var scene: PackedScene = load(
			"res://scenes/items/tools/glass_flask.tscn") as PackedScene
	var flask: GlassFlask = scene.instantiate() as GlassFlask
	_level.add_child(flask)
	if amount > 0:
		flask.set_liquid(liquid)
		flask.liquid_amount = 100
	else:
		flask.data = null
		flask.liquid_amount = 0
	return flask


func _make_ray_wand(element: ResistanceData, _origin: Vector2i) -> Wand:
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
			"res://scenes/projectiles/cold_projectile.tscn") as PackedScene
	var wand: Wand = Wand.new()
	wand.data = wand_data
	wand.charges = 5
	_level.add_child(wand)
	return wand


func _equip(entity: Entity, wand: Wand) -> void:
	var slot_items: Array = entity.equipment.get(_main_hand, [])
	slot_items.append(wand)
	entity.equipment[_main_hand] = slot_items
	wand.is_equipped = true


func _begin_action(actor: Entity) -> void:
	_actions.begin_turn(actor)
	_actions.board = _board


func _make_entity(cell: Vector2i, playable: bool, strength: int) -> Entity:
	var entity: Entity = Entity.new()
	entity.walkable = false
	entity.is_playable = playable
	var body: BodyData = BodyData.new()
	body.anatomy = [_main_hand]
	var race: RaceData = RaceData.new()
	race.body = body
	# Uncapped scores clamp at 30; raise the caps so STR 40 really
	# makes flask breaks certain.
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
	# Off-tree entities never run _ready; sync ability scores (STR
	# drives the flask break chance) explicitly.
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


func _blaze_count(cell: Vector2i) -> int:
	var count: int = 0
	for volatile: Volatile in _board.get_volatiles_at(cell):
		var data: VolatileData = volatile.get_volatile_data()
		if data and data.id == &"blaze":
			count += 1
	return count


func _steam_at(cell: Vector2i) -> Array[Volatile]:
	var result: Array[Volatile] = []
	for volatile: Volatile in _board.get_volatiles_at(cell):
		var data: VolatileData = volatile.get_volatile_data()
		if data and data.id == &"steam":
			result.append(volatile)
	return result


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
