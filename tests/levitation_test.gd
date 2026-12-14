extends Node

## Levitation: behaves like flight (FLY mode, contact immunity, hover) but
## cannot reach ground items. Flight wins when both properties are present.
## Ground refusals are loud and free; automatic pickups skip silently.

var failures: PackedStringArray = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_levitation()
	if failures.is_empty():
		print("Levitation tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _test_levitation() -> void:
	var universe: Universe = Universe.new()
	var level: Level = Level.new()
	add_child(level)
	var board: Board = Board.new()
	level.add_child(board)
	level.board = board

	var actor: Entity = _make_entity(level, true)
	board.place(actor, Vector2i.RIGHT)
	universe.party = [actor]
	universe.active_level = level
	universe.current_player_entity = actor
	Journal.clear()
	Journal.speaker = actor

	var token_data: ItemData = ItemData.new()
	token_data.name = "Token"
	token_data.id = &"token"
	var ground_item: Item = _make_item(level, token_data)
	board.place(ground_item, Vector2i(1, 0))
	var ground_flask: GlassFlask = _make_flask()
	var flask_data: ConsumableData = ConsumableData.new()
	flask_data.name = "Draught"
	ground_flask.data = flask_data
	level.add_child(ground_flask)
	board.place(ground_flask, Vector2i(1, 0))
	var ground_book: Item = _make_item(level, BookData.new())
	board.place(ground_book, Vector2i(1, 0))

	var actions: EntityActions = EntityActions.new()
	actions.perception = Perception.new(board)
	actions.begin_turn(actor)

	var levitation: PropertyData = _grant_property(actor, &"levitation")
	_expect(
			actor.is_levitating and not actor.is_flying,
			"The levitation property should set is_levitating.")
	_expect(
			actor.get_move_mode() == Helper.MoveMode.FLY,
			"A levitator should move as FLY.")
	_expect(
			(actor.get_contact_flags() & 2) != 0,
			"A levitator should carry the flying contact flag.")
	_expect(
			not actor.can_reach_ground(),
			"A levitator should not reach the ground.")
	_expect(
			actor.get_visual()._hover_enabled[VisualAnimator.Hover.FLYING],
			"A levitator should hover on the flying channel.")

	var lava: TerrainData = load("res://resources/terrain/lava.tres") as TerrainData
	_expect(lava != null, "Lava terrain should load.")
	if lava:
		var lava_effect: TerrainEffect = lava.effects[0] as TerrainEffect
		_expect(
				lava_effect != null and not lava_effect.is_harmful_to(actor),
				"Lava should not harm a levitator.")
		var walker: Entity = _make_entity(level, false)
		board.place(walker, Vector2i(3, 0))
		_expect(
				lava_effect != null and lava_effect.is_harmful_to(walker),
				"Lava should still harm a walker.")

	_expect(
			not actions.take(actor, ground_item),
			"A levitator taking a ground item should be refused.")
	_expect(
			not actions.has_acted(),
			"A refused ground take should spend no turn.")
	_expect(
			_label_count(level) == 1 and _journal_has_cant_reach(),
			"A refused take should label CAN'T REACH and journal it.")
	_expect(
			board.get_elements_at(Vector2i(1, 0)).has(ground_item)
			and not actor.inventory.has(ground_item),
			"A refused item should stay on the ground.")

	_expect(
			not actions.drink(actor, ground_flask),
			"A levitator drinking from the ground should be refused.")
	_expect(
			not actions.has_acted()
			and _label_count(level) == 2,
			"A refused ground drink should be free and labelled.")

	_expect(
			not actions.read(actor, ground_book),
			"A levitator reading from the ground should be refused.")
	_expect(
			not actions.has_acted()
			and _label_count(level) == 3,
			"A refused ground read should be free and labelled.")

	# Dropping stays allowed while levitating.
	var carried: Item = _make_item(level, token_data)
	actor.take_items([carried])
	_expect(
			actions.drop(actor, carried),
			"A levitator should still drop carried items.")
	_expect(actions.has_acted(), "Dropping should spend the turn as usual.")
	board.unregister(carried)
	carried.free()

	# Inventory drink and read still work while levitating.
	Journal.clear()
	var labels_before_inventory: int = _label_count(level)
	actions.begin_turn(actor)
	var carried_flask: GlassFlask = _make_flask()
	carried_flask.data = ConsumableData.new()
	level.add_child(carried_flask)
	actor.take_items([carried_flask])
	_expect(
			actions.drink(actor, carried_flask),
			"A levitator should drink from its own inventory.")
	_expect(
			_label_count(level) == labels_before_inventory,
			"An inventory drink should show no refusal label.")
	actions.begin_turn(actor)
	var literacy: SkillData = load(
			"res://resources/skills/literacy.tres") as SkillData
	actor.skills[literacy] = 1
	var carried_book: Item = _make_item(level, BookData.new())
	actor.take_items([carried_book])
	_expect(
			actions.read(actor, carried_book),
			"A levitator should read from its own inventory.")

	# Automatic pickups skip silently: no take, no label, no journal.
	Journal.clear()
	actions.begin_turn(actor)
	actor.auto_take = [token_data]
	var silent_labels: int = _label_count(level)
	actions.move(actor, Vector2i.LEFT)
	actions.begin_turn(actor)
	actions.move(actor, Vector2i.RIGHT)
	_expect(
			board.get_origin(actor) == Vector2i.RIGHT
			and not actor.inventory.has(ground_item),
			"A levitator moving over an item should not auto-take it.")
	_expect(
			_label_count(level) == silent_labels
			and Journal.entries.is_empty(),
			"Auto-take skips should be silent.")

	actions.begin_turn(actor)
	var slot: AnatomyData = load(
			"res://resources/bodyparts/shared/main_hand.tres") as AnatomyData
	actor.pending_auto_slot_actions = [{
		"slot": slot,
		"identity": actor.make_item_stack_identity(ground_item),
		"origin": Vector2i.RIGHT,
		"phase": &"take",
	}]
	_expect(
			not actions.perform_pending_auto_slot_action(actor),
			"A pending take phase should not run for a levitator.")
	_expect(
			actor.pending_auto_slot_actions.is_empty()
			and not actor.inventory.has(ground_item)
			and _label_count(level) == silent_labels
			and Journal.entries.is_empty(),
			"A pending take phase should drop silently.")

	# Flight wins over levitation: reach returns, one hover channel only.
	var flight: PropertyData = _grant_property(actor, &"flight")
	_expect(
			actor.is_flying and not actor.is_levitating,
			"Flight should win over levitation.")
	_expect(
			actor.can_reach_ground()
			and actor.get_move_mode() == Helper.MoveMode.FLY,
			"A flying levitator should reach the ground and fly.")
	_expect(
			actor.get_visual()._hover_enabled[VisualAnimator.Hover.FLYING],
			"Flight plus levitation should hover once on the flying channel.")
	board.place(actor, Vector2i.RIGHT)
	actions.begin_turn(actor)
	_expect(
			actions.take(actor, ground_item),
			"With flight, the levitator should take ground items again.")
	_expect(
			actor.inventory.has(ground_item),
			"The taken item should end up carried.")

	# Losing flight restores pure levitation at runtime.
	actor.remove_property(flight)
	_expect(
			actor.is_levitating and not actor.is_flying
			and not actor.can_reach_ground(),
			"Losing flight should restore levitation and its reach limit.")
	actor.remove_property(levitation)
	_expect(
			not actor.is_levitating
			and actor.get_move_mode() == Helper.MoveMode.WALK
			and actor.can_reach_ground(),
			"Losing levitation should return to walking and reaching.")

	Journal.speaker = null
	actions.free()
	universe.free()
	level.free()


func _journal_has_cant_reach() -> bool:
	for entry: String in Journal.entries:
		if entry.to_lower().contains("can't reach"):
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
	# Take-capable body: levitation is tested in isolation from the
	# CAN'T TAKE gate, which a bodiless entity would now always trip. The
	# authored eyes part likewise keeps inventory reads past the NO EYES
	# gate, so only levitation itself refuses ground reads here.
	var hand: AnatomyData = AnatomyData.new()
	hand.id = &"test_hand"
	hand.can_take_items = true
	hand.can_throw_items = true
	var eyes: AnatomyData = load(
			"res://resources/bodyparts/flesh/eyes.tres") as AnatomyData
	var body: BodyData = BodyData.new()
	body.anatomy = [hand]
	if eyes:
		body.anatomy.append(eyes)
	var race: RaceData = RaceData.new()
	race.body = body
	var abilities: AbilityScores = AbilityScores.new()
	abilities.set_score(&"STR", 10)
	var entity_data: EntityData = EntityData.new()
	entity_data.race = race
	entity_data.base_abilities = abilities
	entity.data = entity_data
	the_level.add_child(entity)
	return entity


func _make_flask() -> GlassFlask:
	var flask_scene: PackedScene = load(
			"res://scenes/items/tools/glass_flask.tscn") as PackedScene
	return flask_scene.instantiate() as GlassFlask


func _make_item(the_level: Level, item_data: ItemData) -> Item:
	var item: Item = Item.new()
	item.data = item_data
	the_level.add_child(item)
	return item


func _grant_property(entity: Entity, property_id: StringName) -> PropertyData:
	var property: PropertyData = PropertyData.new()
	property.id = property_id
	property.name = String(property_id).capitalize()
	entity.add_property(property)
	return property


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
