extends Node

## A freed element that was never unregistered must not poison the board:
## cell lookups prune it (with a warning) instead of raising "Trying to
## assign invalid previously freed instance" on typed iteration — the crash
## seen from wand area-aim line-of-sight fills. Covers blocks_sight, line of
## sight, and the element/entity registries.

var failures: PackedStringArray = []

var _level: Level = null
var _board: Board = null
var _created_entities: Array[Entity] = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	var human_race: RaceData = load(
			"res://resources/races/human.tres") as RaceData
	_expect(human_race != null, "Board stale-entry test content should load.")
	if not human_race:
		_finish()
		return
	var abilities: AbilityScores = AbilityScores.new()
	for code: StringName in AbilityScores.CODES:
		abilities.set_score(code, 10)

	_level = Level.new()
	_board = Board.new()
	_board.name = "Board"
	_level.add_child(_board)
	_level.board = _board
	var entities_node: Node2D = Node2D.new()
	entities_node.name = "Entities"
	_level.add_child(entities_node)
	add_child(_level)
	_level.ensure_references()

	var wall: Entity = _make_actor(human_race, abilities, "Wall", Vector2i(1, 0))
	wall.blocks_sight = true
	var bystander: Entity = _make_actor(
			human_race, abilities, "Bystander", Vector2i(2, 0))
	_expect(_board.blocks_sight(Vector2i(1, 0))
			and not _board.blocks_sight(Vector2i(2, 0)),
			"Fixture: the blocking element should block sight on its cell.")
	_expect(not _board.has_line_of_sight(Vector2i(0, 0), Vector2i(3, 0)),
			"Fixture: the blocking element should stop the sight line.")

	# Free the blocker WITHOUT unregistering it, simulating a missed
	# unregister() on some free path.
	wall.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	_expect(not is_instance_valid(wall),
			"Fixture: the blocker should be freed by now.")
	_expect(not _board.blocks_sight(Vector2i(1, 0)),
			"blocks_sight should prune the freed blocker, not crash.")
	_expect(_board.get_elements_at(Vector2i(1, 0)).is_empty(),
			"The freed blocker's cell should be empty after pruning.")
	_expect(_board.has_line_of_sight(Vector2i(0, 0), Vector2i(3, 0)),
			"Line of sight should pass through the pruned cell.")
	var remaining: Array[Base] = _board.get_all_elements()
	_expect(remaining.size() == 1 and remaining[0] == bystander,
			"The origins registry should no longer list the freed element.")
	_expect(_board.get_entities() == [bystander],
			"The entities registry should no longer list the freed element.")

	# A second stale entry, pruned through get_all_elements this time.
	bystander.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	_expect(_board.get_all_elements().is_empty()
			and _board.get_entities().is_empty()
			and _board.get_elements_at(Vector2i(2, 0)).is_empty(),
			"All registries should drain cleanly after the second free.")

	_finish()


func _make_actor(race: RaceData, abilities: AbilityScores,
		entity_name: String, origin: Vector2i) -> Entity:
	var entity_data: EntityData = EntityData.new()
	entity_data.race = race
	entity_data.base_abilities = abilities
	var entity: Entity = Entity.new()
	entity.data = entity_data
	entity.display_name = entity_name
	entity.walkable = false
	var visual: Polygon2D = Polygon2D.new()
	visual.polygon = PackedVector2Array([
		Vector2(-8, -8), Vector2(8, -8), Vector2(8, 8), Vector2(-8, 8),
	])
	entity.add_child(visual)
	_level.get_node("Entities").add_child(entity)
	entity.max_hit_points = 50
	entity.hit_points = 50
	_board.place(entity, origin)
	_created_entities.append(entity)
	return entity


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)


func _finish() -> void:
	for entity: Entity in _created_entities:
		if is_instance_valid(entity):
			entity.free()
	if is_instance_valid(_level):
		_level.free()
	await get_tree().process_frame
	if failures.is_empty():
		print("Board stale-entry tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish_quit", 1 if not failures.is_empty() else 0)


func _finish_quit(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)
