extends Node

## Teleport pads: a blocked destination leaves the element on the source
## pad. Entities get BLOCKED feedback and a journal line for the move they
## already spent; crates and items stay quietly.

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
			"The step onto a blocked pad should spend exactly one action.")
	_expect(
			board.get_origin(actor) == Vector2i.RIGHT,
			"The actor should stay on the source pad when blocked.")
	_expect(
			_label_count(level) == 1,
			"A blocked entity should show one BLOCKED label.")
	_expect(
			_journal_has_blocked(),
			"A blocked entity should journal the blocked portal.")
	var journal_after_blocked: int = Journal.entries.size()

	_expect(
			not pad_b.teleport(crate),
			"A crate teleporting onto an occupied pad should be refused.")
	_expect(
			board.get_origin(crate) == Vector2i(3, 0),
			"A refused crate should stay where it was.")
	_expect(
			_label_count(level) == 1 and Journal.entries.size() == journal_after_blocked,
			"A refused crate should show no label and no journal line.")

	_expect(
			not pad_a.teleport(item),
			"An item teleporting onto a blocked pad should be refused.")
	_expect(
			board.get_origin(item) == Vector2i.RIGHT,
			"A refused item should stay on the source pad.")
	_expect(
			_label_count(level) == 1 and Journal.entries.size() == journal_after_blocked,
			"A refused item should show no label and no journal line.")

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
	board.sync_from_position(actor)
	_expect(
			board.get_origin(actor) == Vector2i(3, 0),
			"With the crate gone, the pad should teleport as before.")
	_expect(
			_label_count(level) == 1,
			"A successful teleport should show no BLOCKED label.")
	_expect(
			not _journal_has_blocked(),
			"A successful teleport should not journal a block.")
	Journal.clear()

	# A walkable item on the destination does not block.
	board.move_element(item, Vector2i(3, 0))
	board.place(actor, Vector2i.RIGHT)
	_expect(
			pad_a.teleport(actor),
			"A walkable item on the destination should not block.")
	board.sync_from_position(actor)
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
	_expect(
			_label_count(level) == labels_before_inactive
			and Journal.entries.size() == journal_before_inactive,
			"An inactive pad should give no BLOCKED feedback.")
	pad_a.active = true
	Journal.clear()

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

	# Multi-tile movers land on the origin the board derives from the
	# destination position, and that footprint is what gets checked.
	board.unregister(wall)
	wall.free()
	var big: Entity = _make_entity(level, false)
	big.tile_size = 2
	board.place(big, Vector2i(0, 3))
	var expected_origin: Vector2i = Board.world_to_origin(
			pad_b.position, big.tile_size)
	_expect(
			pad_a.can_teleport(big),
			"A free two-tile destination should accept a big entity.")
	_expect(
			pad_a.teleport(big),
			"A big entity should teleport onto a free destination.")
	board.sync_from_position(big)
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
