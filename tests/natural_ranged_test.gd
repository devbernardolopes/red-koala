extends Node

## Natural ranged attacks: the authored spit hits inside its rolled reach
## and applies blindness and confusion independently, falls short beyond
## reach, stops at the first blocker, and respects the stun roll. Dice
## (attack rolls) and _rng (pick and reach) are seeded per attempt.

var failures: PackedStringArray = []

var _blood: AnatomyData = null
var _human_race: RaceData = null
var _cobra_data: EntityData = null
var _spit: NaturalAttackData = null
var _blindness: PropertyData = null
var _confusion: PropertyData = null
var _stunned: PropertyData = null
var _base_abilities: AbilityScores = null
var _wall_terrain: TerrainData = null

var _level: Level = null
var _board: Board = null
var _actions: EntityActions = null
var _universe: Universe = null
var _turn_manager: TurnManager = null


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_blood = load("res://resources/bodyparts/shared/blood.tres") as AnatomyData
	_human_race = load("res://resources/races/human.tres") as RaceData
	_cobra_data = load(
			"res://resources/entities/snakes/king_cobra.tres") as EntityData
	_spit = load(
			"res://resources/natural_attacks/king_cobra_spit.tres"
			) as NaturalAttackData
	_blindness = load(
			"res://resources/properties/blindness.tres") as PropertyData
	_confusion = load(
			"res://resources/properties/confusion.tres") as PropertyData
	_stunned = load(
			"res://resources/properties/stunned.tres") as PropertyData
	_expect(_blood != null and _human_race != null and _cobra_data != null
			and _spit != null and _blindness != null and _confusion != null
			and _stunned != null,
			"Natural ranged test content should load.")
	if (_blood and _human_race and _cobra_data and _spit and _blindness
			and _confusion and _stunned):
		_base_abilities = AbilityScores.new()
		for code: StringName in AbilityScores.CODES:
			_base_abilities.set_score(code, 10)
		_wall_terrain = TerrainData.new()
		_wall_terrain.walkable = false
		_test_authored_spit()
		_test_profile_and_clamp()
		_test_hit_applies_transients()
		_test_miss_applies_nothing()
		_test_beyond_reach_spends_action()
		_test_reach_bounds_seeded()
		_test_wall_blocks()
		_test_entity_blocker_first()
		_test_immune_target()
		_test_projectile_spawn_gating()
		_test_stun_and_no_pool()
	_report_and_finish()


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _report_and_finish() -> void:
	if failures.is_empty():
		print("Natural ranged tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _test_authored_spit() -> void:
	_expect(_spit.ranged and _spit.weight >= 1
			and _spit.min_range >= 1
			and _spit.max_range >= _spit.min_range
			and _spit.projectile_scene != null
			and (_spit.ability == "STR" or _spit.ability == "DEX")
			and _spit.damage_dice >= 1 and _spit.damage_sides >= 1,
			"The authored spit should be a ranged attack with a valid "
			+ "reach band and a projectile scene.")
	_expect(_spit.afflictions.size() == 1
			and _spit.afflictions[0].affliction.id == &"poisoning"
			and _spit.afflictions[0].chance > 0.0,
			"The authored spit should keep its poisoning affliction.")
	_expect(_spit.transient_effects.size() == 2,
			"The authored spit should carry two transient effects.")
	if _spit.transient_effects.size() == 2:
		var granted_ids: Array[StringName] = []
		for effect: TransientEffectData in _spit.transient_effects:
			_expect(effect.probability > 0.0
					and effect.min_turns >= 1
					and effect.max_turns >= effect.min_turns
					and effect.properties.size() == 1,
					"Each spit transient should roll a positive authored "
					+ "duration.")
			if effect.properties.size() == 1:
				granted_ids.append(effect.properties[0].id)
		_expect(granted_ids.has(&"blindness")
				and granted_ids.has(&"confusion"),
				"The spit transients should grant blindness and confusion "
				+ "as separate effects.")


func _test_profile_and_clamp() -> void:
	var synthetic: NaturalAttackData = NaturalAttackData.new()
	synthetic.min_range = 10
	synthetic.max_range = 3
	_expect(synthetic.min_range <= synthetic.max_range,
			"Setting the bounds should keep min_range at or below "
			+ "max_range.")
	var cobra: Entity = Entity.new()
	cobra.data = _cobra_data
	var profile: AttackProfile = Combat.natural_ranged_profile(cobra, _spit)
	_expect(profile.is_ranged and not profile.grants_skill
			and profile.strikes == 1
			and profile.natural_attack == _spit
			and profile.ability == &"DEX"
			and profile.damage_dice == _spit.damage_dice
			and profile.damage_sides == _spit.damage_sides
			and profile.damage_bonus == _spit.damage_bonus
			and profile.damage_element == _spit.damage_element
			and profile.afflictions.size() == _spit.afflictions.size()
			and profile.transient_effects.size() == 2,
			"The ranged profile should carry the attack's fields as one "
			+ "ranged strike granting no skill.")
	cobra.free()


func _test_hit_applies_transients() -> void:
	_setup_world()
	var attacker: Entity = _place_cobra(Vector2i(0, 0), true)
	var target: Entity = _place_target("Hero", Vector2i(3, 0))
	_observe_from(target)
	var hit_landed: bool = false
	for attempt: int in range(50):
		Dice.seed_rng(21000 + attempt)
		_actions._rng.seed = 31000 + attempt
		_begin_action(attacker)
		_reset_target(target)
		Journal.clear()
		_clear_labels()
		# No explicit attack: the ranged pool pick runs here.
		_actions.fire_natural_ranged(attacker, Vector2i.RIGHT)
		_actions.flush_pending_impacts()
		if (target.has_property_id(&"blindness")
				and target.has_property_id(&"confusion")):
			hit_landed = true
			break
	_expect(hit_landed, "The spit should land a hit within tries.")
	_expect(_actions.has_acted()
			and _actions.last_cost == TurnManager.ACTION_COST,
			"A landed spit should spend one action.")
	_expect(target.has_property_id(&"blindness")
			and target.has_property_id(&"confusion"),
			"A landed spit should blind and confuse the target.")
	_expect(target.active_transient_effects.size() == 2,
			"A landed spit should store two independent transients.")
	if target.active_transient_effects.size() == 2:
		var seen_effects: Array = []
		for entry: Dictionary in target.active_transient_effects:
			var effect: TransientEffectData = (
					entry.get("effect") as TransientEffectData)
			seen_effects.append(effect)
			var turns: int = int(entry.get("turns_remaining", 0))
			_expect(effect != null
					and turns >= effect.min_turns
					and turns <= effect.max_turns,
					"Each granted duration should be within its authored "
					+ "band (got %d)." % turns)
		_expect(seen_effects.has(_spit.transient_effects[0])
				and seen_effects.has(_spit.transient_effects[1]),
				"The stored transients should be the authored effects.")
	_teardown_world()


func _test_miss_applies_nothing() -> void:
	_setup_world()
	var attacker: Entity = _place_cobra(Vector2i(0, 0), true)
	var target: Entity = _place_target("Hero", Vector2i(3, 0))
	_observe_from(target)
	var missed: bool = false
	for attempt: int in range(100):
		Dice.seed_rng(22000 + attempt)
		_actions._rng.seed = 32000 + attempt
		_begin_action(attacker)
		_reset_target(target)
		Journal.clear()
		_clear_labels()
		_actions.fire_natural_ranged(attacker, Vector2i.RIGHT, _spit)
		_actions.flush_pending_impacts()
		if _journal_miss_count() == 1:
			missed = true
			break
	_expect(missed, "A missed spit should happen within tries.")
	_expect(_actions.has_acted(),
			"A missed spit should still spend the action.")
	_expect(not target.has_property_id(&"blindness")
			and not target.has_property_id(&"confusion")
			and target.active_transient_effects.is_empty(),
			"A missed spit should apply nothing.")
	_teardown_world()


func _test_beyond_reach_spends_action() -> void:
	_setup_world()
	var attacker: Entity = _place_cobra(Vector2i(0, 0), true)
	var target: Entity = _place_target(
			"Hero", Vector2i(_spit.max_range + 1, 0))
	_observe_from(target)
	_begin_action(attacker)
	_reset_target(target)
	Journal.clear()
	_expect(_actions.fire_natural_ranged(attacker, Vector2i.RIGHT, _spit),
			"A spit falling short should still spend the action.")
	_actions.flush_pending_impacts()
	_expect(_actions.has_acted()
			and _actions.last_cost == TurnManager.ACTION_COST,
			"A short spit should cost one action.")
	_expect(target.hit_points == 50
			and target.active_transient_effects.is_empty()
			and not _journal_mentions_attack_on("Hero"),
			"A target beyond the rolled reach should be untouched.")
	_teardown_world()


func _test_reach_bounds_seeded() -> void:
	_setup_world()
	var attacker: Entity = _place_cobra(Vector2i(0, 0), true)
	var target: Entity = _place_target("Hero", Vector2i(_spit.min_range, 0))
	_observe_from(target)
	var resolved_at_min: int = 0
	var trials: int = 200
	for trial: int in trials:
		Dice.seed_rng(23000 + trial)
		_actions._rng.seed = 33000 + trial * 7919
		_begin_action(attacker)
		_reset_target(target)
		Journal.clear()
		_actions.fire_natural_ranged(attacker, Vector2i.RIGHT, _spit)
		_actions.flush_pending_impacts()
		if _journal_hit_count() + _journal_miss_count() == 1:
			resolved_at_min += 1
	_expect(resolved_at_min == trials,
			"Every seeded reach should resolve at distance %d."
			% _spit.min_range)
	_board.move_element(target, Vector2i(_spit.max_range, 0))
	var resolved_at_max: int = 0
	for trial: int in trials:
		Dice.seed_rng(24000 + trial)
		_actions._rng.seed = 34000 + trial * 104729
		_begin_action(attacker)
		_reset_target(target)
		Journal.clear()
		_actions.fire_natural_ranged(attacker, Vector2i.RIGHT, _spit)
		_actions.flush_pending_impacts()
		if _journal_hit_count() + _journal_miss_count() == 1:
			resolved_at_max += 1
	if _spit.max_range > _spit.min_range:
		_expect(resolved_at_max > 0 and resolved_at_max < trials,
				("Reach should vary up to at most %d over seeded shots "
				+ "(resolved %d of %d).")
				% [_spit.max_range, resolved_at_max, trials])
	else:
		_expect(resolved_at_max == trials,
				"A single-value reach should always resolve at its "
				+ "only distance.")
	_teardown_world()


func _test_wall_blocks() -> void:
	_setup_world()
	var attacker: Entity = _place_cobra(Vector2i(0, 0), true)
	var target: Entity = _place_target("Hero", Vector2i(4, 0))
	_observe_from(target)
	_board.set_terrain(Vector2i(2, 0), _wall_terrain)
	_begin_action(attacker)
	_reset_target(target)
	Journal.clear()
	_expect(_actions.fire_natural_ranged(attacker, Vector2i.RIGHT, _spit),
			"A walled spit should still spend the action.")
	_actions.flush_pending_impacts()
	_expect(_actions.has_acted() and target.hit_points == 50
			and target.active_transient_effects.is_empty()
			and not _journal_mentions_attack_on("Hero"),
			"A wall in the line should stop the spit before the target.")
	_teardown_world()


func _test_entity_blocker_first() -> void:
	_setup_world()
	var attacker: Entity = _place_cobra(Vector2i(0, 0), true)
	var blocker: Entity = _place_target("Shield", Vector2i(2, 0))
	var target: Entity = _place_target("Hero", Vector2i(4, 0))
	_observe_from(target)
	var resolved_on_blocker: bool = false
	for attempt: int in range(50):
		Dice.seed_rng(25000 + attempt)
		_actions._rng.seed = 35000 + attempt
		_begin_action(attacker)
		_reset_target(blocker)
		_reset_target(target)
		Journal.clear()
		_actions.fire_natural_ranged(attacker, Vector2i.RIGHT, _spit)
		_actions.flush_pending_impacts()
		if _journal_mentions_attack_on("Shield"):
			resolved_on_blocker = true
			break
	_expect(resolved_on_blocker,
			"The first entity in the line should be resolved against.")
	_expect(target.hit_points == 50
			and target.active_transient_effects.is_empty(),
			"The target behind the blocker should be untouched.")
	_teardown_world()


func _test_immune_target() -> void:
	_setup_world()
	var ward: PropertyData = PropertyData.new()
	ward.id = &"test_blind_ward"
	ward.name = "Blind Ward"
	ward.immunities = [_blindness]
	var attacker: Entity = _place_cobra(Vector2i(0, 0), true)
	var target: Entity = _place_target("Hero", Vector2i(3, 0))
	_observe_from(target)
	target.add_property(ward)
	var hit_landed: bool = false
	for attempt: int in range(50):
		Dice.seed_rng(26000 + attempt)
		_actions._rng.seed = 36000 + attempt
		_begin_action(attacker)
		_reset_target(target)
		Journal.clear()
		_clear_labels()
		_actions.fire_natural_ranged(attacker, Vector2i.RIGHT, _spit)
		_actions.flush_pending_impacts()
		if _journal_hit_count() == 1:
			hit_landed = true
			break
	_expect(hit_landed, "The spit should land on the warded hero.")
	_expect(_label_texts().has("IMMUNE"),
			"A blindness-immune target should show IMMUNE.")
	_expect(not target.has_property_id(&"blindness")
			and target.has_property_id(&"confusion"),
			"The immune target should be confused but not blinded.")
	_teardown_world()


func _test_projectile_spawn_gating() -> void:
	_setup_world()
	var attacker: Entity = _place_cobra(Vector2i(0, 0), true)
	_universe.current_player_entity = attacker
	_begin_action(attacker)
	Journal.clear()
	_expect(_actions.fire_natural_ranged(attacker, Vector2i.RIGHT, _spit),
			"The player's spit should fire.")
	var projectiles: Node2D = _level.get_projectiles_node()
	_expect(projectiles.get_child_count() == 1
			and projectiles.get_child(0) is Projectile,
			"The projectile visual should spawn on the player's level.")
	for child: Node in projectiles.get_children():
		child.free()
	_universe.current_player_entity = attacker

	# The same shot from another level spawns nothing there.
	var other_level: Level = Level.new()
	add_child(other_level)
	var other_board: Board = Board.new()
	other_board.name = "Board"
	other_level.add_child(other_board)
	other_level.board = other_board
	other_level.ensure_references()
	var outsider: Entity = Entity.new()
	outsider.data = _cobra_data
	outsider.display_name = "Outsider"
	outsider.is_playable = true
	other_level.add_child(outsider)
	other_board.place(outsider, Vector2i(0, 0))
	outsider.max_hit_points = 50
	outsider.hit_points = 50
	_begin_action(outsider)
	_expect(_actions.fire_natural_ranged(outsider, Vector2i.RIGHT, _spit),
			"The other level's spit should fire and spend.")
	_expect(other_level.get_projectiles_node().get_child_count() == 0,
			"No projectile visual should spawn off the player's level.")
	other_level.free()
	_teardown_world()


func _test_stun_and_no_pool() -> void:
	_setup_world()
	var attacker: Entity = _place_cobra(Vector2i(0, 0), true)
	attacker.add_property(_stunned)
	var target: Entity = _place_target("Hero", Vector2i(3, 0))
	_observe_from(target)
	_actions.stun_chance = 1.0
	_actions._rng.seed = 424242
	_begin_action(attacker)
	Journal.clear()
	var labels_before: Array[String] = _floating_label_texts(_level)
	_expect(_actions.fire_natural_ranged(attacker, Vector2i.RIGHT, _spit),
			"A stunned spit should return as a spent action.")
	_expect(_actions.has_acted()
			and _actions.last_cost == TurnManager.ACTION_COST
			and target.hit_points == 50
			and target.active_transient_effects.is_empty(),
			"A stunned shooter should lose the shot and spend the turn.")
	_expect(_last_label_is(labels_before, "STUNNED")
			and Journal.entries.has("Cobra is stunned."),
			"A stunned spit should label and journal the stun.")
	var probe: RandomNumberGenerator = RandomNumberGenerator.new()
	probe.seed = 424242
	probe.randf()
	_expect(_actions._rng.randf() == probe.randf(),
			"A stunned spit should roll stun exactly once.")
	_expect(_level.get_projectiles_node().get_child_count() == 0,
			"A stunned spit should spawn no projectile.")
	_actions.stun_chance = 0.25

	# No ranged pool: free refusal, and the stun roll never happens.
	var unarmed: Entity = _place_target("Peasant", Vector2i(0, 5))
	unarmed.add_property(_stunned)
	_actions.stun_chance = 1.0
	_actions._rng.seed = 5150
	_begin_action(unarmed)
	Journal.clear()
	labels_before = _floating_label_texts(_level)
	_expect(not _actions.fire_natural_ranged(unarmed, Vector2i.RIGHT),
			"An entity with no ranged pool should not fire.")
	_expect(not _actions.has_acted()
			and _floating_label_texts(_level).size() == labels_before.size()
			and not Journal.entries.has("Peasant is stunned."),
			"The no-pool refusal should spend nothing and roll no stun.")
	_actions.stun_chance = 0.25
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
	_turn_manager = TurnManager.new()
	_turn_manager.perception = Perception.new(_board)
	_universe = Universe.new()
	_universe.turn_manager = _turn_manager
	_universe.active_level = _level
	_actions.universe = _universe
	_actions.perception = _turn_manager.perception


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


func _observe_from(observer: Entity) -> void:
	_universe.party = [observer]
	_universe.current_player_entity = observer


func _place_cobra(origin: Vector2i, playable: bool) -> Entity:
	var entity: Entity = Entity.new()
	entity.data = _cobra_data
	entity.display_name = "Cobra"
	entity.walkable = false
	entity.is_playable = playable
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
	entity.is_playable = true
	_level.add_child(entity)
	_board.place(entity, origin)
	entity.max_hit_points = 50
	entity.hit_points = 50
	return entity


func _reset_target(target: Entity) -> void:
	target.is_dead = false
	target.clear_afflictions()
	target.active_transient_effects.clear()
	target._update_properties()
	target.hit_points = 50


func _begin_action(actor: Entity) -> void:
	_actions.begin_turn(actor)
	_actions.board = _board


func _clear_labels() -> void:
	for child: Node in _level.get_children():
		if child is FloatingLabel:
			child.free()


func _label_texts() -> Array[String]:
	var result: Array[String] = []
	for child: Node in _level.get_children():
		if child is FloatingLabel:
			var label_node: Label = (child as FloatingLabel).get_node_or_null(
					"Label") as Label
			if label_node:
				result.append(label_node.text)
	return result


func _last_label_is(labels_before: Array[String], expected: String) -> bool:
	var labels_after: Array[String] = _floating_label_texts(_level)
	return (labels_after.size() == labels_before.size() + 1
			and not labels_after.is_empty()
			and labels_after[labels_after.size() - 1] == expected)


func _floating_label_texts(the_level: Level) -> Array[String]:
	var texts: Array[String] = []
	for child: Node in the_level.get_children():
		if child is FloatingLabel:
			texts.append((child.get_node("%Label") as Label).text)
	return texts


func _journal_hit_count() -> int:
	return _journal_lines_with(" hits ") + _journal_lines_with("critical hit")


func _journal_miss_count() -> int:
	return _journal_lines_with(" misses ")


func _journal_mentions_attack_on(target_name: String) -> bool:
	for line: String in Journal.entries:
		if (line.contains(target_name)
				and (line.contains(" misses ")
						or line.contains(" hits ")
						or line.contains("critical hit "))):
			return true
	return false


func _journal_lines_with(text: String) -> int:
	var result: int = 0
	for line: String in Journal.entries:
		if line.contains(text):
			result += 1
	return result


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
