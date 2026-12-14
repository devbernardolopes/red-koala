extends Node

## Take gates: an entity needs a body part with can_take_items to take at
## all (CAN'T TAKE), and a single item far too heavy for its carry capacity
## is refused (TOO HEAVY). Refusals are loud and free for explicit takes,
## and silent for automatic pickups.

var failures: PackedStringArray = []
var _authored_heavy: ItemData = null


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_take_gates()
	if failures.is_empty():
		print("Take gate tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _test_take_gates() -> void:
	_authored_heavy = load(
			"res://resources/items/weapons/titan_sword.tres") as ItemData
	_expect(_authored_heavy != null, "Authored heavy item should load.")
	if not _authored_heavy:
		return

	var universe: Universe = Universe.new()
	var level: Level = Level.new()
	add_child(level)
	var board: Board = Board.new()
	level.add_child(board)
	level.board = board

	var capable: Entity = _make_entity(level, true)
	board.place(capable, Vector2i(0, 0))
	universe.party = [capable]
	universe.active_level = level
	universe.current_player_entity = capable
	Journal.clear()
	Journal.speaker = capable

	var actions: EntityActions = EntityActions.new()
	actions.perception = Perception.new(board)

	# Anatomy capability helpers, including the bodiless case.
	var incapable: Entity = _make_entity(level, false)
	board.place(incapable, Vector2i(2, 0))
	var bodiless: Entity = Entity.new()
	bodiless.is_playable = true
	level.add_child(bodiless)
	_expect(capable.can_take() and capable.can_throw(),
			"A body with the flags should be able to take and throw.")
	_expect(not incapable.can_take() and not incapable.can_throw(),
			"A body without the flags should neither take nor throw.")
	_expect(not bodiless.can_take() and not bodiless.can_throw(),
			"An entity without a body should neither take nor throw.")

	# Encumbrance gate units: threshold derived from the authored ratio and
	# this actor's own capacity, never a hardcoded weight.
	var just_under_actor: Entity = _make_entity(level, true)
	board.place(just_under_actor, Vector2i(4, 0))
	var just_under_threshold: float = (
			Encumbrance.TOO_HEAVY_RATIO * just_under_actor.get_carry_capacity())
	var just_under_data: ItemData = _weighted_data(just_under_threshold - 1.0)
	var just_under_item: Item = _make_item(level, just_under_data)
	board.place(just_under_item, Vector2i(4, 0))
	var heavy_actor: Entity = _make_entity(level, true)
	board.place(heavy_actor, Vector2i(6, 0))
	var heavy_threshold: float = (
			Encumbrance.TOO_HEAVY_RATIO * heavy_actor.get_carry_capacity())
	var heavy_data: ItemData = _weighted_data(heavy_threshold + 1.0)
	var heavy_item: Item = _make_item(level, heavy_data)
	board.place(heavy_item, Vector2i(6, 0))
	var dataless_item: Item = Item.new()
	level.add_child(dataless_item)
	_expect(not Encumbrance.is_too_heavy(just_under_actor, just_under_item),
			"An item just under the threshold should not be too heavy.")
	_expect(Encumbrance.is_too_heavy(heavy_actor, heavy_item),
			"An item over the threshold should be too heavy.")
	_expect(not Encumbrance.is_too_heavy(bodiless, heavy_item),
			"Zero carry capacity should skip the too-heavy check.")
	_expect(not Encumbrance.is_too_heavy(capable, dataless_item),
			"An item without item data should not be too heavy.")

	# A take-capable entity takes a light item: turn spent, item carried.
	var light_data: ItemData = _weighted_data(1.0)
	var light_item: Item = _make_item(level, light_data)
	board.place(light_item, Vector2i(0, 0))
	actions.begin_turn(capable)
	Journal.clear()
	var labels_before: int = _label_count(level)
	_expect(actions.take(capable, light_item),
			"A take-capable entity should take a light item.")
	_expect(actions.has_acted(), "A successful take should spend the turn.")
	_expect(capable.inventory.has(light_item)
			and not board.get_elements_at(Vector2i(0, 0)).has(light_item),
			"A taken item should leave the ground and be carried.")
	_expect(_label_count(level) == labels_before
			and _journal_has("took"),
			"A successful take should journal and show no refusal label.")

	# Entity.take_items itself stays ungated.
	var ungated_item: Item = _make_item(level, _weighted_data(1.0))
	_expect(not incapable.take_items([ungated_item]).is_empty()
			and incapable.inventory.has(ungated_item),
			"Entity.take_items should stay ungated.")

	# No take-capable part: CAN'T TAKE, no turn spent, item stays put.
	var incapable_data: ItemData = _weighted_data(1.0)
	var incapable_item: Item = _make_item(level, incapable_data)
	board.place(incapable_item, Vector2i(2, 0))
	actions.begin_turn(incapable)
	Journal.clear()
	labels_before = _label_count(level)
	_expect(not actions.take(incapable, incapable_item),
			"An entity without a take part should be refused.")
	_expect(not actions.has_acted(),
			"A CAN'T TAKE refusal should spend no turn.")
	_expect(not incapable.inventory.has(incapable_item)
			and board.get_elements_at(Vector2i(2, 0)).has(incapable_item),
			"A refused item should stay on the ground.")
	_expect(_label_count(level) == labels_before + 1
			and _last_label_text(level) == "CAN'T TAKE"
			and _journal_has("can't take"),
			"A CAN'T TAKE refusal should label and journal it.")

	# Just under the threshold is taken.
	actions.begin_turn(just_under_actor)
	Journal.clear()
	labels_before = _label_count(level)
	_expect(actions.take(just_under_actor, just_under_item),
			"An item just under the threshold should be taken.")
	_expect(actions.has_acted()
			and just_under_actor.inventory.has(just_under_item)
			and _label_count(level) == labels_before,
			"A just-under take should spend the turn without a refusal.")

	# Over the threshold: TOO HEAVY, no turn spent, item stays put.
	actions.begin_turn(heavy_actor)
	Journal.clear()
	labels_before = _label_count(level)
	_expect(not actions.take(heavy_actor, heavy_item),
			"An item too heavy for the actor should be refused.")
	_expect(not actions.has_acted(),
			"A TOO HEAVY refusal should spend no turn.")
	_expect(not heavy_actor.inventory.has(heavy_item)
			and board.get_elements_at(Vector2i(6, 0)).has(heavy_item),
			"A too-heavy item should stay on the ground.")
	_expect(_label_count(level) == labels_before + 1
			and _last_label_text(level) == "TOO HEAVY"
			and _journal_has("too heavy"),
			"A TOO HEAVY refusal should label and journal it.")

	# CAN'T TAKE wins over CAN'T REACH for a levitating entity with no
	# take-capable part.
	var levitating_actor: Entity = _make_entity(level, false)
	board.place(levitating_actor, Vector2i(8, 0))
	var levitating_data: ItemData = _weighted_data(1.0)
	var levitating_item: Item = _make_item(level, levitating_data)
	board.place(levitating_item, Vector2i(8, 0))
	levitating_actor.add_property(_make_property(&"levitation"))
	_expect(levitating_actor.is_levitating
			and not levitating_actor.can_reach_ground()
			and not levitating_actor.can_take(),
			"The levitating test actor should hover without a take part.")
	actions.begin_turn(levitating_actor)
	Journal.clear()
	labels_before = _label_count(level)
	_expect(not actions.take(levitating_actor, levitating_item),
			"A levitating entity without a take part should be refused.")
	_expect(not actions.has_acted()
			and _last_label_text(level) == "CAN'T TAKE"
			and _journal_has("can't take")
			and not _journal_has("can't reach"),
			"A levitating entity without a take part should get CAN'T TAKE.")

	# Automatic pickups skip silently for both refusal kinds.
	incapable.auto_take = [incapable_data]
	board.place(incapable, Vector2i(3, 0))
	actions.begin_turn(incapable)
	Journal.clear()
	var silent_labels: int = _label_count(level)
	_expect(actions.move(incapable, Vector2i.LEFT),
			"Moving onto an auto-take item should succeed.")
	_expect(board.get_origin(incapable) == Vector2i(2, 0)
			and not incapable.inventory.has(incapable_item)
			and board.get_elements_at(Vector2i(2, 0)).has(incapable_item)
			and _label_count(level) == silent_labels
			and Journal.entries.is_empty(),
			"Auto-take should skip silently without a take part.")

	heavy_actor.auto_take = [heavy_data]
	board.place(heavy_actor, Vector2i(7, 0))
	actions.begin_turn(heavy_actor)
	Journal.clear()
	silent_labels = _label_count(level)
	_expect(actions.move(heavy_actor, Vector2i.LEFT),
			"Moving onto a heavy auto-take item should succeed.")
	_expect(board.get_origin(heavy_actor) == Vector2i(6, 0)
			and not heavy_actor.inventory.has(heavy_item)
			and board.get_elements_at(Vector2i(6, 0)).has(heavy_item)
			and _label_count(level) == silent_labels
			and Journal.entries.is_empty(),
			"Auto-take should skip silently when too heavy.")

	# Queued auto-slot takes drop silently for both refusal kinds.
	var incapable_slot: AnatomyData = incapable.get_body().anatomy[0]
	incapable.pending_auto_slot_actions = [{
		"slot": incapable_slot,
		"identity": incapable.make_item_stack_identity(incapable_item),
		"origin": Vector2i(2, 0),
		"phase": &"take",
	}]
	actions.begin_turn(incapable)
	Journal.clear()
	silent_labels = _label_count(level)
	_expect(not actions.perform_pending_auto_slot_action(incapable),
			"A queued take should not run without a take part.")
	_expect(incapable.pending_auto_slot_actions.is_empty()
			and not incapable.inventory.has(incapable_item)
			and _label_count(level) == silent_labels
			and Journal.entries.is_empty(),
			"A queued take should drop silently without a take part.")

	var heavy_slot: AnatomyData = heavy_actor.get_body().anatomy[0]
	heavy_actor.pending_auto_slot_actions = [{
		"slot": heavy_slot,
		"identity": heavy_actor.make_item_stack_identity(heavy_item),
		"origin": Vector2i(6, 0),
		"phase": &"take",
	}]
	actions.begin_turn(heavy_actor)
	Journal.clear()
	silent_labels = _label_count(level)
	_expect(not actions.perform_pending_auto_slot_action(heavy_actor),
			"A queued take should not run when too heavy.")
	_expect(heavy_actor.pending_auto_slot_actions.is_empty()
			and not heavy_actor.inventory.has(heavy_item)
			and _label_count(level) == silent_labels
			and Journal.entries.is_empty(),
			"A queued take should drop silently when too heavy.")

	_setup_schedule_case(actions, board, level, true, true, 1.0,
			Vector2i(10, 0), true)
	_setup_schedule_case(actions, board, level, false, true, 1.0,
			Vector2i(12, 0), false)
	_setup_schedule_case(actions, board, level, true, true,
			heavy_threshold + 1.0, Vector2i(14, 0), false)

	Journal.speaker = null
	actions.free()
	universe.free()
	level.free()


## Scheduling gate: a remembered auto-slot identity on the actor's tile
## schedules a take only when the actor can take and the stack is not too
## heavy. The positive case keeps the fixture honest.
func _setup_schedule_case(actions: EntityActions, board: Board,
		the_level: Level, can_take_flag: bool, auto_equip_flag: bool,
		weight_kg: float, tile: Vector2i, should_schedule: bool) -> void:
	var actor: Entity = _make_entity(the_level, can_take_flag,
			auto_equip_flag)
	board.place(actor, tile)
	var item: Item = _make_item(the_level, _weighted_data(weight_kg))
	board.place(item, tile)
	var slot: AnatomyData = actor.get_body().anatomy[0]
	actor.last_equipped_item_identities[slot] = (
			actor.make_item_stack_identity(item))
	actions._schedule_auto_slot_actions(actor)
	_expect(actor.pending_auto_slot_actions.size() == (1 if should_schedule else 0),
			"Scheduling should match expectation at %s." % str(tile))


func _weighted_data(weight_kg: float) -> ItemData:
	var result: ItemData = _authored_heavy.duplicate() as ItemData
	result.weight = weight_kg
	return result


func _make_entity(the_level: Level, can_take_flag: bool,
		auto_equip_flag: bool = false) -> Entity:
	var entity: Entity = Entity.new()
	entity.walkable = false
	entity.is_playable = true
	var part: AnatomyData = AnatomyData.new()
	part.id = &"test_part"
	part.can_take_items = can_take_flag
	part.can_throw_items = can_take_flag
	part.auto_take_and_equip_last_equipped = auto_equip_flag
	var body: BodyData = BodyData.new()
	body.anatomy = [part]
	var race: RaceData = RaceData.new()
	race.body = body
	var abilities: AbilityScores = AbilityScores.new()
	abilities.strength = 10
	var entity_data: EntityData = EntityData.new()
	entity_data.race = race
	entity_data.base_abilities = abilities
	entity.data = entity_data
	the_level.add_child(entity)
	return entity


func _make_item(the_level: Level, item_data: ItemData) -> Item:
	var item: Item = Item.new()
	item.data = item_data
	the_level.add_child(item)
	return item


func _make_property(property_id: StringName) -> PropertyData:
	var property: PropertyData = PropertyData.new()
	property.id = property_id
	property.name = String(property_id).capitalize()
	return property


func _label_count(the_level: Level) -> int:
	var result: int = 0
	for child: Node in the_level.get_children():
		if child is FloatingLabel:
			result += 1
	return result


func _last_label_text(the_level: Level) -> String:
	var result: String = ""
	for child: Node in the_level.get_children():
		if child is FloatingLabel:
			var label: Label = child.get_node_or_null("Label") as Label
			if label:
				result = label.text
	return result


func _journal_has(text: String) -> bool:
	for entry: String in Journal.entries:
		if entry.to_lower().contains(text.to_lower()):
			return true
	return false


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
