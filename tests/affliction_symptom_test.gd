extends Node

## Affliction symptom tests: spawn, damage and transient effects at
## probability 1.0, journal gating, and a lethal poison symptom expiring
## inside the turn loop without skipping the next actor.

## The real set_active_player drives HUD updates this bare test universe
## has no HUD for; the turn loop only needs the assignment it skips.
class SymptomTestUniverse:
	extends Universe

	func set_active_player(_entity: Entity) -> void:
		pass


var failures: PackedStringArray = []
var _turn_victim: Entity = null
var _turn_victim_died_count: int = 0

var _floor_terrain: TerrainData = null
var _poison: ResistanceData = null
var _flight: PropertyData = null
var _louse_scene: PackedScene = null

var _level: Level = null
var _board: Board = null
var _entities_node: Node2D = null
var _actions: EntityActions = null
var _universe: Universe = null
var _turn_manager: TurnManager = null


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_floor_terrain = load(
			"res://resources/terrain/dungeon_floor.tres") as TerrainData
	_poison = load("res://resources/resistances/poison.tres") as ResistanceData
	_flight = load("res://resources/properties/flight.tres") as PropertyData
	_louse_scene = load(
			"res://scenes/entities/insects/giant_louse.tscn") as PackedScene
	_expect(_floor_terrain != null and _poison != null and _flight != null
			and _louse_scene != null,
			"Floor, poison, flight and the louse scene should load.")
	if _floor_terrain and _poison and _flight and _louse_scene:
		_test_spawn_symptom()
		_test_damage_symptom_generic_journal()
		_test_transient_symptom_expires()
		_test_nonplayable_triggers_silently()
		_test_probability_gate()
		_test_lethal_symptom_in_turn_loop()
	_report_and_finish()


func _test_spawn_symptom() -> void:
	_setup_world()
	_fill_floor(Rect2i(-4, -4, 9, 9))
	var hero: Entity = _place_entity("Hero", Vector2i.ZERO, true)
	_observe_from(hero)

	var entry: SpawnEntry = SpawnEntry.new()
	entry.scene = _louse_scene
	var spec: SpawnSpec = SpawnSpec.new()
	spec.entries = [entry]
	spec.min_count = 2
	spec.max_count = 2
	var spawn_effect: SpawnCreaturesEffect = SpawnCreaturesEffect.new()
	spawn_effect.spec = spec
	var affliction: AfflictionData = _make_affliction(&"test_nits", "Nits",
			_make_symptom(spawn_effect, 1.0, "Lice crawl out of %s!"))
	_expect(hero.add_affliction(affliction) == Entity.AfflictResult.ADDED,
			"The hero should accept the test affliction.")

	var before: int = _board.get_entities().size()
	Journal.clear()
	_actions.tick_afflictions(hero)
	_expect(_board.get_entities().size() == before + 2,
			"The spawn symptom should create two entities.")
	var spawned_louse_count: int = 0
	for entity: Entity in _board.get_entities():
		if entity != hero:
			spawned_louse_count += 1
	_expect(spawned_louse_count == 2,
			"Both spawned entities should be new board entities.")
	_expect(Journal.entries.has("Lice crawl out of Hero!"),
			"The custom symptom message should substitute the entity name: %s"
			% str(Journal.entries))
	_teardown_world()


func _test_damage_symptom_generic_journal() -> void:
	_setup_world()
	_fill_floor(Rect2i(-2, -2, 5, 5))
	var hero: Entity = _place_entity("Hero", Vector2i.ZERO, true)
	_observe_from(hero)
	var affliction: AfflictionData = _make_affliction(
			&"test_poison", "Test Poison",
			_make_symptom(_make_damage_effect(1, 4, 2), 1.0, ""))
	hero.add_affliction(affliction)

	Dice.seed_rng(11)
	Journal.clear()
	_actions.tick_afflictions(hero)
	_expect(hero.hit_points < 50,
			"The damage symptom should hurt the afflicted hero.")
	_expect(Journal.entries.has("Hero suffers from Test Poison."),
			"An empty symptom message should fall back to a generic line: %s"
			% str(Journal.entries))
	_teardown_world()


