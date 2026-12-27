extends Node

## Phase-2 brain pieces: kin rescue. A neutral guard who sees its own kind
## being attacked flips to FOE (only when that makes it hostile to the
## attacker) and fights the attacker; a neutral rescuer of neutral kin
## keeps its team but still fights; a foe does not rescue enemy kin from
## its own ally; and a neutral attacked itself fights back from attacker
## memory without any team flip. The guard scene wiring is checked too.

var failures: PackedStringArray = []

var _human_race: RaceData = null
var _base_abilities: AbilityScores = null
var _guard_tree: BehaviorTree = null
var _guard_scene: PackedScene = null

var _level: Level = null
var _board: Board = null
var _actions: EntityActions = null
var _perception: Perception = null


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_human_race = load(
			"res://resources/races/human.tres") as RaceData
	_guard_tree = load(
			"res://ai/brains/guard.tres") as BehaviorTree
	_guard_scene = load(
			"res://scenes/entities/humans/guard.tscn") as PackedScene
	_expect(_human_race != null and _guard_tree != null
			and _guard_scene != null,
			"Guard brain content should load.")
	if (_human_race and _guard_tree and _guard_scene):
		_base_abilities = AbilityScores.new()
		for code: StringName in AbilityScores.CODES:
			_base_abilities.set_score(code, 10)
		await _test_guard_scene_uses_guard_tree()
		await _test_neutral_guard_flips_and_fights_for_foe_kin()
		await _test_neutral_rescuer_never_flips_to_friend()
		await _test_foe_guard_ignores_enemy_kin()
		await _test_provoked_neutral_fights_back_without_flip()
		await _test_idle_ally_beside_kin_no_rescue()
		await _test_freed_target_next_tick_clean()
	_report_and_finish()


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _report_and_finish() -> void:
	if failures.is_empty():
		print("Join-kin brain tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _test_guard_scene_uses_guard_tree() -> void:
	var guard: Entity = _guard_scene.instantiate() as Entity
	_expect(guard != null, "The guard scene should root an entity.")
	if not guard:
		return
	var brain: BrainComponent = (
			guard.get_node_or_null("BrainComponent") as BrainComponent)
	_expect(brain != null
			and brain.behavior_tree == _guard_tree,
			"The guard scene should carry the guard behavior tree.")
	guard.free()


## Neutral kin attacked by a foe: the rescuer stays neutral (it must
## never become FRIEND — that would adopt it into the party) but locks
## onto the attacker and spends its turn fighting or approaching.
func _test_neutral_rescuer_never_flips_to_friend() -> void:
	_setup_world()
	var kind_data: EntityData = _make_kind("GuardKind")
	var guard: Entity = _place_actor(
			"Guard", kind_data, Vector2i(0, 0),
			Helper.EntityTeam.NEUTRAL, true)
	var kin: Entity = _place_actor(
			"Kin", kind_data, Vector2i(2, 0),
			Helper.EntityTeam.NEUTRAL, true)
	var attacker: Entity = _place_actor(
			"Beast", _make_kind("BeastKind"), Vector2i(3, 0),
			Helper.EntityTeam.FOE, false)
	kin.take_damage(1, attacker)
	var distance_before: int = Board.footprint_distance(
			_board.get_origin(guard), guard.tile_size,
			_board.get_origin(attacker), attacker.tile_size)
	await _settle_brain(guard)
	_begin_turn(guard)
	Journal.clear()
	_brain_turn(guard)
	var distance_after: int = Board.footprint_distance(
			_board.get_origin(guard), guard.tile_size,
			_board.get_origin(attacker), attacker.tile_size)
	_expect(guard.team == Helper.EntityTeam.NEUTRAL,
			"The rescuer must never flip to FRIEND (party adoption), "
			+ "team=%d." % int(guard.team))
	_expect(_target_of(guard) == attacker,
			"The rescuer should lock onto the foe attacker.")
	_expect(_actions.has_acted(),
			"The rescuer should spend its turn approaching or fighting.")
	_expect(distance_after < distance_before or attacker.hit_points < 50,
			("The rescuer should close in or strike, distance %d->%d, "
			+ "attacker hp=%d.")
			% [distance_before, distance_after, attacker.hit_points])
	_teardown_world()


## FOE kin attacked by a friendly attacker: a neutral guard flips to
## FOE (now hostile to the attacker) and spends its turn fighting.
func _test_neutral_guard_flips_and_fights_for_foe_kin() -> void:
	_setup_world()
	var kind_data: EntityData = _make_kind("GuardKind")
	var guard: Entity = _place_actor(
			"Guard", kind_data, Vector2i(0, 0),
			Helper.EntityTeam.NEUTRAL, true)
	var kin: Entity = _place_actor(
			"Kin", kind_data, Vector2i(2, 0),
			Helper.EntityTeam.FOE, true)
	var attacker: Entity = _place_actor(
			"Hero", _make_kind("HeroKind"), Vector2i(3, 0),
			Helper.EntityTeam.FRIEND, false)
	kin.take_damage(1, attacker)
	await _settle_brain(guard)
	_begin_turn(guard)
	Journal.clear()
	_brain_turn(guard)
	_expect(guard.team == Helper.EntityTeam.FOE,
			"A neutral guard rescuing FOE kin from a FRIEND attacker "
			+ "should flip to FOE, team=%d." % int(guard.team))
	_expect(_target_of(guard) == attacker,
			"The guard should target the friendly attacker after flipping.")
	_expect(_actions.has_acted(),
			"The guard should spend its turn approaching or fighting.")
	_teardown_world()


## A foe guard does not rescue same-kind enemies (here FRIEND kin)
## from its own FOE ally: combat targets the kin as an ordinary foe.
func _test_foe_guard_ignores_enemy_kin() -> void:
	_setup_world()
	var kind_data: EntityData = _make_kind("GuardKind")
	var guard: Entity = _place_actor(
			"Guard", kind_data, Vector2i(0, 0),
			Helper.EntityTeam.FOE, true)
	var kin: Entity = _place_actor(
			"Kin", kind_data, Vector2i(2, 0),
			Helper.EntityTeam.FRIEND, true)
	var ally: Entity = _place_actor(
			"Ally", _make_kind("AllyKind"), Vector2i(3, 0),
			Helper.EntityTeam.FOE, false)
	kin.take_damage(1, ally)
	var kin_distance_before: int = Board.footprint_distance(
			_board.get_origin(guard), guard.tile_size,
			_board.get_origin(kin), kin.tile_size)
	await _settle_brain(guard)
	_begin_turn(guard)
	Journal.clear()
	_brain_turn(guard)
	var kin_distance_after: int = Board.footprint_distance(
			_board.get_origin(guard), guard.tile_size,
			_board.get_origin(kin), kin.tile_size)
	_expect(guard.team == Helper.EntityTeam.FOE,
			"The foe guard's team should not change, team=%d."
			% int(guard.team))
	# TARGET set inside the combat subtree lives in the subtree's
	# blackboard scope, so assert the behaviour instead: the guard
	# closes on (or strikes) the FRIEND kin as an ordinary foe.
	_expect(kin_distance_after < kin_distance_before or kin.hit_points < 50,
			"The foe guard should approach or strike the FRIEND kin, "
			+ "not rescue it from its ally.")
	_teardown_world()


## A neutral guard hit by an adjacent friendly attacker fights back
## from attacker memory in the same posture, without flipping team.
func _test_provoked_neutral_fights_back_without_flip() -> void:
	_setup_world()
	var guard: Entity = _place_actor(
			"Guard", _make_kind("GuardKind"), Vector2i(0, 0),
			Helper.EntityTeam.NEUTRAL, true)
	var attacker: Entity = _place_actor(
			"Hero", _make_kind("HeroKind"), Vector2i(1, 0),
			Helper.EntityTeam.FRIEND, false)
	guard.take_damage(1, attacker)
	guard.hit_points = 50
	await _settle_brain(guard)
	_begin_turn(guard)
	Journal.clear()
	_brain_turn(guard)
	_expect(_actions.has_acted(),
			"A provoked neutral guard should attack its adjacent attacker.")
	# TARGET set inside the combat subtree lives in the subtree's
	# blackboard scope; the journal attack line proves the target.
	var attacked_attacker: bool = false
	for line: String in Journal.entries:
		if line.contains("Hero") and (line.contains(" hits ")
				or line.contains(" misses ")
				or line.contains("critical hit")):
			attacked_attacker = true
	_expect(attacked_attacker,
			"The remembered attacker should be attacked, journal=%s."
			% str(Journal.entries))
	_expect(guard.team == Helper.EntityTeam.NEUTRAL,
			"Self-defence alone should not flip the guard's team.")
	_teardown_world()


## A friendly entity merely standing beside kin, without attacking,
## must not trigger a rescue: the neutral guard stays neutral, the
## bystander is untouched, and no attack is journalled.
func _test_idle_ally_beside_kin_no_rescue() -> void:
	_setup_world()
	var kind_data: EntityData = _make_kind("GuardKind")
	var guard: Entity = _place_actor(
			"Guard", kind_data, Vector2i(0, 0),
			Helper.EntityTeam.NEUTRAL, true)
	_place_actor(
			"Kin", kind_data, Vector2i(2, 0),
			Helper.EntityTeam.NEUTRAL, true)
	var fiona: Entity = _place_actor(
			"Fiona", _make_kind("HeroKind"), Vector2i(3, 0),
			Helper.EntityTeam.FRIEND, false)
	await _settle_brain(guard)
	_begin_turn(guard)
	Journal.clear()
	_brain_turn(guard)
	_expect(guard.team == Helper.EntityTeam.NEUTRAL,
			"An idle bystander beside kin must not flip the guard, "
			+ "team=%d." % int(guard.team))
	_expect(fiona.hit_points == 50,
			"The bystander must not be attacked, hp=%d."
			% fiona.hit_points)
	var attacked_bystander: bool = false
	for line: String in Journal.entries:
		if line.contains("Fiona") and (line.contains(" hits ")
				or line.contains(" misses ")
				or line.contains("critical hit")):
			attacked_bystander = true
	_expect(not attacked_bystander,
			"No attack on the bystander should be journalled: %s."
			% str(Journal.entries))
	_teardown_world()


## Regression for the freed-target cast crash: a target killed (and
## freed) between brain ticks must not error the next tick — the stale
## blackboard reference is retrieved safely and the brain falls through.
func _test_freed_target_next_tick_clean() -> void:
	_setup_world()
	var guard: Entity = _place_actor(
			"Guard", _make_kind("GuardKind"), Vector2i(0, 0),
			Helper.EntityTeam.FOE, true)
	var target: Entity = _place_actor(
			"Hero", _make_kind("HeroKind"), Vector2i(1, 0),
			Helper.EntityTeam.FRIEND, false)
	await _settle_brain(guard)
	_begin_turn(guard)
	_brain_turn(guard)
	_board.unregister(target)
	target.free()
	_begin_turn(guard)
	Journal.clear()
	_brain_turn(guard)
	_expect(_actions.has_acted(),
			"The guard should fall through cleanly with a freed target.")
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


func _make_kind(kind_name: String) -> EntityData:
	var entity_data: EntityData = EntityData.new()
	entity_data.name = kind_name
	entity_data.id = StringName(kind_name.to_snake_case())
	entity_data.race = _human_race
	entity_data.base_abilities = _base_abilities
	return entity_data


func _place_actor(entity_name: String, entity_data: EntityData,
		origin: Vector2i, team: Helper.EntityTeam, with_brain: bool) -> Entity:
	var entity: Entity = Entity.new()
	entity.data = entity_data
	entity.display_name = entity_name
	entity.walkable = false
	entity.fov = 10
	entity.team = team
	if with_brain:
		var brain: BrainComponent = BrainComponent.new()
		brain.behavior_tree = _guard_tree
		entity.add_child(brain)
	_level.add_child(entity)
	_board.place(entity, origin)
	entity.max_hit_points = 50
	entity.hit_points = 50
	return entity


func _target_of(actor: Entity) -> Entity:
	var brain: BrainComponent = actor.brain as BrainComponent
	if not brain or not brain.bt_player:
		return null
	var blackboard: Blackboard = brain.bt_player.get_blackboard()
	return blackboard.get_var(BrainBlackboard.TARGET, null, false) as Entity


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
