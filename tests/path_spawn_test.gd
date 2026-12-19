extends Node

var failures: PackedStringArray = []

var _universe: Universe = null
var _level: Level = null
var _board: Board = null
var _system: VolatileSystem = null
var _floor: TerrainData = null
var _wall: TerrainData = null
var _blaze: VolatileData = null
var _steam: VolatileData = null
var _cold: ResistanceData = null
var _fire: ResistanceData = null
var _paper: MaterialData = null
var _actions: EntityActions = null
var _main_hand: AnatomyData = null
var _player: Entity = null


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_setup_world()
	_test_chance_one_path()
	_test_wand_path_and_burning()
	_test_chance_rate()
	_test_trigger_then_spawn_ordering()
	_test_stack_cap()
	_test_authored_fireball()
	_test_scroll_self_no_path()
	Journal.speaker = null
	_universe.free()
	if failures.is_empty():
		print("Path spawn tests passed.")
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
	_paper = load("res://resources/materials/paper.tres") as MaterialData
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
	_actions.universe = null
	_player = _make_entity(Vector2i.ZERO, true)


func _test_chance_one_path() -> void:
	var effect: MagicEffectData = _make_effect(_fire, 1.0)
	var cells: Array[Vector2i] = [Vector2i(1, 0), Vector2i(2, 0), Vector2i(3, 0)]
	Volatiles.apply_path_triggers(_level, cells, _fire, effect)
	_expect(_blaze_count(Vector2i(1, 0)) == 1
			and _blaze_count(Vector2i(2, 0)) == 1
			and _blaze_count(Vector2i(3, 0)) == 1,
			"Chance 1.0 should spawn on every traversed cell.")
	_expect(_blaze_count(Vector2i.ZERO) == 0,
			"No volatile should spawn on the caster's cell.")


func _test_wand_path_and_burning() -> void:
	var caster: Entity = _make_entity(Vector2i(0, 1), false)
	var wand: Wand = _make_wand(_fire, 1.0, 5)
	_equip(caster, wand)
	var target: Entity = _make_entity(Vector2i(3, 1), false)
	var paper: Item = _make_item(Vector2i(2, 1))
	_board.set_terrain(Vector2i(4, 1), _wall)
	_system.spawn(_level, Vector2i(5, 1), _blaze, 3, 3)
	_begin_action(caster)
	_expect(_actions.zap_wand(caster, wand, Vector2i.RIGHT),
			"A fireball wand zap should succeed.")
	_expect(_blaze_count(Vector2i(1, 1)) == 1
			and _blaze_count(Vector2i(3, 1)) == 1,
			"Chance 1.0 path spawns should land on the impact cell and before.")
	_expect(_blaze_count(Vector2i.ZERO) == 0
			and _blaze_count(Vector2i(0, 1)) == 0,
			"No path spawn should land on the caster's cell.")
	_expect(_blaze_count(Vector2i(5, 1)) == 1,
			"A pre-existing Blaze past the wall should be untouched.")
	_expect(not _board.get_elements_at(Vector2i(2, 1)).has(paper as Base),
			"Paper on a crossed cell should burn when its Blaze appears.")
	_expect(_blaze_count(Vector2i(2, 1)) >= 1,
			"The crossed cell should hold its spawned Blaze.")


func _test_chance_rate() -> void:
	var effect: MagicEffectData = _make_effect(_fire, 0.05)
	var cells: Array[Vector2i] = []
	for x: int in range(0, 100):
		for y: int in range(4, 24):
			var cell: Vector2i = Vector2i(x, y)
			_board.set_terrain(cell, _floor)
			cells.append(cell)
	Dice.seed_rng(20260214)
	Volatiles.apply_path_triggers(_level, cells, _fire, effect)
	var hits: int = 0
	for cell: Vector2i in cells:
		if _blaze_count(cell) > 0:
			hits += 1
	var rate: float = float(hits) / float(cells.size())
	_expect(rate >= 0.025 and rate <= 0.085,
			"Chance 0.05 over %d cells should land near 5%% (got %.3f)."
			% [cells.size(), rate])


func _test_trigger_then_spawn_ordering() -> void:
	var effect: MagicEffectData = _make_effect(_cold, 1.0)
	var cell: Vector2i = Vector2i(6, 2)
	var old: Volatile = _system.spawn(_level, cell, _blaze, 3, 3)
	Volatiles.apply_path_triggers(_level, [cell], _cold, effect)
	var now: Array[Volatile] = _board.get_volatiles_at(cell)
	_expect(now.size() == 1 and now[0] != old,
			"Cold should remove the old Blaze before the spawn roll.")
	var steam_cell: Vector2i = Vector2i(7, 2)
	_system.spawn(_level, steam_cell, _steam, 3, 3)
	Volatiles.apply_path_triggers(_level, [steam_cell], _cold, effect)
	_expect(_steam_count(steam_cell) == 0 and _blaze_count(steam_cell) == 1,
			"Cold over Steam should disperse it, then the spawn should land.")


func _test_stack_cap() -> void:
	var cell: Vector2i = Vector2i(8, 2)
	for _index: int in 3:
		_system.spawn(_level, cell, _blaze, 3, 3)
	var effect: MagicEffectData = _make_effect(_fire, 1.0)
	Volatiles.apply_path_triggers(_level, [cell], _fire, effect)
	_expect(_blaze_count(cell) == 3,
			"A further spawn at the stack cap should be ignored silently.")


