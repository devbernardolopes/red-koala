extends Node

## EntitySpawner tests: BFS spawn tiles (layers, corridor, corner cutting,
## radius, barriers, hazards and pads) and runtime registration of spawned
## entities with the board and the turn manager.

var failures: PackedStringArray = []

var _floor_terrain: TerrainData = null
var _wall_terrain: TerrainData = null
var _lava_terrain: TerrainData = null
var _melee_tree: BehaviorTree = null
var _louse_scene: PackedScene = null
var _baby_dragon_scene: PackedScene = null
var _adult_dragon_scene: PackedScene = null
var _pad_scene: PackedScene = null
var _crate_scene: PackedScene = null
var _door_scene: PackedScene = null

var _level: Level = null
var _board: Board = null
var _entities_node: Node2D = null
var _actions: EntityActions = null
var _universe: Universe = null
var _turn_manager: TurnManager = null


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_floor_terrain = load(
			"res://resources/terrain/dungeon_floor.tres") as TerrainData
	_wall_terrain = load("res://resources/terrain/wall.tres") as TerrainData
	_lava_terrain = load("res://resources/terrain/lava.tres") as TerrainData
	_melee_tree = load("res://ai/brains/melee_chaser.tres") as BehaviorTree
	_louse_scene = load(
			"res://scenes/entities/insects/giant_louse.tscn") as PackedScene
	_baby_dragon_scene = load(
			"res://scenes/entities/dragons/baby_red_dragon.tscn") as PackedScene
	_adult_dragon_scene = load(
			"res://scenes/entities/dragons/adult_red_dragon.tscn") as PackedScene
	_pad_scene = load(
			"res://scenes/decals/teleport_pad.tscn") as PackedScene
	_crate_scene = load("res://scenes/blocks/crate.tscn") as PackedScene
	_door_scene = load("res://scenes/door.tscn") as PackedScene
	_expect(_floor_terrain != null and _wall_terrain != null
			and _lava_terrain != null and _melee_tree != null
			and _louse_scene != null and _baby_dragon_scene != null
			and _adult_dragon_scene != null and _pad_scene != null
			and _crate_scene != null and _door_scene != null,
			"Terrains, brains and scenes should load for the spawner tests.")
	if (_floor_terrain and _wall_terrain and _lava_terrain and _melee_tree
			and _louse_scene and _baby_dragon_scene and _adult_dragon_scene
			and _pad_scene and _crate_scene and _door_scene):
		_test_open_room_tiles()
		_test_no_corner_cutting()
		_test_corridor_beyond_blockers()
		_test_enclosed_spawns_nothing()
		_test_radius_cap()
		_test_hazard_and_pad_tiles()
		_test_barriers_block_expansion()
		_test_spawn_group_registers()
		_test_spawn_entity_guards_and_overrides()
	_report_and_finish()


func _test_open_room_tiles() -> void:
	_setup_world()
	_fill_floor(Rect2i(-4, -4, 9, 9))
	var hero: Entity = _place_entity("Hero", Vector2i.ZERO, true)
	_observe_from(hero)

	var three: Array[Vector2i] = EntitySpawner.find_spawn_tiles(
			_board, Vector2i.ZERO, 10, 3)
	_expect(three.size() == 3, "An open room should yield the requested count.")
	_expect(_all_at_chebyshev(three, Vector2i.ZERO, 1),
			"The nearest tiles in an open room should all be one step away.")
	_expect(_unique_count(three) == three.size(),
			"Spawn tiles should be distinct.")

	var eight: Array[Vector2i] = EntitySpawner.find_spawn_tiles(
			_board, Vector2i.ZERO, 10, 8)
	_expect(eight.size() == 8 and _all_at_chebyshev(eight, Vector2i.ZERO, 1),
			"The eight nearest open-room tiles should fill the first layer.")

	var capped: Array[Vector2i] = EntitySpawner.find_spawn_tiles(
			_board, Vector2i.ZERO, 1, 100)
	_expect(capped.size() == 8,
			"A radius of one should cap the open room at its eight neighbours.")

	var none: Array[Vector2i] = EntitySpawner.find_spawn_tiles(
			_board, Vector2i.ZERO, 0, 10)
	_expect(none.is_empty(),
			"A radius of zero should leave only the occupied origin tile.")
	_teardown_world()


