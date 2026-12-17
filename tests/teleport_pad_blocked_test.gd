extends Node

## Teleport pads are explicit-use only: stepping, pushing or dropping onto a
## pad just rests there. [method EntityActions.use_teleport_pad] teleports a
## playable entity standing on the pad; a blocked destination refuses for
## free with BLOCKED feedback, a success spends one action, and inactive
## pads give no feedback at all.

var failures: PackedStringArray = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_blocked_teleport_pad()
	if failures.is_empty():
		print("Teleport pad blocked tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _test_blocked_teleport_pad() -> void:
	var universe: Universe = Universe.new()
	var level: Level = Level.new()
	add_child(level)
	var board: Board = Board.new()
	level.add_child(board)
	level.board = board

	var actor: Entity = _make_entity(level, true)
	board.place(actor, Vector2i.ZERO)
	var pad_a: TeleportPad = _make_pad(level, board, Vector2i.RIGHT)
	var pad_b: TeleportPad = _make_pad(level, board, Vector2i(3, 0))
	pad_a.destination = pad_b
	pad_b.destination = pad_a
	var crate: Crate = Crate.new()
	crate.walkable = false
	level.add_child(crate)
	board.place(crate, Vector2i(3, 0))
	var item: Item = _make_item(level)
	board.place(item, Vector2i.RIGHT)

	universe.party = [actor]
	universe.active_level = level
	universe.current_player_entity = actor
	Journal.clear()
	Journal.speaker = actor

	var actions: EntityActions = EntityActions.new()
	actions.perception = Perception.new(board)
	actions.begin_turn(actor)

	_expect(
			not pad_a.can_teleport(actor),
			"A crate on the destination pad should block teleporting.")
	_expect(
			actions.move(actor, Vector2i.RIGHT),
			"Stepping onto the source pad should still spend the move.")
	_expect(
			actions.has_acted(),
			"The step onto the pad should spend exactly one action.")
	_expect(
			board.get_origin(actor) == Vector2i.RIGHT,
			"The actor should rest on the source pad when arriving.")
	_expect(
			_label_count(level) == 0,
			"Arriving on a pad should show no BLOCKED label.")
	_expect(
			not _journal_has_blocked(),
			"Arriving on a pad should not journal a block.")

	# Using the blocked pad refuses for free, with the BLOCKED feedback.
	actions.begin_turn(actor)
	_expect(
			not actions.use_teleport_pad(actor, pad_a),
			"Using a blocked pad should be refused.")
	_expect(
			not actions.has_acted(),
			"A blocked pad should spend no turn.")
	_expect(
			board.get_origin(actor) == Vector2i.RIGHT,
			"A blocked use should leave the actor on the source pad.")
	_expect(
			_label_count(level) == 1,
			"A blocked pad use should show one BLOCKED label.")
	_expect(
			_journal_has_blocked(),
			"A blocked pad use should journal the blocked portal.")
	var journal_after_blocked: int = Journal.entries.size()
	var labels_after_blocked: int = _label_count(level)

	_expect(
			not pad_b.teleport(crate),
			"A crate teleporting onto an occupied pad should be refused.")
	_expect(
			board.get_origin(crate) == Vector2i(3, 0),
			"A refused crate should stay where it was.")
	_expect(
			_label_count(level) == labels_after_blocked
			and Journal.entries.size() == journal_after_blocked,
			"A refused crate should show no label and no journal line.")

	_expect(
			not pad_a.teleport(item),
			"An item teleporting onto a blocked pad should be refused.")
	_expect(
			board.get_origin(item) == Vector2i.RIGHT,
			"A refused item should stay on the source pad.")
	_expect(
			_label_count(level) == labels_after_blocked
			and Journal.entries.size() == journal_after_blocked,
			"A refused item should show no label and no journal line.")

	# With the crate gone, stepping back onto the pad still rests there;
	# only the explicit use teleports, spending exactly one action.
	Journal.clear()
	board.move_element(crate, Vector2i(5, 0))
	actions.begin_turn(actor)
	_expect(
			actions.move(actor, Vector2i.LEFT),
			"The actor should step back off the source pad.")
	actions.begin_turn(actor)
	_expect(
			actions.move(actor, Vector2i.RIGHT),
			"The actor should step onto the source pad again.")
	_expect(
			board.get_origin(actor) == Vector2i.RIGHT,
			"The actor should rest on the source pad instead of teleporting.")
	actions.begin_turn(actor)
	_expect(
			actions.use_teleport_pad(actor, pad_a),
			"Using the free pad should teleport the actor.")
	_expect(
			actions.has_acted()
			and actions.last_cost == TurnManager.ACTION_COST,
			"A successful pad use should spend exactly one action.")
	_expect(
			board.get_origin(actor) == Vector2i(3, 0),
			"The actor should arrive on the destination pad.")
	_expect(
			_label_count(level) == labels_after_blocked,
			"A successful pad use should show no BLOCKED label.")
	_expect(
			not _journal_has_blocked(),
			"A successful pad use should not journal a block.")
	Journal.clear()

	# A dropped item rests on the pad it lands on. It starts unparented, as
	# a carried item would be.
	var dropped_item: Item = Item.new()
	var dropped_data: ItemData = ItemData.new()
	dropped_data.name = "Token"
	dropped_item.data = dropped_data
	actor.inventory.append(dropped_item)
	actions.begin_turn(actor)
	_expect(
			actions.drop(actor, dropped_item),
			"Dropping an item while standing on a pad should succeed.")
	_expect(
			board.get_origin(dropped_item) == Vector2i(3, 0),
			"A dropped item should rest on the pad, never teleport.")

	# A walkable item on the destination does not block.
	board.move_element(item, Vector2i(3, 0))
	board.place(actor, Vector2i.RIGHT)
	actions.begin_turn(actor)
	_expect(
			actions.use_teleport_pad(actor, pad_a),
			"A walkable item on the destination should not block use.")
	_expect(
			board.get_origin(actor) == Vector2i(3, 0),
			"The actor should arrive sharing the destination with the item.")

	# Inactive source pads are inert: no teleport and no BLOCKED feedback,
	# even for an entity that would otherwise be refused.
	board.move_element(crate, Vector2i(3, 0))
	board.place(actor, Vector2i.RIGHT)
	pad_a.active = false
	var labels_before_inactive: int = _label_count(level)
	var journal_before_inactive: int = Journal.entries.size()
	_expect(
			not pad_a.can_teleport(actor),
			"An inactive source pad should not teleport.")
	_expect(
			not pad_a.teleport(actor),
			"An inactive source pad should refuse to teleport.")
	actions.begin_turn(actor)
	_expect(
			not actions.use_teleport_pad(actor, pad_a)
			and not actions.has_acted(),
			"Using an inactive pad should refuse and spend nothing.")
	_expect(
			_label_count(level) == labels_before_inactive
			and Journal.entries.size() == journal_before_inactive,
			"An inactive pad should give no BLOCKED feedback.")
	pad_a.active = true
	Journal.clear()

	# A pushed crate rests on the pad it lands on.
	var pad_e: TeleportPad = _make_pad(level, board, Vector2i(2, 4))
	var pad_f: TeleportPad = _make_pad(level, board, Vector2i(5, 4))
	pad_e.destination = pad_f
	pad_f.destination = pad_e
	var pushed_crate: Crate = Crate.new()
	pushed_crate.walkable = false
	pushed_crate.pushable = true
	level.add_child(pushed_crate)
	board.place(pushed_crate, Vector2i(1, 4))
	board.place(actor, Vector2i(0, 4))
	actions.begin_turn(actor)
	_expect(
			actions.move(actor, Vector2i.RIGHT),
			"Pushing a crate should spend the move.")
	_expect(
			board.get_origin(pushed_crate) == Vector2i(2, 4),
			"A pushed crate should rest on the pad, never teleport.")

	# Move modes follow the entity: phasing passes a wall, walking does not.
	var wall: Wall = Wall.new()
	wall.walkable = false
	level.add_child(wall)
	board.move_element(crate, Vector2i(6, 0))
	board.move_element(item, Vector2i(6, 1))
	board.place(wall, Vector2i(3, 0))
	var walker: Entity = _make_entity(level, false)
	board.place(walker, Vector2i(0, 2))
	var phasing: Entity = _make_entity(level, false)
	phasing.is_phasing = true
	board.place(phasing, Vector2i(2, 2))
	_expect(
			not pad_a.can_teleport(walker),
			"A wall on the destination should block a walker.")
	_expect(
			pad_a.can_teleport(phasing),
			"A wall on the destination should not block a phasing entity.")

	# Non-playable entities rest on pads and cannot use them.
	var pad_c: TeleportPad = _make_pad(level, board, Vector2i(1, 2))
	var pad_d: TeleportPad = _make_pad(level, board, Vector2i(4, 2))
	pad_c.destination = pad_d
	pad_d.destination = pad_c
	actions.begin_turn(walker)
	_expect(
			actions.move(walker, Vector2i.RIGHT),
			"A non-playable entity should step onto a pad.")
	_expect(
			board.get_origin(walker) == Vector2i(1, 2),
			"A non-playable entity should rest on the pad.")
	_expect(
			pad_c.can_teleport(walker),
			"The destination is free for the non-playable entity.")
	actions.begin_turn(walker)
	_expect(
			not actions.use_teleport_pad(walker, pad_c)
			and not actions.has_acted(),
			"Only playable entities can use pads.")
	_expect(
			board.get_origin(walker) == Vector2i(1, 2),
			"A refused non-playable entity should stay on the pad.")

	# Multi-tile movers land on the origin the board derives from the
	# destination position, and that footprint is what gets checked.
	board.unregister(wall)
	wall.free()
	var big: Entity = _make_entity(level, true)
	big.tile_size = 2
	board.place(big, Vector2i.RIGHT)
	var expected_origin: Vector2i = Board.world_to_origin(
			pad_b.position, big.tile_size)
	_expect(
			pad_a.can_teleport(big),
			"A free two-tile destination should accept a big entity.")
	actions.begin_turn(big)
	_expect(
			actions.use_teleport_pad(big, pad_a),
			"A big playable entity should use a free pad.")
	_expect(
			board.get_origin(big) == expected_origin,
			"A big entity should land on the board-derived origin.")

	Journal.speaker = null
	actions.free()
	universe.free()
	level.free()


func _journal_has_blocked() -> bool:
	for entry: String in Journal.entries:
		if entry.to_lower().contains("blocked"):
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


func _make_pad(the_level: Level, the_board: Board, origin: Vector2i) -> TeleportPad:
	var pad: TeleportPad = TeleportPad.new()
	the_level.add_child(pad)
	the_board.place(pad, origin)
	return pad


func _make_item(the_level: Level) -> Item:
	var item: Item = Item.new()
	var item_data: ItemData = ItemData.new()
	item_data.name = "Token"
	item.data = item_data
	the_level.add_child(item)
	return item


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
