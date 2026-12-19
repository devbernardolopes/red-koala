extends Node

var failures: PackedStringArray = []

var _universe: Universe = null
var _level: Level = null
var _board: Board = null
var _system: VolatileSystem = null
var _fog: FogOfWar = null
var _floor: TerrainData = null
var _wall: TerrainData = null
var _acid: ResistanceData = null


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_setup_world()
	_test_spawn_duration_and_tick()
	_test_stack_and_refresh()
	_test_barrier_and_bounds()
	_test_on_enter_once()
	_test_visibility()
	_test_acid_puddle()
	Journal.speaker = null
	_universe.free()
	if failures.is_empty():
		print("Volatile foundation tests passed.")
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
	_acid = load("res://resources/resistances/acid.tres") as ResistanceData
	_universe = Universe.new()
	_level = Level.new()
	_universe.add_child(_level)
	_board = Board.new()
	_board.name = "Board"
	_level.add_child(_board)
	_level.board = _board
	var ground: TileMapLayer = TileMapLayer.new()
	ground.name = "Ground"
	ground.tile_set = load("res://resources/tilesets/terrain.tres") as TileSet
	for x: int in range(-2, 12):
		for y: int in range(-2, 8):
			ground.set_cell(Vector2i(x, y), 0, Vector2i(1, 0))
			_board.set_terrain(Vector2i(x, y), _floor)
	_level.add_child(ground)
	_fog = FogOfWar.new()
	_fog.name = "FogOfWar"
	_level.add_child(_fog)
	var fog_full: TileMapLayer = TileMapLayer.new()
	fog_full.name = "FogFull"
	fog_full.tile_set = load("res://resources/tilesets/dungeon_fog.tres") as TileSet
	fog_full.set_cell(Vector2i.ZERO, 0, Vector2i.ZERO)
	_fog.add_child(fog_full)
	_level.ensure_references()
	_system = VolatileSystem.new()
	_universe.add_child(_system)
	_system.setup(_universe)
	_universe.volatile_system = _system
	_system.connect_board(_board)
	# The playable party member makes this level active (its volatiles
	# tick) and gives the fog an observer at the origin.
	var player: Entity = _make_entity(Vector2i.ZERO, true)
	_universe.party = [player]
	_universe.active_level = _level
	_universe.current_player_entity = player
	_fog.setup(_level)
	_fog.refresh()


func _test_spawn_duration_and_tick() -> void:
	var data: VolatileData = _make_volatile_data(&"fixed_three",
			VolatileData.StackMode.STACK, 1, false, 3, 3)
	var cell: Vector2i = Vector2i(2, 2)
	var volatile: Volatile = _system.spawn(_level, cell, data)
	_expect(volatile != null and volatile.remaining_turns == 3,
			"Spawn with fixed duration 3 should start at 3 remaining.")
	var victim: Entity = _make_entity(Vector2i(2, 3), false)
	victim.max_hit_points = 50
	victim.hit_points = 50
	# Entering already applied once; reset the counter by healing,
	# then count round applications.
	_board.move_element(victim, cell)
	victim.hit_points = 50
	for round_index: int in 3:
		_system.apply_round_effects(victim)
		_system.tick_round()
	_expect(victim.hit_points == 47,
			"Duration 3 should give exactly 3 round applications (hp %d)."
			% victim.hit_points)
	_expect(_board.get_volatiles_at(cell).is_empty(),
			"Duration 3 volatile should be removed after its 3rd tick.")
	_system.apply_round_effects(victim)
	_expect(victim.hit_points == 47,
			"A removed volatile should not apply again.")

	# Perennial volatiles never expire.
	var forever_data: VolatileData = _make_volatile_data(&"forever",
			VolatileData.StackMode.STACK, 1, true, 1, 1)
	var forever: Volatile = _system.spawn(_level, Vector2i(4, 2), forever_data)
	_expect(forever != null and forever.is_perennial(),
			"Perennial spawn should be perennial.")
	for _tick: int in 20:
		_system.tick_round()
	_expect(is_instance_valid(forever)
			and _board.get_volatiles_at(Vector2i(4, 2)).has(forever),
			"Perennial volatile should survive 20 ticks.")
	_system.remove(forever)

	# A level with no playable entity does not tick.
	var idle_level: Level = Level.new()
	_universe.add_child(idle_level)
	var idle_board: Board = Board.new()
	idle_board.name = "Board"
	idle_level.add_child(idle_board)
	idle_level.board = idle_board
	for x: int in range(-1, 3):
		for y: int in range(-1, 3):
			idle_board.set_terrain(Vector2i(x, y), _floor)
	_system.connect_board(idle_board)
	var idle_volatile: Volatile = _system.spawn(idle_level, Vector2i(1, 1),
			_make_volatile_data(&"idle_two",
					VolatileData.StackMode.STACK, 1, false, 2, 2))
	for _round: int in 5:
		_system.tick_round()
	_expect(idle_volatile != null and idle_volatile.remaining_turns == 2,
			"Volatiles on a level without a playable entity should freeze.")
	_system.remove(idle_volatile)