func _test_no_corner_cutting() -> void:
	_setup_world()
	_fill_floor(Rect2i(-2, -2, 5, 5))
	_board.set_terrain(Vector2i(1, 0), _wall_terrain)
	_board.set_terrain(Vector2i(0, 1), _wall_terrain)
	var hero: Entity = _place_entity("Hero", Vector2i.ZERO, true)
	_observe_from(hero)

	var tiles: Array[Vector2i] = EntitySpawner.find_spawn_tiles(
			_board, Vector2i.ZERO, 1, 100)
	var expected: Array[Vector2i] = [
		Vector2i(-1, -1), Vector2i(-1, 0), Vector2i(0, -1),
	]
	_expect(tiles.size() == expected.size(),
			"Only the three reachable neighbours should be candidates.")
	for tile: Vector2i in expected:
		_expect(tiles.has(tile), "Missing expected neighbour %s." % tile)
	_expect(not tiles.has(Vector2i(1, 1)),
			"The diagonal past two walls should not be reachable.")
	_expect(not tiles.has(Vector2i(-1, 1)) and not tiles.has(Vector2i(1, -1)),
			"Diagonals sharing a wall orthogonal should not be reachable.")
	_teardown_world()


func _test_corridor_beyond_blockers() -> void:
	_setup_world()
	_fill_corridor()
	var hero: Entity = _place_entity("Hero", Vector2i.ZERO, true)
	_observe_from(hero)
	_place_entity("Blocker", Vector2i(0, 1), false)
	_place_entity("Blocker", Vector2i(0, -1), false)

	var tiles: Array[Vector2i] = EntitySpawner.find_spawn_tiles(
			_board, Vector2i.ZERO, 10, 4)
	var expected: Array[Vector2i] = [
		Vector2i(0, 2), Vector2i(0, -2), Vector2i(0, 3), Vector2i(0, -3),
	]
	_expect(tiles.size() == 4,
			"The corridor should yield four spawn tiles past the blockers.")
	for tile: Vector2i in expected:
		_expect(tiles.has(tile), "Missing expected corridor tile %s." % tile)
	_teardown_world()


func _test_enclosed_spawns_nothing() -> void:
	_setup_world()
	for x: int in range(-1, 2):
		for y: int in range(-1, 2):
			_board.set_terrain(Vector2i(x, y), _wall_terrain)
	_board.set_terrain(Vector2i.ZERO, _floor_terrain)
	var hero: Entity = _place_entity("Hero", Vector2i.ZERO, true)
	_observe_from(hero)

	_expect(EntitySpawner.find_spawn_tiles(
			_board, Vector2i.ZERO, 10, 5).is_empty(),
			"A fully enclosed one-tile room should have no spawn tiles.")
	_expect(EntitySpawner.spawn_group(hero, _make_spec(2, _louse_scene)).is_empty(),
			"Spawning into an enclosed room should produce nothing.")
	var empty_spec: SpawnSpec = SpawnSpec.new()
	_expect(EntitySpawner.spawn_group(hero, empty_spec).is_empty(),
			"A spec without entries should spawn nothing.")
	_teardown_world()


func _test_radius_cap() -> void:
	_setup_world()
	_fill_floor(Rect2i(-5, -5, 11, 11))
	var hero: Entity = _place_entity("Hero", Vector2i.ZERO, true)
	_observe_from(hero)

	var tiles: Array[Vector2i] = EntitySpawner.find_spawn_tiles(
			_board, Vector2i.ZERO, 2, 100)
	_expect(tiles.size() == 24,
			"A radius of two should cap an open room at 24 tiles.")
	var within: bool = true
	var reaches_edge: bool = false
	for tile: Vector2i in tiles:
		var distance: int = _chebyshev(tile, Vector2i.ZERO)
		within = within and distance <= 2
		reaches_edge = reaches_edge or distance == 2
	_expect(within, "No spawn tile may lie outside the Chebyshev radius.")
	_expect(reaches_edge, "The radius edge layer should still be reachable.")
	_teardown_world()