func _test_transient_symptom_expires() -> void:
	_setup_world()
	_fill_floor(Rect2i(-2, -2, 5, 5))
	var hero: Entity = _place_entity("Hero", Vector2i.ZERO, true)
	_observe_from(hero)

	var transient: TransientEffectData = TransientEffectData.new()
	transient.properties = [_flight]
	transient.probability = 1.0
	transient.min_turns = 2
	transient.max_turns = 2
	var transient_effect: TransientSymptomEffect = TransientSymptomEffect.new()
	transient_effect.effects = [transient]
	var affliction: AfflictionData = _make_affliction(&"test_wings", "Wings",
			_make_symptom(transient_effect, 1.0, "%s sprouts wings!"))
	hero.add_affliction(affliction)

	Journal.clear()
	_actions.tick_afflictions(hero)
	_expect(hero.has_property_id(&"flight"),
			"The transient symptom should grant its property.")
	_expect(hero.get_active_transient_effects().size() == 1,
			"The transient symptom should leave one active effect.")
	_expect(Journal.entries.has("Hero sprouts wings!"),
			"The transient symptom should journal its message.")

	hero.tick_transient_effects()
	_expect(hero.has_property_id(&"flight")
			and int(hero.get_active_transient_effects()[0]["turns_remaining"]) == 2,
			"A fresh transient effect should skip its first tick.")
	hero.tick_transient_effects()
	_expect(hero.has_property_id(&"flight")
			and int(hero.get_active_transient_effects()[0]["turns_remaining"]) == 1,
			"The transient effect should count down while granting flight.")
	hero.tick_transient_effects()
	_expect(not hero.has_property_id(&"flight")
			and hero.get_active_transient_effects().is_empty(),
			"The transient effect should expire after its duration.")
	_teardown_world()


func _test_nonplayable_triggers_silently() -> void:
	_setup_world()
	_fill_floor(Rect2i(-2, -2, 5, 5))
	var hero: Entity = _place_entity("Hero", Vector2i(2, 2), true)
	_observe_from(hero)
	var monster: Entity = _place_entity("Louse", Vector2i.ZERO, false)
	var affliction: AfflictionData = _make_affliction(
			&"test_poison", "Test Poison",
			_make_symptom(_make_damage_effect(1, 4, 2), 1.0,
					"The poison burns %s!"))
	monster.add_affliction(affliction)

	Journal.clear()
	_actions.tick_afflictions(monster)
	_expect(monster.hit_points < 50,
			"A non-playable entity's symptom should still trigger its effect.")
	_expect(Journal.entries.is_empty(),
			"A non-playable entity's symptom should journal nothing: %s"
			% str(Journal.entries))
	_teardown_world()


func _test_probability_gate() -> void:
	_setup_world()
	_fill_floor(Rect2i(-2, -2, 5, 5))
	var hero: Entity = _place_entity("Hero", Vector2i.ZERO, true)
	_observe_from(hero)
	var affliction: AfflictionData = _make_affliction(
			&"test_poison", "Test Poison",
			_make_symptom(_make_damage_effect(1, 4, 20), 0.01, ""))
	hero.add_affliction(affliction)

	seed(7001)
	Journal.clear()
	_actions.tick_afflictions(hero)
	_expect(hero.hit_points == 50,
			"A failed probability roll should leave the hero untouched.")
	_expect(Journal.entries.is_empty(),
			"A failed probability roll should journal nothing.")
	_teardown_world()


