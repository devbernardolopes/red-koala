extends Node

## Thrown glass flasks: STR-based break chance, floor/wall decals, entity
## impact effects through the shared drink path, and no breakage outside
## throws. Rolls run on Dice.rng, seeded per case.

var failures: PackedStringArray = []
var _level: Level = null
var _board: Board = null
var _actions: EntityActions = null
var _potion_data: ConsumableData = null
var _main_hand: AnatomyData = null
var _right_hand: AnatomyData = null
var _created_entities: Array[Entity] = []
var _created_flasks: Array[GlassFlask] = []
var _flask_scene: PackedScene = null


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_main_hand = load(
			"res://resources/bodyparts/shared/main_hand.tres") as AnatomyData
	_right_hand = load(
			"res://resources/bodyparts/flesh/right_hand.tres") as AnatomyData
	_potion_data = load(
			"res://resources/items/potions/potion_of_speed.tres") as ConsumableData
	_flask_scene = load(
			"res://scenes/items/tools/glass_flask.tscn") as PackedScene
	_expect(_main_hand != null and _right_hand != null and _potion_data != null
			and _flask_scene != null,
			"Flask throw test content should load.")
	if _main_hand and _right_hand and _potion_data and _flask_scene:
		_level = Level.new()
		_board = Board.new()
		_board.name = "Board"
		_level.add_child(_board)
		var items_node: Node2D = Node2D.new()
		items_node.name = "Items"
		_level.add_child(items_node)
		var decals_node: Node2D = Node2D.new()
		decals_node.name = "Decals"
		_level.add_child(decals_node)
		add_child(_level)
		_level.ensure_references()
		_actions = EntityActions.new()
		add_child(_actions)
		_test_break_chance()
		_test_strong_never_and_always()
		await _test_break_on_floor()
		_test_break_rate()
		_test_break_on_block()
		await _test_break_on_entity()
		_test_unbroken_then_drink()
		_test_drop_never_breaks()

	if is_instance_valid(_actions):
		_actions.free()
	if is_instance_valid(_level):
		_level.free()
	for entity: Entity in _created_entities:
		if is_instance_valid(entity):
			entity.free()
	for flask: GlassFlask in _created_flasks:
		if is_instance_valid(flask):
			flask.free()
	Journal.speaker = null
	if failures.is_empty():
		print("Flask throw tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _test_break_chance() -> void:
	var actor9: Entity = _make_entity("Nine", Vector2i(0, 0), 9)
	var actor10: Entity = _make_entity("Ten", Vector2i(2, 0), 10)
	var actor25: Entity = _make_entity("Mid", Vector2i(4, 0), 25)
	var actor40: Entity = _make_entity("Max", Vector2i(6, 0), 40)
	var actor50: Entity = _make_entity("Over", Vector2i(8, 0), 50)
	_expect(Throwing.flask_break_chance(actor9) == 0.0,
			"STR 9 should never break a flask.")
	_expect(Throwing.flask_break_chance(actor10) == 0.5,
			"STR 10 should break half the time.")
	_expect(Throwing.flask_break_chance(actor25) == 0.75,
			"STR 25 should break three quarters of the time.")
	_expect(Throwing.flask_break_chance(actor40) == 1.0
			and Throwing.flask_break_chance(actor50) == 1.0,
			"STR 40 and above should always break.")
	var chances: Array[float] = [
		Throwing.flask_break_chance(actor9),
		Throwing.flask_break_chance(actor10),
		Throwing.flask_break_chance(actor25),
		Throwing.flask_break_chance(actor40),
		Throwing.flask_break_chance(actor50),
	]
	var monotonic: bool = true
	for index: int in range(1, chances.size()):
		monotonic = monotonic and chances[index] >= chances[index - 1]
	_expect(monotonic, "Break chance should rise monotonically with STR.")
	var flask: GlassFlask = _make_flask(_potion_data)
	_expect(Throwing.can_break(flask)
			and not Throwing.can_break(_make_plain_item()),
			"Only glass flasks should qualify to break.")


func _test_strong_never_and_always() -> void:
	# STR 9 never breaks, over many seeded throws.
	Dice.seed_rng(777)
	var weak: Entity = _make_entity("Weak", Vector2i(0, 20), 9)
	var any_broken: bool = false
	for _throw_index: int in 20:
		var flask: GlassFlask = _make_flask(_potion_data)
		weak.inventory = [flask]
		_begin(weak)
		_actions.throw_item(weak, flask, Vector2i(3, 20))
		any_broken = any_broken or not _board.get_elements_at(
				Vector2i(3, 20)).has(flask)
	_expect(not any_broken,
			"STR 9 should never break a flask over 20 throws.")
	# STR 40 always breaks.
	Dice.seed_rng(777)
	var strong: Entity = _make_entity("Strong", Vector2i(0, 40), 40)
	var always_flask: GlassFlask = _make_flask(_potion_data)
	strong.inventory = [always_flask]
	_begin(strong)
	_actions.throw_item(strong, always_flask, Vector2i(3, 40))
	_expect(not _board.get_elements_at(Vector2i(3, 40)).has(always_flask),
			"STR 40 should always break a flask on the floor.")


func _test_break_on_floor() -> void:
	Dice.seed_rng(4242)
	var actor: Entity = _make_entity("Thrower", Vector2i(0, 60), 40)
	var full_flask: GlassFlask = _make_flask(_potion_data)
	var liquid_color: Color = full_flask.liquid_color
	actor.inventory = [full_flask]
	_begin(actor)
	Journal.clear()
	_expect(_actions.throw_item(actor, full_flask, Vector2i(3, 60)),
			"Throwing a full flask at STR 40 should succeed.")
	var shards: GlassShards = _shards_at(Vector2i(3, 60))
	var spilled: SpilledLiquid = _spilled_at(Vector2i(3, 60))
	_expect(not _board.get_elements_at(Vector2i(3, 60)).has(full_flask)
			and shards != null
			and shards.get_parent() == _level.decals_node
			and _board.get_elements_at(Vector2i(3, 60)).has(shards),
			"A broken full flask should leave registered shards under "
			+ "the decals node at the landing tile.")
	_expect(spilled != null
			and spilled.get_parent() == _level.decals_node
			and _board.get_elements_at(Vector2i(3, 60)).has(spilled)
			and spilled.color == liquid_color
			and spilled.polygon != null
			and spilled.polygon.color == liquid_color,
			"A full flask should spill liquid tinted with its colour.")
	_expect(_journal_has("broke"),
			"A floor break should be journaled.")
	await get_tree().process_frame
	_expect(not is_instance_valid(full_flask),
			"The broken flask node should be freed after landing.")
	# Empty flask: shards only, no spill.
	var empty_flask: GlassFlask = _make_flask()
	actor.inventory = [empty_flask]
	_board.place(actor, Vector2i(0, 80))
	_begin(actor)
	Journal.clear()
	_expect(_actions.throw_item(actor, empty_flask, Vector2i(3, 80)),
			"Throwing an empty flask should succeed.")
	_expect(_shards_at(Vector2i(3, 80)) != null
			and _spilled_at(Vector2i(3, 80)) == null,
			"An empty broken flask should leave shards but no spill.")


func _test_break_rate() -> void:
	Dice.seed_rng(424242)
	var actor: Entity = _make_entity("Coinflip", Vector2i(0, 100), 10)
	var broken_count: int = 0
	for _throw_index: int in 100:
		var flask: GlassFlask = _make_flask(_potion_data)
		actor.inventory = [flask]
		_begin(actor)
		_actions.throw_item(actor, flask, Vector2i(3, 100))
		if not _board.get_elements_at(Vector2i(3, 100)).has(flask):
			broken_count += 1
	_expect(broken_count >= 30 and broken_count <= 70,
			"STR 10 should break roughly half the time, got %d/100."
			% broken_count)


func _test_break_on_block() -> void:
	Dice.seed_rng(5)
	var actor: Entity = _make_entity("WallTosser", Vector2i(0, 240), 40)
	var crate: Crate = Crate.new()
	crate.pushable = true
	crate.walkable = false
	_level.add_child(crate)
	_board.place(crate, Vector2i(1, 240))
	var flask: GlassFlask = _make_flask(_potion_data)
	actor.inventory = [flask]
	_begin(actor)
	Journal.clear()
	_expect(_actions.throw_item(actor, flask, Vector2i(3, 240)),
			"Throwing a flask at a block should succeed.")
	_expect(not _board.get_elements_at(Vector2i(0, 240)).has(flask)
			and _shards_at(Vector2i(0, 240)) != null
			and _spilled_at(Vector2i(0, 240)) != null
			and _journal_has("broke"),
			"A flask breaking on a block should leave decals on the "
			+ "tile before the block.")


func _test_break_on_entity() -> void:
	Dice.seed_rng(99)
	var actor: Entity = _make_entity("Thrower", Vector2i(0, 120), 40)
	var target: Entity = _make_entity("Target", Vector2i(2, 120), 10)
	target.max_hit_points = 50
	target.hit_points = 50
	var flask: GlassFlask = _make_flask(_potion_data)
	actor.inventory = [flask]
	_begin(actor)
	Journal.clear()
	_expect(_actions.throw_item(actor, flask, Vector2i(4, 120)),
			"Throwing a full flask at a creature should succeed.")
	_expect(not _board.get_elements_at(Vector2i(2, 120)).has(flask)
			and _shards_at(Vector2i(2, 120)) == null
			and _spilled_at(Vector2i(2, 120)) == null,
			"An entity break should leave no decals and no flask behind.")
	_expect(target.hit_points == 50 and not target.is_dead,
			"A flask impact should deal no damage.")
	_expect(target.has_property_id(&"quickness")
			and target.active_transient_effects.size() == 1,
			"The hit creature should gain the flask's contents.")
	_expect(_journal_has("broke on") and _journal_has("was affected"),
			"An entity break should journal the break and the effect.")
	_expect(not _journal_has("drank") and not flask.mystic_known,
			"A thrown flask impact should neither journal a drink nor "
			+ "reveal the modifier.")
	# Twin comparison: a direct drink applies the same contents.
	var twin: Entity = _make_entity("Twin", Vector2i(0, 140), 10)
	var twin_flask: GlassFlask = _make_flask(_potion_data)
	twin.inventory = [twin_flask]
	twin.is_playable = true
	_begin(twin)
	Journal.clear()
	var twin_drunk: bool = _actions.drink(twin, twin_flask)
	var target_effect: Variant = (
			target.active_transient_effects[0].get("effect")
			if target.active_transient_effects.size() == 1 else null)
	var twin_effect: Variant = (
			twin.active_transient_effects[0].get("effect")
			if twin.active_transient_effects.size() == 1 else null)
	_expect(twin_drunk
			and twin.has_property_id(&"quickness")
			and twin.active_transient_effects.size() == 1
			and target_effect != null and target_effect == twin_effect,
			"Impact application should match a direct drink on a twin.")
	_expect(
			not Journal.entries.is_empty()
			and Journal.entries[0].contains(
					"drank the %s" % _potion_data.name)
			and twin_flask.mystic_known,
			"A direct drink should journal the drink (naming the liquid "
			+ "still inside) and reveal the modifier.")
	# Empty flask on an entity: just breaks, nothing applies.
	Dice.seed_rng(99)
	var actor_two: Entity = _make_entity("ThrowerTwo", Vector2i(0, 160), 40)
	var target_two: Entity = _make_entity("Bystander", Vector2i(2, 160), 10)
	var empty_flask: GlassFlask = _make_flask()
	actor_two.inventory = [empty_flask]
	_begin(actor_two)
	Journal.clear()
	_actions.throw_item(actor_two, empty_flask, Vector2i(4, 160))
	_expect(not target_two.has_property_id(&"quickness")
			and _journal_has("broke on")
			and not _journal_has("was affected"),
			"An empty flask hitting a creature should just break.")
	# impact_effect_chance honored: a duplicated potion with 0 chance.
	var no_impact_data: ConsumableData = (
			_potion_data.duplicate() as ConsumableData)
	no_impact_data.impact_effect_chance = 0.0
	Dice.seed_rng(99)
	var actor_three: Entity = _make_entity("ThrowerThree", Vector2i(0, 180),
			40)
	var target_three: Entity = _make_entity("Lucky", Vector2i(2, 180), 10)
	var dud_flask: GlassFlask = _make_flask(no_impact_data)
	actor_three.inventory = [dud_flask]
	_begin(actor_three)
	Journal.clear()
	_actions.throw_item(actor_three, dud_flask, Vector2i(4, 180))
	_expect(not _board.get_elements_at(Vector2i(2, 180)).has(dud_flask)
			and not target_three.has_property_id(&"quickness")
			and _journal_has("broke on")
			and not _journal_has("was affected"),
			"Zero impact chance should break without applying contents.")


func _test_unbroken_then_drink() -> void:
	Dice.seed_rng(7)
	var actor: Entity = _make_entity("Thirsty", Vector2i(0, 200), 9)
	var crate: Crate = Crate.new()
	crate.pushable = true
	crate.walkable = false
	_level.add_child(crate)
	_board.place(crate, Vector2i(1, 200))
	var flask: GlassFlask = _make_flask(_potion_data)
	actor.inventory = [flask]
	_begin(actor)
	Journal.clear()
	_expect(_actions.throw_item(actor, flask, Vector2i(3, 200)),
			"Throwing at a block should succeed.")
	_expect(_board.get_origin(flask) == Vector2i(0, 200)
			and flask.liquid_amount == 100,
			"An unbroken flask should land at the thrower's feet, still "
			+ "full.")
	_begin(actor)
	_expect(_actions.drink(actor, flask)
			and actor.has_property_id(&"quickness")
			and flask.liquid_amount == 0,
			"The landed flask should still be drinkable afterwards.")


func _test_drop_never_breaks() -> void:
	Dice.seed_rng(7)
	var actor: Entity = _make_entity("Clumsy", Vector2i(0, 220), 40)
	var flask: GlassFlask = _make_flask(_potion_data)
	actor.inventory = [flask]
	_begin(actor)
	Journal.clear()
	_expect(_actions.drop(actor, flask),
			"Dropping a carried flask should succeed.")
	_expect(_board.get_origin(flask) == Vector2i(0, 220)
			and flask.liquid_amount == 100
			and _shards_at(Vector2i(0, 220)) == null
			and not _journal_has("broke"),
			"Dropping a flask should never break it.")


func _make_entity(entity_name: String, origin: Vector2i,
		strength: int) -> Entity:
	var race: RaceData = RaceData.new()
	race.body = BodyData.new()
	var parts: Array[AnatomyData] = [_main_hand, _right_hand]
	race.body.anatomy = parts
	# Uncapped scores clamp at HARD_MAX 30 in Entity, so raise the test
	# race caps to let STR 40/50 actors really have those scores.
	race.ability_caps = AbilityScores.new()
	for code: StringName in AbilityScores.CODES:
		race.ability_caps.set_score(code, 50)
	var abilities: AbilityScores = AbilityScores.new()
	abilities.strength = strength
	var entity_data: EntityData = EntityData.new()
	entity_data.race = race
	entity_data.base_abilities = abilities
	var entity: Entity = Entity.new()
	entity.data = entity_data
	entity.display_name = entity_name
	entity.max_hit_points = 50
	entity.hit_points = 50
	_level.add_child(entity)
	_board.place(entity, origin)
	_created_entities.append(entity)
	return entity


func _make_flask(liquid_data: ConsumableData = null) -> GlassFlask:
	var flask: GlassFlask = _flask_scene.instantiate() as GlassFlask
	if liquid_data:
		flask.data = liquid_data
	_level.items_node.add_child(flask)
	_created_flasks.append(flask)
	return flask


func _make_plain_item() -> Item:
	var item: Item = Item.new()
	item.data = ItemData.new()
	_level.items_node.add_child(item)
	return item


func _begin(actor: Entity) -> void:
	_actions.begin_turn(actor)
	_actions.board = _board


func _shards_at(tile: Vector2i) -> GlassShards:
	for element: Base in _board.get_elements_at(tile):
		if element is GlassShards:
			return element as GlassShards
	return null


func _spilled_at(tile: Vector2i) -> SpilledLiquid:
	for element: Base in _board.get_elements_at(tile):
		if element is SpilledLiquid:
			return element as SpilledLiquid
	return null


func _journal_has(text: String) -> bool:
	for entry: String in Journal.entries:
		if entry.to_lower().contains(text.to_lower()):
			return true
	return false


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