func _test_hazard_and_pad_tiles() -> void:
	_setup_world()
	_fill_floor(Rect2i(-2, -2, 5, 5))
	_board.set_terrain(Vector2i(1, 0), _lava_terrain)
	var pad: Base = _pad_scene.instantiate() as Base
	_level.add_child(pad)
	_board.place(pad, Vector2i(-1, 0))
	var hero: Entity = _place_entity("Hero", Vector2i.ZERO, true)
	_observe_from(hero)

	var tiles: Array[Vector2i] = EntitySpawner.find_spawn_tiles(
			_board, Vector2i.ZERO, 1, 8)
	_expect(tiles.size() == 8,
			"Hazard and pad tiles should count among the room's neighbours.")
	_expect(tiles.has(Vector2i(1, 0)),
			"A lava tile should be a valid spawn candidate.")
	_expect(tiles.has(Vector2i(-1, 0)),
			"A teleport pad tile should be a valid spawn candidate.")
	_teardown_world()


func _test_barriers_block_expansion() -> void:
	_setup_world()
	_fill_floor(Rect2i(0, -4, 1, 9))
	var hero: Entity = _place_entity("Hero", Vector2i.ZERO, true)
	_observe_from(hero)
	var crate: Base = _crate_scene.instantiate() as Base
	_level.add_child(crate)
	_board.place(crate, Vector2i(0, 2))

	var tiles: Array[Vector2i] = EntitySpawner.find_spawn_tiles(
			_board, Vector2i.ZERO, 10, 100)
	_expect(tiles.size() == 5,
			"A crate should seal the corridor beyond it.")
	_expect(tiles.has(Vector2i(0, 1)) and not tiles.has(Vector2i(0, 3)),
			"Tiles before the crate should spawn, tiles past it should not.")
	_teardown_world()

	_setup_world()
	_fill_floor(Rect2i(0, -4, 1, 9))
	hero = _place_entity("Hero", Vector2i.ZERO, true)
	_observe_from(hero)
	var door: Base = _door_scene.instantiate() as Base
	_level.add_child(door)
	_board.place(door, Vector2i(0, 2))

	tiles = EntitySpawner.find_spawn_tiles(_board, Vector2i.ZERO, 10, 100)
	_expect(tiles.size() == 5,
			"A closed door should seal the corridor beyond it.")
	_expect(tiles.has(Vector2i(0, 1)) and not tiles.has(Vector2i(0, 3)),
			"Tiles before the door should spawn, tiles past it should not.")
	_teardown_world()


func _test_spawn_group_registers() -> void:
	_setup_world()
	_fill_floor(Rect2i(-4, -4, 9, 9))
	var hero: Entity = _place_entity("Hero", Vector2i.ZERO, true)
	_observe_from(hero)

	var spec: SpawnSpec = _make_spec(3, _louse_scene)
	# An inverted authored range must be sanitized at use: max(1, 3) wins.
	spec.max_count = 1
	spec.override_team = true
	spec.team = Helper.EntityTeam.FRIEND
	var spawned: Array[Entity] = EntitySpawner.spawn_group(hero, spec)
	_expect(spawned.size() == 3,
			"The group should spawn the sanitized minimum count.")
	var origins: Array[Vector2i] = []
	for entity: Entity in spawned:
		_expect(_board.get_entities().has(entity),
				"A spawned entity should be registered with the board.")
		_expect(_turn_manager.actors.has(entity),
				"A spawned entity should join the turn manager's actors.")
		_expect(entity.get_parent() == _entities_node,
				"A spawned entity should live under the entities node.")
		_expect(entity.team == Helper.EntityTeam.FRIEND,
				"The spec's team override should be applied.")
		_expect(entity.energy == 0,
				"A spawned entity should start with no energy.")
		var origin: Vector2i = _board.get_origin(entity)
		origins.append(origin)
		_expect(_chebyshev(origin, Vector2i.ZERO) == 1,
				"Spawned lice should land on the nearest tiles.")
	_expect(_unique_count(origins) == origins.size(),
			"Spawned entities should not share a tile.")
	_teardown_world()


