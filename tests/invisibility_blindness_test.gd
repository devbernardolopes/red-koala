extends Node

## Blindness and invisibility tests: FOV 0 perception, first-bump touch
## sensing, fog memory rendering, and player pathfinding around unseen
## invisible entities.

class InvisiblePathTestUniverse:
	extends Universe

	func _known_tiles_for(_actor: Entity) -> Dictionary[Vector2i, bool]:
		var known: Dictionary[Vector2i, bool] = {}
		for x: int in range(-2, 10):
			for y: int in range(-2, 4):
				known[Vector2i(x, y)] = true
		return known


var failures: PackedStringArray = []
var attack_confirmation_count: int = 0


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_ghost_race_talent_invisibility()
	_test_perception_and_touch_sense()
	_test_first_bump_senses_hostile()
	_test_first_bump_delays_neutral_dialog()
	_test_blind_actor_touch_senses_adjacent_hostile()
	_test_player_pathfinding_ignores_unseen_invisible()
	_test_projectile_hits_invisible()
	_test_fog_blindness_memory()
	if failures.is_empty():
		print("Invisibility and blindness tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _test_ghost_race_talent_invisibility() -> void:
	var ghost_scene: PackedScene = load(
			"res://scenes/entities/echoes/ghost.tscn") as PackedScene
	var ghost: Entity = ghost_scene.instantiate() as Entity
	# The Ghost scene authors is_invisible/is_phasing directly; recomputing
	# properties on ready must not clear them because the Echo race grants
	# both talents.
	ghost._update_properties()
	_expect(
			ghost.has_property_id(&"invisibility"),
			"The Echo race talent should grant invisibility to a Ghost.")
	_expect(
			ghost.has_innate_property_id(&"invisibility"),
			"Race talents should count as innate properties.")
	_expect(
			ghost.is_invisible,
			"Recomputing properties should keep a Ghost invisible.")
	_expect(
			ghost.is_phasing,
			"Recomputing properties should keep a Ghost phasing.")
	ghost.free()


func _test_perception_and_touch_sense() -> void:
	var board: Board = _new_board()
	var perception: Perception = Perception.new(board)
	var observer: Entity = _make_entity(true)
	observer.team = Helper.EntityTeam.FRIEND
	board.place(observer, Vector2i.ZERO)
	var target: Entity = _make_entity(false)
	target.team = Helper.EntityTeam.FOE
	board.place(target, Vector2i.RIGHT)
	var invisibility_property: PropertyData = _grant_property(
			target, &"invisibility")

	_expect(target.is_invisible, "The invisibility property should hide the target.")
	_expect(
			not perception.can_see(observer, target),
			"An invisible target should be unseen without see_invisible.")
	var see_property: PropertyData = _grant_property(observer, &"see_invisible")
	_expect(
			perception.can_see(observer, target),
			"see_invisible should reveal an invisible target in sight.")
	observer.remove_property(see_property)
	_expect(
			not perception.can_see(observer, target),
			"Removing see_invisible should hide the target again.")

	target.mark_touch_sensed_by(observer)
	_expect(
			perception.can_see(observer, target),
			"A touch-sensed invisible target should be seen by a sighted observer.")
	_expect(
			perception.can_touch_sense(observer, target),
			"An adjacent touch-sensed target should be touch-sensed.")

	target.remove_property(invisibility_property)
	_expect(
			not target.is_touch_sensed_by(observer),
			"Losing invisibility should forget touch-sense.")
	_grant_property(target, &"invisibility")
	_expect(
			not perception.can_see(observer, target),
			"Regaining invisibility should require sensing the target again.")
	target.mark_touch_sensed_by(observer)

	var blindness_property: PropertyData = _grant_property(observer, &"blindness")
	_expect(
			perception.effective_fov_radius(observer) == 0,
			"Blindness should collapse the effective FOV radius to zero.")
	_expect(
			perception.lit_tiles(observer) == [Vector2i.ZERO],
			"A blind observer should light only its own tile.")
	_expect(
			perception.visible_tiles(observer) == [Vector2i.ZERO],
			"A blind observer should see only its own tile.")
	_expect(
			not perception.is_tile_in_fov(observer, Vector2i.RIGHT),
			"Adjacent tiles should be outside a blind observer's FOV.")
	_expect(
			not perception.can_see(observer, target),
			"Blindness should override touch-sense for sight.")
	_expect(
			perception.can_touch_sense(observer, target),
			"Blindness should not erase touch-sense.")
	var blind_see_property: PropertyData = _grant_property(
			observer, &"see_invisible")
	_expect(
			not perception.can_see(observer, target),
			"Blindness should override see_invisible.")
	observer.remove_property(blind_see_property)
	observer.remove_property(blindness_property)

	var same_tile_target: Entity = _make_entity(false)
	board.place(same_tile_target, Vector2i.ZERO)
	_grant_property(same_tile_target, &"invisibility")
	_grant_property(observer, &"blindness")
	_expect(
			perception.can_see(observer, same_tile_target),
			"A blind observer should see an entity sharing its own tile.")
	Journal.speaker = null
	_free_board(board, [observer, target, same_tile_target])


func _test_first_bump_senses_hostile() -> void:
	var board: Board = _new_board()
	var actor: Entity = _make_entity(true)
	actor.team = Helper.EntityTeam.FRIEND
	board.place(actor, Vector2i.ZERO)
	var target: Entity = _make_entity(false)
	target.team = Helper.EntityTeam.FOE
	board.place(target, Vector2i.RIGHT)
	_grant_property(target, &"invisibility")
	var actions: EntityActions = _make_actions(board, actor)

	_expect(
			not actions.bump(actor, Vector2i.RIGHT, false),
			"The first bump into an unseen invisible hostile should not attack.")
	_expect(
			target.is_touch_sensed_by(actor),
			"The first bump should touch-sense the invisible hostile.")
	_expect(
			not actions.has_acted(),
			"The first bump into an unseen entity should not spend the turn.")
	_expect(
			board.get_origin(actor) == Vector2i.ZERO,
			"The first bump into an unseen entity should not move the actor.")
	_expect(
			actions.bump(actor, Vector2i.RIGHT, false),
			"The second bump into a touch-sensed hostile should attack.")
	_expect(
			actions.has_acted(),
			"Attacking after touch-sensing should spend the turn.")
	actions.free()
	_free_board(board, [actor, target])


func _test_first_bump_delays_neutral_dialog() -> void:
	var board: Board = _new_board()
	var actor: Entity = _make_entity(true)
	actor.team = Helper.EntityTeam.FRIEND
	board.place(actor, Vector2i.ZERO)
	var target: Entity = _make_entity(false)
	target.team = Helper.EntityTeam.NEUTRAL
	var brain: BrainComponent = BrainComponent.new()
	target.add_child(brain)
	target.brain = brain
	board.place(target, Vector2i.RIGHT)
	_grant_property(target, &"invisibility")
	var actions: EntityActions = _make_actions(board, actor)
	attack_confirmation_count = 0
	actions.attack_confirmation_requested.connect(_record_attack_confirmation)

	_expect(
			not actions.bump(actor, Vector2i.RIGHT, false),
			"The first bump into an invisible neutral should not attack.")
	_expect(
			attack_confirmation_count == 0,
			"The first bump into an invisible neutral should not open the dialog.")
	_expect(
			not actions.has_acted(),
			"Sensing an invisible neutral should not spend the turn.")
	_expect(
			not actions.bump(actor, Vector2i.RIGHT, false),
			"The second bump into a neutral should ask before attacking.")
	_expect(
			attack_confirmation_count == 1,
			"The second bump into a touch-sensed neutral should open the dialog.")
	_expect(
			not actions.has_acted(),
			"Opening the attack dialog should not spend the turn yet.")
	actions.free()
	_free_board(board, [actor, target])


func _test_blind_actor_touch_senses_adjacent_hostile() -> void:
	var board: Board = _new_board()
	var actor: Entity = _make_entity(true)
	actor.team = Helper.EntityTeam.FRIEND
	board.place(actor, Vector2i.ZERO)
	_grant_property(actor, &"blindness")
	var target: Entity = _make_entity(false)
	target.team = Helper.EntityTeam.FOE
	board.place(target, Vector2i.RIGHT)
	var actions: EntityActions = _make_actions(board, actor)

	_expect(
			not actions.bump(actor, Vector2i.RIGHT, false),
			"A blind actor's first bump into an adjacent hostile should only sense it.")
	_expect(
			target.is_touch_sensed_by(actor),
			"A blind bump should touch-sense the adjacent hostile.")
	_expect(
			not actions.has_acted(),
			"A blind actor's sensing bump should not spend the turn.")
	_expect(
			actions.bump(actor, Vector2i.RIGHT, false),
			"A blind actor's second bump should attack by touch.")
	_expect(
			actions.has_acted(),
			"A blind touch attack should spend the turn.")
	actions.free()
	_free_board(board, [actor, target])


func _test_player_pathfinding_ignores_unseen_invisible() -> void:
	var board: Board = _new_board()
	var level: Level = Level.new()
	level.board = board
	var actor: Entity = _make_entity(true)
	board.place(actor, Vector2i.ZERO)
	var target: Entity = _make_entity(false)
	board.place(target, Vector2i(2, 0))
	_grant_property(target, &"invisibility")
	var turn_manager: TurnManager = TurnManager.new()
	turn_manager.perception = Perception.new(board)
	var universe: InvisiblePathTestUniverse = InvisiblePathTestUniverse.new()
	universe.active_level = level
	universe.turn_manager = turn_manager
	universe.current_player_entity = actor

	var options: PathOptions = universe._path_options_for(actor)
	_expect(
			options.unseen_invisible_blockers.has(target.get_instance_id()),
			"Player path options should ignore an unseen invisible entity.")
	var path: Array[Vector2i] = board.find_path(
			actor, Vector2i(4, 0), Helper.MoveMode.WALK, options)
	_expect(
			path.has(Vector2i(2, 0)),
			"Player pathfinding should route through an unseen invisible entity.")
	_expect(
			not path.is_empty() and path.back() == Vector2i(4, 0),
			"Ignoring the invisible entity should still reach the destination.")

	var see_property: PropertyData = _grant_property(actor, &"see_invisible")
	options = universe._path_options_for(actor)
	_expect(
			not options.unseen_invisible_blockers.has(target.get_instance_id()),
			"see_invisible should stop pathfinding from ignoring the entity.")
	actor.remove_property(see_property)

	target.mark_touch_sensed_by(actor)
	options = universe._path_options_for(actor)
	_expect(
			not options.unseen_invisible_blockers.has(target.get_instance_id()),
			"A touch-sensed invisible entity should block player pathfinding again.")
	path = board.find_path(actor, Vector2i(4, 0), Helper.MoveMode.WALK, options)
	_expect(
			not path.has(Vector2i(2, 0)),
			"Player pathfinding should route around a touch-sensed invisible entity.")
	Journal.speaker = null
	universe.free()
	turn_manager.free()
	level.free()
	_free_board(board, [actor, target])


func _test_projectile_hits_invisible() -> void:
	var board: Board = _new_board()
	var shooter: Entity = _make_entity(false)
	board.place(shooter, Vector2i.ZERO)
	var target: Entity = _make_entity(false)
	board.place(target, Vector2i.RIGHT)
	_grant_property(target, &"invisibility")

	var trace: Dictionary = board.trace_projectile(
			Vector2i.ZERO, Vector2i.RIGHT, 3, shooter)
	_expect(
			trace.get("hit") == target,
			"Projectiles should still hit invisible entities normally.")
	_free_board(board, [shooter, target])


func _test_fog_blindness_memory() -> void:
	var universe: InvisiblePathTestUniverse = InvisiblePathTestUniverse.new()
	var level: Level = Level.new()
	universe.add_child(level)
	var board: Board = Board.new()
	level.add_child(board)
	level.board = board
	var ground: TileMapLayer = TileMapLayer.new()
	ground.name = "Ground"
	ground.tile_set = load("res://resources/tilesets/terrain.tres") as TileSet
	ground.set_cell(Vector2i.ZERO, 0, Vector2i(1, 0))
	level.add_child(ground)
	var fog: FogOfWar = FogOfWar.new()
	fog.name = "FogOfWar"
	level.add_child(fog)
	var fog_full: TileMapLayer = TileMapLayer.new()
	fog_full.name = "FogFull"
	fog_full.tile_set = load("res://resources/tilesets/dungeon_fog.tres") as TileSet
	fog_full.set_cell(Vector2i.ZERO, 0, Vector2i.ZERO)
	fog.add_child(fog_full)

	var observer: Entity = _make_entity(true)
	level.add_child(observer)
	board.place(observer, Vector2i.ZERO)
	var target: Entity = _make_entity(false)
	level.add_child(target)
	board.place(target, Vector2i.RIGHT)
	var current_item: Item = _make_item()
	level.add_child(current_item)
	board.place(current_item, Vector2i.ZERO)
	var adjacent_item: Item = _make_item()
	level.add_child(adjacent_item)
	board.place(adjacent_item, Vector2i.RIGHT)

	universe.party = [observer]
	universe.active_level = level
	universe.current_player_entity = observer
	fog.setup(level)
	fog.refresh()
	_expect(
			fog.is_tile_visible(Vector2i.RIGHT),
			"A sighted observer should light adjacent tiles.")
	_expect(target.visible, "Fog should show a seen adjacent entity.")
	_expect(adjacent_item.visible, "Fog should show a seen adjacent item.")

	_grant_property(observer, &"blindness")
	_expect(
			fog._dirty,
			"Gaining blindness should mark the fog dirty through the property signal.")
	fog.refresh()
	_expect(
			fog.is_tile_visible(Vector2i.ZERO),
			"A blind observer should still reveal its own tile.")
	_expect(
			not fog.is_tile_visible(Vector2i.RIGHT),
			"A blind observer should not light adjacent tiles.")
	_expect(
			fog.is_tile_explored(Vector2i.RIGHT),
			"Previously seen tiles should remain explored memory.")
	_expect(
			current_item.visible,
			"Items on a blind observer's own tile should be fully revealed.")
	_expect(
			not adjacent_item.visible,
			"Items outside a blind observer's tile should fall back to memory.")
	_expect(
			not target.visible,
			"Entities outside a blind observer's tile should be hidden.")
	Journal.speaker = null
	universe.free()


func _record_attack_confirmation(_attacker: Entity, _target: Entity) -> void:
	attack_confirmation_count += 1


func _new_board() -> Board:
	var board: Board = Board.new()
	add_child(board)
	return board


func _make_entity(playable: bool) -> Entity:
	var entity: Entity = Entity.new()
	entity.walkable = false
	entity.is_playable = playable
	return entity


func _make_item() -> Item:
	var item: Item = Item.new()
	var item_data: ItemData = ItemData.new()
	item_data.name = "Token"
	item.data = item_data
	return item


func _make_actions(board: Board, actor: Entity) -> EntityActions:
	var actions: EntityActions = EntityActions.new()
	actions.board = board
	actions.perception = Perception.new(board)
	actions.begin_turn(actor)
	actions.board = board
	return actions


func _grant_property(entity: Entity, property_id: StringName) -> PropertyData:
	var property: PropertyData = PropertyData.new()
	property.id = property_id
	property.name = String(property_id).capitalize()
	entity.add_property(property)
	return property


func _free_board(board: Board, elements: Array) -> void:
	board.free()
	for element: Base in elements:
		element.free()


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