func _test_authored_fireball() -> void:
	var spell: SpellData = load(
			"res://resources/spells/evocation/fireball.tres") as SpellData
	_expect(spell != null, "Fireball spell should load.")
	if spell:
		for effect: SpellSkillLevel in spell.effects:
			_expect(effect.validate(spell.damage_type).is_empty(),
					"Fireball level should still validate cleanly.")
			_expect(effect.path_volatiles.size() == 1
					and effect.path_volatiles[0].volatile == _blaze
					and effect.path_volatiles[0].chance == 0.05
					and effect.path_volatiles[0].duration_min == 1
					and effect.path_volatiles[0].duration_max == 3,
					"Every Fireball level should trail Blaze at 5%% for 1-3.")
			_expect(effect.min_roll() == effect.dice
					and effect.max_roll() == effect.dice * effect.sides,
					"Fireball dice should be unchanged by path spawns.")
	var wand_data: WandData = load(
			"res://resources/items/wands/wand_of_fireball.tres") as WandData
	_expect(wand_data != null, "Wand of Fireball should load.")
	if wand_data:
		for effect: MysticEffectData in wand_data.effects:
			_expect(effect.validate().is_empty(),
					"Wand of Fireball effects should validate cleanly.")
			_expect(effect.path_volatiles.size() == 1
					and effect.path_volatiles[0].volatile == _blaze
					and effect.path_volatiles[0].chance == 0.05,
					"Every Wand of Fireball effect should trail Blaze at 5%%.")


func _test_scroll_self_no_path() -> void:
	var caster: Entity = _make_entity(Vector2i(9, 2), false)
	var effect: MysticEffectData = MysticEffectData.new()
	effect.kind = MagicEffectData.Kind.DAMAGE
	effect.target_kind = Helper.SpellTarget.DIRECTION
	effect.dice = 1
	effect.sides = 1
	effect.damage_type = load(
			"res://resources/damages/harm.tres") as DamageData
	effect.damage_element = _fire
	effect.path_volatiles = [_make_spawn(1.0)]
	var scroll: ScrollData = ScrollData.new()
	var source: MagicSource = MagicSource.from_scroll(scroll, effect)
	_actions._resolve_magic_damage(caster, source, Vector2i.ZERO, _board)
	_expect(_blaze_count(Vector2i(9, 2)) == 0,
			"A self-resolved scroll effect has no path and spawns nothing.")


func _make_spawn(chance: float) -> VolatileSpawn:
	var spawn_entry: VolatileSpawn = VolatileSpawn.new()
	spawn_entry.volatile = _blaze
	spawn_entry.chance = chance
	spawn_entry.duration_min = 1
	spawn_entry.duration_max = 3
	return spawn_entry


func _make_effect(element: ResistanceData, chance: float) -> MagicEffectData:
	var effect: MagicEffectData = MagicEffectData.new()
	effect.kind = MagicEffectData.Kind.DAMAGE
	effect.target_kind = Helper.SpellTarget.DIRECTION
	effect.dice = 1
	effect.sides = 1
	effect.damage_type = load(
			"res://resources/damages/harm.tres") as DamageData
	effect.damage_element = element
	effect.path_volatiles = [_make_spawn(chance)]
	return effect


func _make_wand(element: ResistanceData, chance: float,
		range_value: int) -> Wand:
	var effect: MysticEffectData = MysticEffectData.new()
	effect.kind = MagicEffectData.Kind.DAMAGE
	effect.target_kind = Helper.SpellTarget.DIRECTION
	effect.min_range = range_value
	effect.max_range = range_value
	effect.dice = 1
	effect.sides = 1
	effect.damage_type = load(
			"res://resources/damages/harm.tres") as DamageData
	effect.damage_element = element
	effect.path_volatiles = [_make_spawn(chance)]
	var wand_data: WandData = WandData.new()
	wand_data.name = "Test Path Wand"
	wand_data.max_charges = 10
	wand_data.effects = [effect]
	wand_data.projectile_scene = load(
			"res://scenes/projectiles/fire_projectile.tscn") as PackedScene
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


func _make_entity(cell: Vector2i, playable: bool) -> Entity:
	var entity: Entity = Entity.new()
	entity.walkable = false
	entity.is_playable = playable
	var body: BodyData = BodyData.new()
	body.anatomy = [_main_hand]
	var race: RaceData = RaceData.new()
	race.body = body
	var entity_data: EntityData = EntityData.new()
	entity_data.race = race
	entity.data = entity_data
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


func _make_item(cell: Vector2i) -> Item:
	var item: Item = Item.new()
	var item_data: ItemData = ItemData.new()
	item_data.name = "Paper Scrap"
	item_data.material = _paper
	item.data = item_data
	_level.add_child(item)
	_board.place(item, cell)
	return item


func _blaze_count(cell: Vector2i) -> int:
	return _count_id(cell, &"blaze")


func _steam_count(cell: Vector2i) -> int:
	return _count_id(cell, &"steam")


func _count_id(cell: Vector2i, data_id: StringName) -> int:
	var count: int = 0
	for volatile: Volatile in _board.get_volatiles_at(cell):
		var data: VolatileData = volatile.get_volatile_data()
		if data and data.id == data_id:
			count += 1
	return count


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