func _test_stack_and_refresh() -> void:
	var stack_data: VolatileData = _make_volatile_data(&"stack_two",
			VolatileData.StackMode.STACK, 2, false, 5, 5)
	var cell: Vector2i = Vector2i(6, 2)
	var first: Volatile = _system.spawn(_level, cell, stack_data)
	var second: Volatile = _system.spawn(_level, cell, stack_data)
	var refused: Volatile = _system.spawn(_level, cell, stack_data)
	_expect(first != null and second != null and first != second,
			"STACK should add instances up to max_stack.")
	_expect(refused == null and _board.get_volatiles_at(cell).size() == 2,
			"STACK should refuse spawns at max_stack.")
	_system.remove(first)
	_system.remove(second)

	var refresh_data: VolatileData = _make_volatile_data(&"refreshing",
			VolatileData.StackMode.REFRESH, 1, false, 2, 2)
	var refresh_cell: Vector2i = Vector2i(7, 2)
	var original: Volatile = _system.spawn(_level, refresh_cell, refresh_data,
			2, 2)
	var extended: Volatile = _system.spawn(_level, refresh_cell, refresh_data,
			5, 5)
	_expect(original != null and extended == original
			and original.remaining_turns == 5,
			"REFRESH should keep one instance and take the longer duration.")
	var shortened: Volatile = _system.spawn(_level, refresh_cell, refresh_data,
			3, 3)
	_expect(shortened == original and original.remaining_turns == 5,
			"REFRESH should never shorten the remaining duration.")
	_expect(_board.get_volatiles_at(refresh_cell).size() == 1,
			"REFRESH should keep exactly one instance per cell.")
	_system.remove(original)


func _test_barrier_and_bounds() -> void:
	var data: VolatileData = _make_volatile_data(&"barrier_check",
			VolatileData.StackMode.STACK, 1, false, 3, 3)
	_board.set_terrain(Vector2i(8, 2), _wall)
	_expect(_system.spawn(_level, Vector2i(8, 2), data) == null,
			"Spawn on a wall (barrier) cell should be refused.")
	_expect(_system.spawn(_level, Vector2i(100, 100), data) == null,
			"Spawn out of bounds should be refused.")


func _test_on_enter_once() -> void:
	var data: VolatileData = _make_volatile_data(&"enter_once",
			VolatileData.StackMode.STACK, 1, false, 5, 5)
	var victim: Entity = _make_entity(Vector2i(2, 4), false)
	victim.max_hit_points = 50
	victim.hit_points = 50
	# Spawn-under-entity counts as entering, exactly once.
	var under: Volatile = _system.spawn(_level, Vector2i(2, 4), data)
	_expect(under != null and victim.hit_points == 49,
			"Spawning under an entity should apply on-enter once (got %d)."
			% (50 - victim.hit_points))
	# Walking onto a volatile cell applies on-enter exactly once.
	var target: Vector2i = Vector2i(3, 4)
	_system.spawn(_level, target, data)
	_board.move_element(victim, target)
	_expect(victim.hit_points == 48,
			"Moving onto a volatile should apply on-enter once (got %d)."
			% (50 - victim.hit_points))
	# EnvironmentSystem drives the same round effects after terrain.
	var environment: EnvironmentSystem = EnvironmentSystem.new()
	_universe.add_child(environment)
	environment.setup(_universe)
	environment.apply_round(victim)
	_expect(victim.hit_points == 47,
			"EnvironmentSystem.apply_round should apply volatile rounds.")
	environment.free()


