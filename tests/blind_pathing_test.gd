extends Node

## Blind click-to-move tests: a blind playable entity can click any tile,
## learns unseen blockers by touch (through both keyboard bumps and click
## paths), and no longer leaves itself remembered as a blocker on tiles it
## stood on. Sighted frontier behaviour is pinned as a regression check.

class PathMoveTestTurnManager:
	extends TurnManager

	var test_board: Board = null

	func on_player_action() -> void:
		# Keep the same player turn open so a multi-step click path can move
		# one tile per _process_path_move call.
		actions.begin_turn(current_actor)
		actions.board = test_board


var failures: PackedStringArray = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_blind_click_reaches_unexplored()
	_test_planning_and_keyboard_learning()
	_test_blind_wall_detour()
	_test_no_stale_self_blocking_open()
	_test_no_stale_self_blocking_corridor()
	_test_enclosed_destination_cancels()
	_test_blind_path_stops_at_unseen_entity()
	_test_sighted_frontier_and_remembered_terrain()
	_test_entities_not_remembered()
	if failures.is_empty():
		print("Blind pathing tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _test_blind_click_reaches_unexplored() -> void:
	var scenario: Dictionary = _make_scenario(
			Rect2i(-2, -2, 10, 5), Vector2i.ZERO, true)
	var universe: Universe = scenario["universe"] as Universe
	var board: Board = scenario["board"] as Board
	var fog: FogOfWar = scenario["fog"] as FogOfWar
	var actor: Entity = scenario["actor"] as Entity
	var destination: Vector2i = Vector2i(6, 0)

	_expect(
			not fog.is_tile_explored(destination),
			"Precondition: the blind destination should be unexplored.")
	var options: PathOptions = universe._path_options_for(actor)
	_expect(
			options.memory_only,
			"Blind path options should be memory-only.")
	_expect(
			options.known_tiles.is_empty(),
			"Blind path options should leave known_tiles empty (unrestricted).")
	_expect(
			universe._find_known_path(actor, destination).back() == destination,
			"Blind planning should reach a never-explored destination.")

	universe._start_path_move(destination)
	_expect(
			universe._path_move_active,
			"A blind click should start a path move.")
	_expect(
			universe._path_move_kind == Universe.PathMoveKind.TILE,
			"A blind click on a plain tile should start a TILE move.")
	_drive_path_move(scenario)
	_expect(
			board.get_origin(actor) == destination,
			"Repeated blind path steps should reach the clicked tile.")
	_expect(
			not universe._path_move_active,
			"The blind click path should finish at its destination.")
	_free_scenario(scenario)


func _test_planning_and_keyboard_learning() -> void:
	var scenario: Dictionary = _make_scenario(
			Rect2i(-2, -3, 10, 7), Vector2i.ZERO, true,
			[Vector2i(1, 0)])
	var universe: Universe = scenario["universe"] as Universe
	var board: Board = scenario["board"] as Board
	var fog: FogOfWar = scenario["fog"] as FogOfWar
	var actor: Entity = scenario["actor"] as Entity
	var actions: EntityActions = scenario["actions"] as EntityActions
	var wall_tile: Vector2i = Vector2i(1, 0)

	_expect(
			_known_mode(fog, wall_tile) == -1,
			"Precondition: the untouched wall should have no remembered modes.")
	var path: Array[Vector2i] = universe._find_known_path(actor, Vector2i(3, 0))
	_expect(
			not path.is_empty() and path.front() == wall_tile
			and path.has(wall_tile),
			"Blind planning should step toward an unremembered wall (no leak).")

	# Keyboard movement shares the touch-learning hook with click-to-move.
	_expect(
			not actions.bump(actor, Vector2i.RIGHT),
			"A blind keyboard bump into a wall should not move the actor.")
	_expect(
			not actions.has_acted(),
			"A blind keyboard bump into a wall should not spend the turn.")
	_expect(
			board.get_origin(actor) == Vector2i.ZERO,
			"A blind keyboard bump into a wall should leave the actor in place.")
	_expect(
			_has_blocked_bit(_known_mode(fog, wall_tile), Helper.MoveMode.WALK),
			"A blind keyboard bump should remember the wall as blocked.")
	_expect(
			not fog.is_tile_explored(wall_tile),
			"Learning a wall by touch should not mark it explored.")
	_expect(
			actions.last_move_learned_blocker,
			"A refused blind step into a wall should report a learned blocker.")

	universe._start_path_move(Vector2i(3, 0))
	_drive_path_move(scenario)
	_expect(
			board.get_origin(actor) == Vector2i(3, 0),
			"A click path should route around a keyboard-learned wall.")
	_free_scenario(scenario)


func _test_blind_wall_detour() -> void:
	var wall_tiles: Array[Vector2i] = [
		Vector2i(3, -1), Vector2i(3, 0), Vector2i(3, 1),
	]
	var scenario: Dictionary = _make_scenario(
			Rect2i(-3, -4, 13, 9), Vector2i.ZERO, true, wall_tiles)
	var universe: Universe = scenario["universe"] as Universe
	var board: Board = scenario["board"] as Board
	var fog: FogOfWar = scenario["fog"] as FogOfWar
	var actor: Entity = scenario["actor"] as Entity
	var destination: Vector2i = Vector2i(6, 0)
	var wall_tile: Vector2i = Vector2i(3, 0)

	_expect(
			not fog.is_tile_explored(destination),
			"Precondition: the destination beyond the wall should be unexplored.")
	_expect(
			(universe._find_known_path(actor, destination).has(wall_tile)),
			"Blind planning should first route straight at the unseen wall.")

	universe._start_path_move(destination)
	_drive_path_move(scenario)
	_expect(
			board.get_origin(actor) == destination,
			"A blind path should bump the wall, learn it, and route around.")
	_expect(
			not universe._path_move_active,
			"The detouring blind path should finish at its destination.")
	_expect(
			_has_blocked_bit(_known_mode(fog, wall_tile), Helper.MoveMode.WALK),
			"The bumped wall should be remembered as blocked by touch.")
	_expect(
			not fog.is_tile_explored(wall_tile),
			"Touch-learning a wall should not mark it explored.")
	_free_scenario(scenario)


func _test_no_stale_self_blocking_open() -> void:
	var scenario: Dictionary = _make_scenario(
			Rect2i(-4, -3, 12, 7), Vector2i.ZERO, false)
	var universe: Universe = scenario["universe"] as Universe
	var board: Board = scenario["board"] as Board
	var fog: FogOfWar = scenario["fog"] as FogOfWar
	var actor: Entity = scenario["actor"] as Entity

	_expect(
			_known_mode(fog, Vector2i.ZERO) >= 0
			and not _has_blocked_bit(
					_known_mode(fog, Vector2i.ZERO), Helper.MoveMode.WALK),
			"The actor's own tile should not be remembered as blocked by itself.")

	_grant_property(actor, &"blindness")
	fog.refresh()
	_expect(
			fog.is_tile_visible(Vector2i.ZERO)
			and not fog.is_tile_visible(Vector2i.RIGHT),
			"A freshly blinded actor should only light its own tile.")

	universe._start_path_move(Vector2i(3, 0))
	_drive_path_move(scenario)
	_expect(
			board.get_origin(actor) == Vector2i(3, 0),
			"A blind actor should walk away from its start tile.")
	for tile: Vector2i in [Vector2i.ZERO, Vector2i(1, 0), Vector2i(2, 0)]:
		_expect(
				not _has_blocked_bit(
						_known_mode(fog, tile), Helper.MoveMode.WALK),
				"Trail tile %s should not stay self-blocked after leaving." % tile)

	universe._start_path_move(Vector2i.ZERO)
	_drive_path_move(scenario)
	_expect(
			board.get_origin(actor) == Vector2i.ZERO,
			"A blind actor should click back onto its start tile.")

	var earlier_tile: Vector2i = Vector2i(-2, 1)
	_expect(
			fog.is_tile_explored(earlier_tile),
			"Precondition: the side tile should be previously explored.")
	universe._start_path_move(earlier_tile)
	_drive_path_move(scenario)
	_expect(
			board.get_origin(actor) == earlier_tile,
			"A blind actor should reach other previously explored tiles.")
	_free_scenario(scenario)


func _test_no_stale_self_blocking_corridor() -> void:
	var wall_tiles: Array[Vector2i] = []
	for x: int in range(-1, 8):
		wall_tiles.append(Vector2i(x, -1))
		wall_tiles.append(Vector2i(x, 1))
	var scenario: Dictionary = _make_scenario(
			Rect2i(-1, 0, 9, 1), Vector2i(1, 0), false, wall_tiles)
	var universe: Universe = scenario["universe"] as Universe
	var board: Board = scenario["board"] as Board
	var fog: FogOfWar = scenario["fog"] as FogOfWar
	var actor: Entity = scenario["actor"] as Entity

	_grant_property(actor, &"blindness")
	fog.refresh()

	universe._start_path_move(Vector2i(4, 0))
	_drive_path_move(scenario)
	_expect(
			board.get_origin(actor) == Vector2i(4, 0),
			"A blind actor should walk down the corridor.")
	for tile: Vector2i in [Vector2i(1, 0), Vector2i(2, 0), Vector2i(3, 0)]:
		_expect(
				not _has_blocked_bit(
						_known_mode(fog, tile), Helper.MoveMode.WALK),
				"Corridor tile %s should not stay self-blocked." % tile)

	universe._start_path_move(Vector2i(1, 0))
	_drive_path_move(scenario)
	_expect(
			board.get_origin(actor) == Vector2i(1, 0),
			"A blind actor should click back along the 1-wide corridor.")
	_free_scenario(scenario)


func _test_enclosed_destination_cancels() -> void:
	var ring_tiles: Array[Vector2i] = []
	for dx: int in range(-1, 2):
		for dy: int in range(-1, 2):
			if dx == 0 and dy == 0:
				continue
			ring_tiles.append(Vector2i(6 + dx, dy))
	var scenario: Dictionary = _make_scenario(
			Rect2i(-3, -4, 14, 9), Vector2i.ZERO, true, ring_tiles)
	var universe: Universe = scenario["universe"] as Universe
	var board: Board = scenario["board"] as Board
	var fog: FogOfWar = scenario["fog"] as FogOfWar
	var actor: Entity = scenario["actor"] as Entity
	var destination: Vector2i = Vector2i(6, 0)

	universe._start_path_move(destination)
	var steps: int = _drive_path_move(scenario, 120)
	_expect(
			not universe._path_move_active and steps < 120,
			"An enclosed blind destination should end in a bounded cancel.")
	_expect(
			board.get_origin(actor) != destination,
			"An enclosed blind destination should never be reached.")
	_expect(
			not fog.is_tile_explored(destination),
			"An enclosed blind destination should stay unexplored.")
	var learned_ring_tile: bool = false
	for tile: Vector2i in ring_tiles:
		if _has_blocked_bit(_known_mode(fog, tile), Helper.MoveMode.WALK):
			learned_ring_tile = true
			break
	_expect(
			learned_ring_tile,
			"The blind actor should have touch-learned at least one ring wall.")
	_free_scenario(scenario)


func _test_blind_path_stops_at_unseen_entity() -> void:
	var scenario: Dictionary = _make_scenario(
			Rect2i(-2, -2, 10, 5), Vector2i.ZERO, true,
			[], [], [Vector2i(2, 0)])
	var universe: Universe = scenario["universe"] as Universe
	var board: Board = scenario["board"] as Board
	var actor: Entity = scenario["actor"] as Entity
	var monsters: Array = scenario["monsters"] as Array
	var monster: Entity = monsters.front() as Entity

	universe._start_path_move(Vector2i(4, 0))
	_drive_path_move(scenario)
	_expect(
			not universe._path_move_active,
			"A blind path should stop when it touch-senses an unseen entity.")
	_expect(
			board.get_origin(actor) == Vector2i(1, 0),
			"A blind path should stop on the tile before the unseen entity.")
	_expect(
			monster.is_touch_sensed_by(actor),
			"The unseen entity should be touch-sensed by the stopped path.")
	_free_scenario(scenario)


func _test_sighted_frontier_and_remembered_terrain() -> void:
	var scenario: Dictionary = _make_scenario(
			Rect2i(-6, -4, 17, 9), Vector2i.ZERO, false)
	var universe: Universe = scenario["universe"] as Universe
	var board: Board = scenario["board"] as Board
	var fog: FogOfWar = scenario["fog"] as FogOfWar
	var actor: Entity = scenario["actor"] as Entity

	var options: PathOptions = universe._path_options_for(actor)
	_expect(
			not options.memory_only and not options.known_tiles.is_empty(),
			"A sighted actor should keep the known-tile frontier limit.")
	var frontier_path: Array[Vector2i] = universe._find_known_path(
			actor, Vector2i(8, 0))
	_expect(
			not frontier_path.is_empty()
			and frontier_path.back() == Vector2i(4, 0),
			"A sighted partial path should stop at the explored frontier.")

	var wall_terrain: TerrainData = scenario["wall_terrain"] as TerrainData
	board.set_terrain(Vector2i(2, 0), wall_terrain)
	fog.refresh()
	_expect(
			_has_blocked_bit(
					_known_mode(fog, Vector2i(2, 0)), Helper.MoveMode.WALK),
			"A seen wall should be remembered as blocking terrain.")
	var detour: Array[Vector2i] = universe._find_known_path(
			actor, Vector2i(4, 1))
	_expect(
			not detour.is_empty() and detour.back() == Vector2i(4, 1)
			and not detour.has(Vector2i(2, 0)),
			"Sighted planning should route around remembered terrain.")

	universe._start_path_move(Vector2i(3, 0))
	_drive_path_move(scenario)
	_expect(
			board.get_origin(actor) == Vector2i(3, 0),
			"A sighted click path should still arrive within explored tiles.")
	_free_scenario(scenario)


func _test_entities_not_remembered() -> void:
	var scenario: Dictionary = _make_scenario(
			Rect2i(-3, -3, 9, 7), Vector2i.ZERO, false,
			[], [Vector2i(0, 2)], [Vector2i(2, 0)])
	var board: Board = scenario["board"] as Board
	var fog: FogOfWar = scenario["fog"] as FogOfWar
	var actor: Entity = scenario["actor"] as Entity
	var monsters: Array = scenario["monsters"] as Array
	var monster: Entity = monsters.front() as Entity

	_expect(
			_known_mode(fog, Vector2i.ZERO) == 0,
			"The party member's own tile should remember no blockers.")
	_expect(
			_known_mode(fog, Vector2i(2, 0)) == 0,
			"A seen monster's tile should remember no blockers.")
	_expect(
			_has_blocked_bit(
					_known_mode(fog, Vector2i(0, 2)), Helper.MoveMode.WALK),
			"A seen static wall element should still be remembered as blocked.")

	board.move_element(monster, Vector2i(5, 0))
	_grant_property(actor, &"blindness")
	fog.refresh()
	_expect(
			not _has_blocked_bit(
					_known_mode(fog, Vector2i(2, 0)), Helper.MoveMode.WALK),
			"A departed monster's tile should not stay blocked in memory.")
	_free_scenario(scenario)


func _make_scenario(arena: Rect2i, start: Vector2i, blind_from_start: bool,
		terrain_walls: Array[Vector2i] = [],
		wall_element_tiles: Array[Vector2i] = [],
		monster_tiles: Array[Vector2i] = []) -> Dictionary:
	var universe: Universe = Universe.new()
	var level: Level = Level.new()
	universe.add_child(level)
	var board: Board = Board.new()
	level.add_child(board)
	level.board = board

	var floor_terrain: TerrainData = load(
			"res://resources/terrain/dungeon_floor.tres") as TerrainData
	var wall_terrain: TerrainData = load(
			"res://resources/terrain/wall.tres") as TerrainData
	var ground: TileMapLayer = TileMapLayer.new()
	ground.name = "Ground"
	ground.tile_set = load("res://resources/tilesets/terrain.tres") as TileSet
	level.add_child(ground)
	for x: int in range(arena.position.x, arena.end.x):
		for y: int in range(arena.position.y, arena.end.y):
			var tile: Vector2i = Vector2i(x, y)
			board.set_terrain(tile, floor_terrain)
			ground.set_cell(tile, 0, Vector2i(1, 0))
	for wall_tile: Vector2i in terrain_walls:
		board.set_terrain(wall_tile, wall_terrain)

	var fog: FogOfWar = FogOfWar.new()
	fog.name = "FogOfWar"
	level.add_child(fog)
	level.fog_of_war = fog
	var fog_full: TileMapLayer = TileMapLayer.new()
	fog_full.name = "FogFull"
	fog_full.tile_set = load(
			"res://resources/tilesets/dungeon_fog.tres") as TileSet
	fog_full.set_cell(start, 0, Vector2i.ZERO)
	fog.add_child(fog_full)

	var actor: Entity = Entity.new()
	actor.walkable = false
	# The synthetic arena is authored around a radius-4 sight; the Entity
	# default FOV is now 8, so pin it here rather than chase the default.
	actor.fov = 4
	actor.is_playable = true
	actor.team = Helper.EntityTeam.FRIEND
	level.add_child(actor)
	board.place(actor, start)

	var monsters: Array[Entity] = []
	for monster_tile: Vector2i in monster_tiles:
		var monster: Entity = Entity.new()
		monster.walkable = false
		monster.team = Helper.EntityTeam.FOE
		level.add_child(monster)
		board.place(monster, monster_tile)
		monsters.append(monster)

	for element_tile: Vector2i in wall_element_tiles:
		var wall_element: Wall = Wall.new()
		wall_element.walkable = false
		level.add_child(wall_element)
		board.place(wall_element, element_tile)

	if blind_from_start:
		_grant_property(actor, &"blindness")

	var actions: EntityActions = EntityActions.new()
	actions.board = board
	actions.perception = Perception.new(board)
	# actions.universe stays null, as in the other off-tree action tests, so
	# successful steps do not drive the unbuilt off-tree Hud. Fog refresh is
	# driven explicitly by _drive_path_move instead.
	var turn_manager: PathMoveTestTurnManager = PathMoveTestTurnManager.new()
	turn_manager.test_board = board
	turn_manager.actions = actions
	turn_manager.perception = actions.perception
	turn_manager.current_actor = actor
	turn_manager.state = TurnManager.State.PLAYER

	var hud: Hud = Hud.new()
	universe.hud = hud
	universe.turn_manager = turn_manager
	universe.active_level = level
	universe.party = [actor]
	universe.current_player_entity = actor

	fog.setup(level)
	fog.refresh()

	actions.begin_turn(actor)
	actions.board = board

	return {
		"universe": universe,
		"level": level,
		"board": board,
		"fog": fog,
		"actor": actor,
		"monsters": monsters,
		"actions": actions,
		"turn_manager": turn_manager,
		"hud": hud,
		"wall_terrain": wall_terrain,
	}


func _free_scenario(scenario: Dictionary) -> void:
	var actor: Entity = scenario["actor"] as Entity
	if Journal.speaker == actor:
		Journal.speaker = null
	(scenario["hud"] as Hud).free()
	(scenario["turn_manager"] as TurnManager).free()
	(scenario["actions"] as EntityActions).free()
	(scenario["universe"] as Universe).free()


func _drive_path_move(scenario: Dictionary, max_steps: int = 80) -> int:
	var universe: Universe = scenario["universe"] as Universe
	var fog: FogOfWar = scenario["fog"] as FogOfWar
	var steps: int = 0
	while universe._path_move_active and steps < max_steps:
		universe._process_path_move(1.0)
		# Stand in for the next frame: board moves mark the fog dirty and
		# its _process refreshes it before the following step.
		fog.refresh()
		steps += 1
	return steps


func _known_mode(fog: FogOfWar, tile: Vector2i) -> int:
	return fog.get_known_blocked_modes().get(tile, -1)


func _has_blocked_bit(modes: int, mode: Helper.MoveMode) -> bool:
	return modes >= 0 and (modes & (1 << int(mode))) != 0


func _grant_property(entity: Entity, property_id: StringName) -> PropertyData:
	var property: PropertyData = PropertyData.new()
	property.id = property_id
	property.name = String(property_id).capitalize()
	entity.add_property(property)
	return property


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
