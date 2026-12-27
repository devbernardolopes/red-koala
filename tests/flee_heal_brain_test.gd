extends Node

## Phase-1 brain pieces: blackboard senses/memory injected by
## BrainComponent, the coward brain (flee_if_afraid + heal_if_hurt
## subtrees over a wander fallback), fear fleeing its remembered attacker
## ahead of healing, and potion healing with fallthrough when no source
## can heal. Expectations derive from the authored fear property, healing
## potion and coward tree resources.

var failures: PackedStringArray = []

var _human_race: RaceData = null
var _base_abilities: AbilityScores = null
var _fear: PropertyData = null
var _healing_potion: ConsumableData = null
var _coward_tree: BehaviorTree = null

var _level: Level = null
var _board: Board = null
var _actions: EntityActions = null
var _perception: Perception = null


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_human_race = load(
			"res://resources/races/human.tres") as RaceData
	_fear = load(
			"res://resources/properties/fear.tres") as PropertyData
	_healing_potion = load(
			"res://resources/items/potions/potion_of_healing.tres"
	) as ConsumableData
	_coward_tree = load(
			"res://ai/brains/coward.tres") as BehaviorTree
	_expect(_human_race != null and _fear != null
			and _healing_potion != null and _coward_tree != null,
			"Fear/heal brain content should load.")
	if (_human_race and _fear and _healing_potion and _coward_tree):
		_base_abilities = AbilityScores.new()
		for code: StringName in AbilityScores.CODES:
			_base_abilities.set_score(code, 10)
		await _test_fear_flees_attacker_before_healing()
		await _test_heal_drinks_potion_when_hurt()
		await _test_no_healing_source_falls_through()
		await _test_senses_and_memory_injected()
	_report_and_finish()


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _report_and_finish() -> void:
	if failures.is_empty():
		print("Flee/heal brain tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


## A feared neutral coward hit by a FRIEND attacker (visible hostiles
## empty for neutrals) flees the remembered attacker — ahead of drinking
## its potion, even while badly hurt.
func _test_fear_flees_attacker_before_healing() -> void:
	_setup_world()
	var coward: Entity = _place_brain_actor("Coward", Vector2i(0, 0))
	coward.hit_points = 10
	var flask: GlassFlask = _make_healing_flask()
	coward.inventory = [flask]
	var attacker: Entity = _place_target("Hero", Vector2i(2, 0))
	coward.add_property(_fear)
	_expect(coward.has_property_id(&"fear"),
			"The fear fixture should actually fear the coward.")
	coward.take_damage(1, attacker)
	coward.hit_points = 10
	var distance_before: int = Board.footprint_distance(
			_board.get_origin(coward), coward.tile_size,
			_board.get_origin(attacker), attacker.tile_size)
	await _settle_brain(coward)
	_begin_turn(coward)
	Journal.clear()
	_brain_turn(coward)
	var distance: int = Board.footprint_distance(
			_board.get_origin(coward), coward.tile_size,
			_board.get_origin(attacker), attacker.tile_size)
	_expect(_board.get_origin(coward) != Vector2i(0, 0)
			and distance > distance_before,
			"A feared coward should step away from its attacker, "
			+ "origin=%s distance=%d (was %d)."
			% [str(_board.get_origin(coward)), distance, distance_before])
	_expect(coward.hit_points == 10 and flask.liquid_amount == 100,
			"Fleeing should outrank healing: hp=%d liquid=%d."
			% [coward.hit_points, flask.liquid_amount])
	_expect(_actions.has_acted(),
			"The flee step should spend the coward's action.")
	_teardown_world()


## A hurt coward without fear drinks its healing potion through the
## action layer.
func _test_heal_drinks_potion_when_hurt() -> void:
	_setup_world()
	var coward: Entity = _place_brain_actor("Coward", Vector2i(0, 0))
	coward.hit_points = 10
	var flask: GlassFlask = _make_healing_flask()
	coward.inventory = [flask]
	await _settle_brain(coward)
	_begin_turn(coward)
	Journal.clear()
	_brain_turn(coward)
	_expect(coward.hit_points > 10,
			"A hurt coward should drink and heal, hp=%d."
			% coward.hit_points)
	_expect(flask.liquid_amount == 0,
			"The drunk potion flask should be empty, liquid=%d."
			% flask.liquid_amount)
	_teardown_world()


## With no usable healing source the heal branch fails and the brain
## falls through to its fallback instead of stalling the turn.
func _test_no_healing_source_falls_through() -> void:
	_setup_world()
	var coward: Entity = _place_brain_actor("Coward", Vector2i(0, 0))
	coward.hit_points = 10
	await _settle_brain(coward)
	_begin_turn(coward)
	Journal.clear()
	_brain_turn(coward)
	_expect(_actions.has_acted(),
			"The fallback (wander/wait) should still spend the action.")
	_expect(coward.hit_points == 10,
			"No source should heal, hp=%d." % coward.hit_points)
	_teardown_world()


## Foundation senses: one visible-entities pass feeds both lists; turn,
## self/home origins and attacker memory are injected every tick.
func _test_senses_and_memory_injected() -> void:
	_setup_world()
	var coward: Entity = _place_brain_actor("Coward", Vector2i(3, 3))
	var attacker: Entity = _place_target("Hero", Vector2i(5, 3))
	coward.take_damage(1, attacker)
	await _settle_brain(coward)
	_begin_turn(coward)
	_brain_turn(coward)
	var brain: BrainComponent = coward.brain as BrainComponent
	var blackboard: Blackboard = brain.bt_player.get_blackboard()
	_expect(int(blackboard.get_var(BrainBlackboard.TURN, 0, false)) == 1,
			"The first tick should be turn 1.")
	_expect(blackboard.get_var(BrainBlackboard.HOME_ORIGIN,
			Vector2i.ZERO, false) == Vector2i(3, 3),
			"Home should be the spawn origin.")
	_expect(blackboard.get_var(BrainBlackboard.SELF_ORIGIN,
			Vector2i.ZERO, false) == Vector2i(3, 3),
			"Self origin should be injected as the tick-start origin "
			+ "(the wander fallback may move the coward afterwards).")
	_expect(blackboard.get_var(BrainBlackboard.LAST_ATTACKER,
			null, false) == attacker,
			"The last attacker should be remembered.")
	var visible: Array = blackboard.get_var(
			BrainBlackboard.VISIBLE_ENTITIES, [], false)
	_expect(visible.has(attacker),
			"Visible entities should include the attacker.")
	var hostiles: Array = blackboard.get_var(
			BrainBlackboard.VISIBLE_HOSTILES, [], false)
	_expect(not hostiles.has(attacker),
			"A neutral coward has no visible hostiles, attacker included.")
	_begin_turn(coward)
	_brain_turn(coward)
	_expect(int(blackboard.get_var(BrainBlackboard.TURN, 0, false)) == 2,
			"The turn counter should advance per tick.")
	_teardown_world()


func _setup_world() -> void:
	_level = Level.new()
	_board = Board.new()
	_board.name = "Board"
	_level.add_child(_board)
	add_child(_level)
	_level.ensure_references()
	_actions = EntityActions.new()
	add_child(_actions)
	_actions.board = _board
	_perception = Perception.new(_board)
	_actions.perception = _perception


func _teardown_world() -> void:
	Journal.speaker = null
	Journal.clear()
	if is_instance_valid(_actions):
		_actions.free()
	_actions = null
	if is_instance_valid(_level):
		_level.free()
	_level = null
	_board = null
	_perception = null


func _place_brain_actor(entity_name: String, origin: Vector2i) -> Entity:
	var entity_data: EntityData = EntityData.new()
	entity_data.race = _human_race
	entity_data.base_abilities = _base_abilities
	var entity: Entity = Entity.new()
	entity.data = entity_data
	entity.display_name = entity_name
	entity.walkable = false
	entity.fov = 10
	var brain: BrainComponent = BrainComponent.new()
	brain.behavior_tree = _coward_tree
	entity.add_child(brain)
	_level.add_child(entity)
	_board.place(entity, origin)
	entity.max_hit_points = 50
	entity.hit_points = 50
	return entity


func _place_target(entity_name: String, origin: Vector2i) -> Entity:
	var entity_data: EntityData = EntityData.new()
	entity_data.race = _human_race
	entity_data.base_abilities = _base_abilities
	var entity: Entity = Entity.new()
	entity.data = entity_data
	entity.display_name = entity_name
	entity.walkable = false
	entity.team = Helper.EntityTeam.FRIEND
	_level.add_child(entity)
	_board.place(entity, origin)
	entity.max_hit_points = 50
	entity.hit_points = 50
	return entity


func _make_healing_flask() -> GlassFlask:
	var flask: GlassFlask = GlassFlask.new()
	flask.data = _healing_potion
	flask.liquid_amount = 100
	return flask


func _settle_brain(actor: Entity) -> void:
	var brain: BrainComponent = actor.brain as BrainComponent
	brain.configure(_actions, _perception)
	for _frame: int in 3:
		await get_tree().process_frame


func _brain_turn(actor: Entity) -> void:
	(actor.brain as BrainComponent).take_turn()


func _begin_turn(actor: Entity) -> void:
	_actions.begin_turn(actor)
	_actions.board = _board


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