func _test_spawn_entity_guards_and_overrides() -> void:
	_setup_world()
	_fill_floor(Rect2i(-5, -3, 11, 7))
	var hero: Entity = _place_entity("Hero", Vector2i.ZERO, true)
	_observe_from(hero)

	var louse: Entity = EntitySpawner.spawn_entity(
			_level, _louse_scene, Vector2i(2, 0), null)
	_expect(louse != null, "A direct spawn should return the entity.")
	if louse:
		_expect(_board.get_origin(louse) == Vector2i(2, 0),
				"A direct spawn should register at its tile.")
		_expect(louse.position == Board.tile_to_world(Vector2i(2, 0), 1),
				"A direct spawn should sit at the tile's world centre.")
		_expect(_turn_manager.actors.has(louse),
				"A direct spawn should join the turn manager.")

	var entity_count: int = _board.get_entities().size()
	var adult: Entity = EntitySpawner.spawn_entity(
			_level, _adult_dragon_scene, Vector2i(3, 0), null)
	_expect(adult == null,
			"A two-tile scene should be refused by the one-tile spawner.")
	_expect(_board.get_entities().size() == entity_count,
			"A refused scene should leave the board unchanged.")

	var baby: Entity = EntitySpawner.spawn_entity(
			_level, _baby_dragon_scene, Vector2i(-2, 0), null)
	_expect(baby != null and baby.brain != null,
			"The authored baby dragon should spawn with its brain.")
	if baby and baby.brain:
		_expect((baby.brain as BrainComponent).behavior_tree != _melee_tree,
				"Without an override the scene's brain should be kept.")

	var spec: SpawnSpec = _make_spec(1, _baby_dragon_scene)
	spec.behavior_tree = _melee_tree
	var ridden: Entity = EntitySpawner.spawn_entity(
			_level, _baby_dragon_scene, Vector2i(-3, 0), spec)
	_expect(ridden != null and ridden.brain != null,
			"An overridden baby dragon should spawn with its brain.")
	if ridden and ridden.brain:
		_expect((ridden.brain as BrainComponent).behavior_tree == _melee_tree,
				"The spec's behavior tree should override the scene's brain.")
	_teardown_world()


func _setup_world() -> void:
	_level = Level.new()
	_board = Board.new()
	_board.name = "Board"
	_level.add_child(_board)
	_entities_node = Node2D.new()
	_entities_node.name = "Entities"
	_level.add_child(_entities_node)
	add_child(_level)
	_level.ensure_references()
	_actions = EntityActions.new()
	add_child(_actions)
	_actions.board = _board
	_turn_manager = TurnManager.new()
	_turn_manager.perception = Perception.new(_board)
	_actions.perception = _turn_manager.perception
	_universe = Universe.new()
	_universe.turn_manager = _turn_manager
	_universe.active_level = _level
	_turn_manager.universe = _universe
	_turn_manager.actions = _actions
	_actions.universe = _universe


func _teardown_world() -> void:
	Journal.speaker = null
	if is_instance_valid(_actions):
		_actions.free()
	_actions = null
	if is_instance_valid(_universe):
		_universe.free()
	_universe = null
	if is_instance_valid(_turn_manager):
		_turn_manager.free()
	_turn_manager = null
	if is_instance_valid(_level):
		_level.free()
	_level = null
	_board = null
	_entities_node = null


func _observe_from(observer: Entity) -> void:
	_universe.party = [observer]
	_universe.current_player_entity = observer


func _fill_floor(rect: Rect2i) -> void:
	for x: int in range(rect.position.x, rect.end.x):
		for y: int in range(rect.position.y, rect.end.y):
			_board.set_terrain(Vector2i(x, y), _floor_terrain)


func _fill_corridor() -> void:
	for y: int in range(-6, 7):
		_board.set_terrain(Vector2i(0, y), _floor_terrain)


func _place_entity(entity_display_name: String, origin: Vector2i,
		playable: bool) -> Entity:
	var entity: Entity = Entity.new()
	entity.display_name = entity_display_name
	entity.walkable = false
	entity.is_playable = playable
	_entities_node.add_child(entity)
	_board.place(entity, origin)
	return entity


func _chebyshev(a: Vector2i, b: Vector2i) -> int:
	return maxi(absi(a.x - b.x), absi(a.y - b.y))


func _all_at_chebyshev(tiles: Array[Vector2i], origin: Vector2i,
		distance: int) -> bool:
	for tile: Vector2i in tiles:
		if _chebyshev(tile, origin) != distance:
			return false
	return true


func _unique_count(tiles: Array[Vector2i]) -> int:
	var seen: Dictionary[Vector2i, bool] = {}
	for tile: Vector2i in tiles:
		seen[tile] = true
	return seen.size()


func _report_and_finish() -> void:
	if failures.is_empty():
		print("Entity spawner tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _make_spec(count: int, scene: PackedScene) -> SpawnSpec:
	var entry: SpawnEntry = SpawnEntry.new()
	entry.scene = scene
	entry.weight = 1
	var spec: SpawnSpec = SpawnSpec.new()
	spec.entries = [entry]
	spec.min_count = count
	spec.max_count = count
	return spec


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
