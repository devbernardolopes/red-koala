extends Node

## Floating labels: playable entities always show in the active level,
## non-playable entities only while visible to the party.

var failures: PackedStringArray = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_party_visibility_gating()
	if failures.is_empty():
		print("Floating label tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _test_party_visibility_gating() -> void:
	var universe: Universe = Universe.new()
	var level: Level = Level.new()
	add_child(level)
	var board: Board = Board.new()
	level.add_child(board)
	level.board = board

	var player: Entity = _make_entity(level, true)
	board.place(player, Vector2i.ZERO)
	var monster: Entity = _make_entity(level, false)
	board.place(monster, Vector2i.RIGHT)
	var invisible_monster: Entity = _make_entity(level, false)
	board.place(invisible_monster, Vector2i.LEFT)
	var far_monster: Entity = _make_entity(level, false)
	board.place(far_monster, Vector2i(9, 0))

	var turn_manager: TurnManager = TurnManager.new()
	turn_manager.perception = Perception.new(board)
	universe.turn_manager = turn_manager
	universe.party = [player]
	universe.active_level = level
	universe.current_player_entity = player

	# No label is shown for hp initialisation when an entity enters the level.
	var before_load: int = _label_count(level)
	var fresh: Entity = _make_entity(level, false)
	board.place(fresh, Vector2i(0, 2))
	_expect(
			_label_count(level) == before_load,
			"Entering a level should not show floating labels.")

	_expect(
			universe.is_entity_visible_to_party(monster),
			"An adjacent monster should be visible to the party.")
	monster.show_floating_label("MISSED")
	_expect(
			_label_count(level) == before_load + 1,
			"A visible monster should show its floating label.")
	monster.max_hit_points = 10
	monster.hit_points = 10
	monster.take_damage(3, player)
	_expect(
			_label_count(level) == before_load + 2,
			"A visible monster should show damage numbers.")

	player.show_floating_label("MISSED")
	_expect(
			_label_count(level) == before_load + 3,
			"A playable entity should keep showing floating labels.")

	far_monster.show_floating_label("MISSED")
	_expect(
			not universe.is_entity_visible_to_party(far_monster),
			"A monster outside the field of view should not be party-visible.")
	_expect(
			_label_count(level) == before_load + 3,
			"A monster in fog should not show a floating label.")

	_grant_property(invisible_monster, &"invisibility")
	invisible_monster.show_floating_label("-1", Color.RED)
	_expect(
			_label_count(level) == before_load + 3,
			"An invisible monster should not show without see-invisible.")
	var see_property: PropertyData = _grant_property(player, &"see_invisible")
	_expect(
			universe.is_entity_visible_to_party(invisible_monster),
			"see-invisible should make an adjacent invisible monster visible.")
	invisible_monster.show_floating_label("-1", Color.RED)
	_expect(
			_label_count(level) == before_load + 4,
			"An invisible monster should show with see-invisible.")
	player.remove_property(see_property)

	# The turn manager's perception is optional: party visibility falls back
	# to a perception bound to the entity's board.
	universe.turn_manager = null
	_expect(
			universe.is_entity_visible_to_party(monster),
			"Party visibility should work without a turn manager.")
	monster.show_floating_label("CRITICAL")
	_expect(
			_label_count(level) == before_load + 5,
			"A visible monster should show labels without a turn manager.")
	universe.turn_manager = turn_manager

	# Entities in a non-active level never show, playable or not.
	var other_level: Level = Level.new()
	add_child(other_level)
	var other_board: Board = Board.new()
	other_level.add_child(other_board)
	other_level.board = other_board
	var other_monster: Entity = _make_entity(other_level, false)
	other_board.place(other_monster, Vector2i.RIGHT)
	var other_player: Entity = _make_entity(other_level, true)
	other_board.place(other_player, Vector2i.ZERO)
	other_monster.show_floating_label("MISSED")
	other_player.show_floating_label("MISSED")
	_expect(
			_label_count(other_level) == 0,
			"Entities in a non-active level should not show floating labels.")

	_expect(
			Universe.of(monster) == universe,
			"Entities should resolve their universe without a universe ancestor.")
	Journal.speaker = null
	universe.free()
	turn_manager.free()
	other_level.free()
	level.free()


func _label_count(the_level: Level) -> int:
	var result: int = 0
	for child: Node in the_level.get_children():
		if child is FloatingLabel:
			result += 1
	return result


func _make_entity(the_level: Level, playable: bool) -> Entity:
	var entity: Entity = Entity.new()
	entity.is_playable = playable
	the_level.add_child(entity)
	return entity


func _grant_property(entity: Entity, property_id: StringName) -> PropertyData:
	var property: PropertyData = PropertyData.new()
	property.id = property_id
	property.name = String(property_id).capitalize()
	entity.add_property(property)
	return property


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