func _test_visibility() -> void:
	var data: VolatileData = _make_volatile_data(&"seen_check",
			VolatileData.StackMode.STACK, 3, false, 5, 5)
	var far_cell: Vector2i = Vector2i(10, 6)
	var far: Volatile = _system.spawn(_level, far_cell, data)
	_fog.refresh()
	_expect(far != null and not far.visible,
			"A volatile outside sight should be hidden like ground items.")
	_expect(not _fog.is_tile_visible(far_cell),
			"The far cell itself should not be in sight.")
	var near_cell: Vector2i = Vector2i(1, 0)
	var near: Volatile = _system.spawn(_level, near_cell, data)
	_fog.refresh()
	_expect(near != null and near.visible,
			"A volatile in sight should be shown.")
	near.concealed = true
	_fog.refresh()
	_expect(not near.visible,
			"A concealed volatile should hide even in sight.")
	near.reveal()
	_fog.refresh()
	_expect(near.visible, "A revealed volatile in sight should show again.")
	_system.remove(far)
	_system.remove(near)


func _test_acid_puddle() -> void:
	var data: VolatileData = load(
			"res://resources/volatiles/acid_puddle.tres") as VolatileData
	_expect(data != null, "Acid puddle data should load.")
	if not data:
		return
	_expect(data.validate().is_empty(),
			"Acid puddle data should validate (%s)." % data.validate())
	_expect(data.layer == VolatileData.Layer.GROUND
			and data.stack_mode == VolatileData.StackMode.REFRESH
			and data.duration_min == 3 and data.duration_max == 6,
			"Acid puddle should be GROUND/REFRESH with duration 3-6.")
	var damage: DamageEffect = data.effects[0] as DamageEffect
	_expect(damage != null and damage.damage_type == _acid
			and damage.dice_count == 1 and damage.dice_sides == 4,
			"Acid puddle should deal 1d4 acid on enter and each round.")
	var cell: Vector2i = Vector2i(5, 4)
	var victim: Entity = _make_entity(cell, false)
	victim.max_hit_points = 50
	victim.hit_points = 50
	Dice.seed_rng(4242)
	var volatile: Volatile = _system.spawn(_level, cell, data)
	_expect(volatile != null, "Acid puddle should spawn.")
	var dealt: int = 50 - victim.hit_points
	_expect(dealt >= 1 and dealt <= 4,
			"Acid damage should lie in [1, 4], got %d." % dealt)
	_expect(volatile.is_avoided_by_pathing(victim),
			"A vulnerable mover should avoid the acid puddle.")
	var immune: Entity = _make_entity(Vector2i(6, 4), false)
	immune._resistances[_acid.id] = 100
	_expect(not volatile.is_avoided_by_pathing(immune),
			"A fully acid-immune mover should not avoid the acid puddle.")
	_system.remove(volatile)


func _make_entity(cell: Vector2i, playable: bool) -> Entity:
	var entity: Entity = Entity.new()
	entity.walkable = false
	entity.is_playable = playable
	_level.add_child(entity)
	_board.place(entity, cell)
	return entity


## A volatile with a fixed 1-point acid effect (1d1) so round and
## enter applications are exactly countable.
func _make_volatile_data(data_id: StringName, stack_mode: VolatileData.StackMode,
		max_stack: int, perennial: bool, duration_min: int,
		duration_max: int) -> VolatileData:
	var data: VolatileData = VolatileData.new()
	data.id = data_id
	data.name = String(data_id)
	data.scene = load("res://scenes/volatiles/acid_puddle.tscn") as PackedScene
	data.stack_mode = stack_mode
	data.max_stack = max_stack
	data.perennial = perennial
	data.duration_min = duration_min
	data.duration_max = duration_max
	var damage: DamageEffect = DamageEffect.new()
	damage.source_name = "the acid"
	damage.damage_type = _acid
	damage.dice_count = 1
	damage.dice_sides = 1
	damage.bonus = 0
	var effects: Array[TerrainEffect] = [damage]
	data.effects = effects
	return data


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
