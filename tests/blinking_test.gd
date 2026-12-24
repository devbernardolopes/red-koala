extends Node

## Blinking: the Blink through choice appears for a blinking actor facing a
## closed or locked door no larger than the actor, along an orthogonal
## adjacency only. Using it crosses the door for one action, or spends the
## action blocked when the far footprint is occupied.

var failures: PackedStringArray = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_blinking()
	if failures.is_empty():
		print("Blinking tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _test_blinking() -> void:
	var universe: Universe = Universe.new()
	var level: Level = Level.new()
	add_child(level)
	var board: Board = Board.new()
	level.add_child(board)
	level.board = board

	var actor: Entity = _make_entity(level, true)
	board.place(actor, Vector2i(1, 1))
	var door: Door = _make_door(level, board, Vector2i(2, 1))
	var crate: Crate = Crate.new()
	crate.walkable = false
	level.add_child(crate)
	board.place(crate, Vector2i(6, 1))

	var actions: EntityActions = EntityActions.new()
	actions.perception = Perception.new(board)
	var turn_manager: TurnManager = TurnManager.new()
	turn_manager.actions = actions
	universe.turn_manager = turn_manager
	universe.party = [actor]
	universe.active_level = level
	universe.current_player_entity = actor
	Journal.clear()
	Journal.speaker = actor

	_expect(
			_metas(door.get_interaction_choices(actor)) == [&"open", &"info"],
			"Without blinking, a closed door should only offer Open and Info.")

	var blinking: PropertyData = _grant_property(actor, &"blinking")
	_expect(
			_metas(door.get_interaction_choices(actor)) == [&"open", &"blink", &"info"],
			"With blinking, Blink through should follow Open.")

	board.place(actor, Vector2i(1, 2))
	_expect(
			_metas(door.get_interaction_choices(actor)) == [&"open", &"info"],
			"A diagonal actor should not be offered Blink through.")
	board.place(actor, Vector2i(1, 1))

	actions.begin_turn(actor)
	_expect(
			actions.interact_with_object(actor, door, Door.ACTION_BLINK),
			"Blinking through a closed door should perform.")
	_expect(
			actions.has_acted()
			and board.get_origin(actor) == Vector2i(3, 1),
			"The actor should land past the door for one action.")
	_expect(
			_journal_has("blinked through"),
			"A successful blink should journal the blink.")
	_expect(
			_label_count(level) == 0,
			"A successful blink should show no BLOCKED label.")

	Journal.clear()
	board.place(actor, Vector2i(1, 1))
	board.move_element(crate, Vector2i(3, 1))
	actions.begin_turn(actor)
	_expect(
			actions.interact_with_object(actor, door, Door.ACTION_BLINK),
			"A blocked blink should still count as performed.")
	_expect(
			actions.has_acted()
			and board.get_origin(actor) == Vector2i(1, 1),
			"A blocked blink should spend the action and stay put.")
	_expect(
			_label_count(level) == 1 and _journal_has("blocked blinking"),
			"A blocked blink should label BLOCKED and journal the block.")

	board.move_element(crate, Vector2i(6, 1))
	actions.begin_turn(actor)
	_expect(
			actions.blink(actor, door),
			"Calling blink directly should cross the door.")
	_expect(
			board.get_origin(actor) == Vector2i(3, 1),
			"A direct blink should land past the door.")
	board.place(actor, Vector2i(1, 1))
	actions.begin_turn(actor)
	_expect(
			door.perform_interaction(actor, Door.ACTION_BLINK),
			"Door interaction should route blinking through the actions.")
	_expect(
			actions.has_acted()
			and board.get_origin(actor) == Vector2i(3, 1),
			"A door-routed blink should land past the door and spend it.")

	board.place(actor, Vector2i(1, 1))
	door.perform_interaction(actor, Door.ACTION_OPEN)
	_expect(
			_metas(door.get_interaction_choices(actor)) == [&"close", &"info"],
			"An open door should not offer Blink through.")
	actions.begin_turn(actor)
	_expect(
			not actions.blink(actor, door) and not actions.has_acted(),
			"Blinking through an open door should refuse for free.")
	door.perform_interaction(actor, Door.ACTION_CLOSE)

	door.allows_blinking = false
	_expect(
			not door.get_interaction_choices(actor).is_empty()
			and not _metas(door.get_interaction_choices(actor)).has(&"blink"),
			"A door that disallows blinking should not offer it.")
	door.allows_blinking = true

	door.wall.visible = true
	_expect(
			door.get_interaction_choices(actor).is_empty(),
			"A wall-concealed door should offer nothing, blink included.")
	door.wall.visible = false

	var big_door: Door = _make_door(level, board, Vector2i(2, 3), 2)
	board.place(actor, Vector2i(1, 3))
	_expect(
			not big_door.can_blink_through(actor),
			"A 1x1 actor should not blink through a 2x2 door.")
	_expect(
			not _metas(big_door.get_interaction_choices(actor)).has(&"blink"),
			"A 2x2 door should not offer Blink through to a 1x1 actor.")
	var big: Entity = _make_entity(level, false)
	big.tile_size = 2
	big.add_property(blinking)
	board.place(big, Vector2i(0, 3))
	_expect(
			big_door.can_blink_through(big),
			"A size-2 creature should be able to blink through a 2x2 door.")
	actions.begin_turn(big)
	_expect(
			actions.blink(big, big_door),
			"A size-2 creature should blink through the 2x2 door.")
	_expect(
			board.get_origin(big) == Vector2i(4, 3),
			"A size-2 blink should land its whole footprint past the door.")

	var locked_door: Door = _make_door(level, board, Vector2i(2, 6), 1, true)
	board.place(actor, Vector2i(1, 6))
	_expect(
			_metas(locked_door.get_interaction_choices(actor)) == [&"blink", &"info"],
			"A keyless actor facing a locked door should only get Blink and Info.")
	actions.begin_turn(actor)
	_expect(
			actions.interact_with_object(actor, locked_door, Door.ACTION_BLINK),
			"Blinking through a locked door should perform.")
	_expect(
			board.get_origin(actor) == Vector2i(3, 6),
			"The actor should land past the locked door.")

	actor.remove_property(blinking)
	Journal.speaker = null
	actions.free()
	turn_manager.free()
	universe.free()
	level.free()


func _metas(choices: Array[Dictionary]) -> Array[StringName]:
	var result: Array[StringName] = []
	for choice: Dictionary in choices:
		result.append(choice.get("meta") as StringName)
	return result


func _journal_has(text: String) -> bool:
	for entry: String in Journal.entries:
		if entry.to_lower().contains(text):
			return true
	return false


func _label_count(the_level: Level) -> int:
	var result: int = 0
	for child: Node in the_level.get_children():
		if child is FloatingLabel:
			result += 1
	return result


func _make_entity(the_level: Level, playable: bool) -> Entity:
	var entity: Entity = Entity.new()
	entity.walkable = false
	entity.is_playable = playable
	the_level.add_child(entity)
	return entity


func _make_door(the_level: Level, the_board: Board, origin: Vector2i,
		door_size: int = 1, locked: bool = false) -> Door:
	var door: Door = Door.new()
	var wall: Wall = Wall.new()
	wall.name = "Wall"
	door.add_child(wall)
	door.tile_size = door_size
	if locked:
		door.lock_data = LockData.new()
	the_level.add_child(door)
	door.wall.visible = false
	the_board.place(door, origin)
	return door


func _grant_property(entity: Entity, property_id: StringName) -> PropertyData:
	var property: PropertyData = PropertyData.new()
	property.id = property_id
	property.name = String(property_id).capitalize()
	entity.add_property(property)
	return property


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