func _test_lethal_symptom_in_turn_loop() -> void:
	_setup_world()
	_fill_floor(Rect2i(-4, -4, 9, 9))
	var hero: Entity = _place_entity("Hero", Vector2i(3, 0), true)
	_observe_from(hero)
	var victim: Entity = _place_entity("Victim", Vector2i(-3, 0), false)
	var bystander: Entity = _place_entity("Bystander", Vector2i(0, 3), false)
	victim.total_speed = 20.0
	hero.total_speed = 10.0
	bystander.total_speed = 5.0
	victim.hit_points = 5
	var affliction: AfflictionData = _make_affliction(
			&"test_poison", "Test Poison",
			_make_symptom(_make_damage_effect(1, 1, 50), 1.0,
					"The poison burns %s!"))
	_expect(victim.add_affliction(affliction) == Entity.AfflictResult.ADDED,
			"The victim should accept the lethal test poison.")
	_turn_victim = victim
	_turn_victim_died_count = 0
	victim.died.connect(_on_turn_victim_died)

	_universe.levels[&"test"] = _level
	_turn_manager.instant = true
	Journal.clear()
	_turn_manager.start()
	_expect(victim.is_dead,
			"The lethal symptom should kill its actor after its action.")
	_expect(not _turn_manager.actors.has(victim),
			"The dead actor should be unregistered from the turn manager "
			+ "(died_count=%d, actors=%d)."
			% [_turn_victim_died_count, _turn_manager.actors.size()])
	_expect(_turn_manager.current_actor == hero,
			"The next actor should be the hero, not skipped or repeated.")
	_expect(_turn_manager.state == TurnManager.State.PLAYER,
			"The loop should stop at the hero's playable turn.")
	_expect(hero.energy == 10,
			"The hero should not have spent energy yet.")
	_expect(bystander.energy == 5,
			"The bystander should not have acted out of turn.")
	var symptom_journaled: bool = false
	for line: String in Journal.entries:
		symptom_journaled = symptom_journaled or line.contains("poison burns")
	_expect(not symptom_journaled,
			"A non-playable victim's lethal symptom should stay silent.")
	_teardown_world()


func _on_turn_victim_died(_source: Entity) -> void:
	_turn_victim_died_count += 1
	if is_instance_valid(_turn_victim):
		_turn_manager.unregister_actor(_turn_victim)


func _setup_world() -> void:
	_level = Level.new()
	_board = Board.new()
	_board.name = "Board"
	_level.add_child(_board)
	_entities_node = Node2D.new()
	_entities_node.name = "Entities"
	_level.add_child(_entities_node)
	add_child(_level)
	_level.ensure_references()
	_actions = EntityActions.new()
	add_child(_actions)
	_actions.board = _board
	_turn_manager = TurnManager.new()
	_turn_manager.perception = Perception.new(_board)
	_actions.perception = _turn_manager.perception
	_universe = SymptomTestUniverse.new()
	_universe.turn_manager = _turn_manager
	_universe.active_level = _level
	_turn_manager.universe = _universe
	_turn_manager.actions = _actions
	_actions.universe = _universe


func _teardown_world() -> void:
	Journal.speaker = null
	Journal.clear()
	if is_instance_valid(_actions):
		_actions.free()
	_actions = null
	if is_instance_valid(_universe):
		_universe.free()
	_universe = null
	if is_instance_valid(_turn_manager):
		_turn_manager.free()
	_turn_manager = null
	if is_instance_valid(_level):
		_level.free()
	_level = null
	_board = null
	_entities_node = null


func _observe_from(observer: Entity) -> void:
	_universe.party = [observer]
	_universe.current_player_entity = observer


func _fill_floor(rect: Rect2i) -> void:
	for x: int in range(rect.position.x, rect.end.x):
		for y: int in range(rect.position.y, rect.end.y):
			_board.set_terrain(Vector2i(x, y), _floor_terrain)


func _place_entity(entity_display_name: String, origin: Vector2i,
		playable: bool) -> Entity:
	var entity: Entity = Entity.new()
	entity.display_name = entity_display_name
	entity.walkable = false
	entity.is_playable = playable
	_entities_node.add_child(entity)
	_board.place(entity, origin)
	entity.max_hit_points = 50
	entity.hit_points = 50
	return entity


func _report_and_finish() -> void:
	if failures.is_empty():
		print("Affliction symptom tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _make_affliction(affliction_id: StringName,
		affliction_display_name: String,
		symptom: AfflictionSymptom) -> AfflictionData:
	var affliction: AfflictionData = AfflictionData.new()
	affliction.id = affliction_id
	affliction.name = affliction_display_name
	if symptom:
		affliction.symptoms = [symptom]
	return affliction


func _make_symptom(effect: SymptomEffect, probability_value: float,
		message: String) -> AfflictionSymptom:
	var symptom: AfflictionSymptom = AfflictionSymptom.new()
	symptom.probability = probability_value
	if effect:
		symptom.effects = [effect]
	symptom.journal_message = message
	return symptom


func _make_damage_effect(dice_count: int, dice_sides: int,
		bonus_value: int) -> DamageSymptomEffect:
	var effect: DamageSymptomEffect = DamageSymptomEffect.new()
	effect.damage_type = _poison
	effect.dice_count = dice_count
	effect.dice_sides = dice_sides
	effect.bonus = bonus_value
	return effect


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
