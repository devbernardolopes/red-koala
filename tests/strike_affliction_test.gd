extends Node

## Multi-strike natural attacks and on-hit afflictions: one action cost per
## attack, strikes stop on a kill, affliction labels over the target and
## MISSED labels over the attacker. Dice are seeded per attempt and chance
## 1.0 makes the affliction roll deterministic.

var failures: PackedStringArray = []

var _blood: AnatomyData = null
var _main_hand: AnatomyData = null
var _poison: ResistanceData = null
var _nits: AfflictionData = null
var _poisoning: AfflictionData = null
var _stunned: PropertyData = null

var _level: Level = null
var _board: Board = null
var _actions: EntityActions = null
var _universe: Universe = null
var _turn_manager: TurnManager = null


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_blood = load("res://resources/bodyparts/shared/blood.tres") as AnatomyData
	_main_hand = load(
			"res://resources/bodyparts/shared/main_hand.tres") as AnatomyData
	_poison = load("res://resources/resistances/poison.tres") as ResistanceData
	_nits = load("res://resources/afflictions/nits.tres") as AfflictionData
	_poisoning = load(
			"res://resources/afflictions/poisoning.tres") as AfflictionData
	_stunned = load(
			"res://resources/properties/stunned.tres") as PropertyData
	_expect(_blood != null and _main_hand != null and _poison != null
			and _nits != null and _poisoning != null and _stunned != null,
			"Blood, main hand, poison and the authored afflictions should load.")
	if _blood and _main_hand and _poison and _nits and _poisoning and _stunned:
		_test_profile_copies_strikes()
		_test_authored_louse_bite()
		_test_two_strikes_one_action()
		_test_second_strike_skipped_on_kill()
		_test_bloodless_shows_no_blood()
		_test_immune_shows_immune()
		_test_already_afflicted_is_silent()
		_test_missed_label_on_attacker()
		_test_tail_sweep_transients()
		_test_transient_immune_shows_immune()
		_test_one_pick_per_action()
	_report_and_finish()


func _test_profile_copies_strikes() -> void:
	var attack_affliction: AttackAffliction = _make_attack_affliction(_nits, 0.5)
	var bite: NaturalAttackData = _make_attack(
			"Bite", 1, 4, 0, 3, attack_affliction)
	var stun_effect: TransientEffectData = TransientEffectData.new()
	stun_effect.properties = [_stunned]
	stun_effect.probability = 1.0
	stun_effect.min_turns = 2
	stun_effect.max_turns = 2
	bite.transient_effects = [stun_effect]
	var natural_entity: Entity = Entity.new()
	natural_entity.data = _make_entity_data([_main_hand], [bite], [])

	var profile: AttackProfile = Combat.attack_profile(natural_entity)
	_expect(profile.natural_attack == bite,
			"A natural profile should carry the natural attack.")
	_expect(profile.strikes == 3,
			"A natural profile should copy the attack's strikes.")
	_expect(profile.afflictions.size() == 1
			and profile.afflictions[0] == attack_affliction,
			"A natural profile should copy the attack's afflictions.")
	profile.afflictions.clear()
	_expect(bite.afflictions.size() == 1,
			"Copying afflictions into a profile should not share the array.")
	_expect(profile.transient_effects.size() == 1
			and profile.transient_effects[0] == stun_effect,
			"A natural profile should copy the attack's transient effects.")
	profile.transient_effects.clear()
	_expect(bite.transient_effects.size() == 1,
			"Copying transients into a profile should not share the array.")
	natural_entity.free()

	var weapon_entity: Entity = Entity.new()
	weapon_entity.data = _make_entity_data([_main_hand], [bite], [])
	var weapon_item: Item = Item.new()
	var weapon_data: WeaponData = WeaponData.new()
	weapon_data.damage_dice = 1
	weapon_data.damage_sides = 6
	weapon_item.data = weapon_data
	weapon_entity.equipment[_main_hand] = [weapon_item]
	var weapon_profile: AttackProfile = Combat.attack_profile(weapon_entity)
	_expect(weapon_profile.weapon == weapon_item,
			"An equipped weapon should still win over the natural attack.")
	_expect(weapon_profile.strikes == 1 and weapon_profile.afflictions.is_empty(),
			"A weapon profile should stay at one strike with no afflictions.")
	weapon_entity.free()
	weapon_item.free()

	var unarmed_entity: Entity = Entity.new()
	unarmed_entity.data = _make_entity_data([_main_hand], [], [])
	var unarmed_profile: AttackProfile = Combat.attack_profile(unarmed_entity)
	_expect(unarmed_profile.natural_attack == null
			and unarmed_profile.strikes == 1
			and unarmed_profile.afflictions.is_empty(),
			"An unarmed profile should stay at one strike with no afflictions.")
	unarmed_entity.free()


func _test_authored_louse_bite() -> void:
	var bite: NaturalAttackData = load(
			"res://resources/natural_attacks/giant_louse_bite.tres") as NaturalAttackData
	_expect(bite != null and bite.strikes == 2,
			"The authored giant louse bite should strike twice.")
	if bite:
		_expect(bite.afflictions.size() == 1
				and bite.afflictions[0] != null
				and bite.afflictions[0].affliction != null
				and bite.afflictions[0].affliction.id == &"nits"
				and bite.afflictions[0].chance == 0.25,
				"The louse bite should carry nits at 25% per landed strike.")
	var louse_data: EntityData = load(
			"res://resources/entities/insects/giant_louse.tres") as EntityData
	_expect(louse_data != null, "The giant louse entity data should load.")
	if louse_data:
		var louse: Entity = Entity.new()
		louse.data = louse_data
		var profile: AttackProfile = Combat.attack_profile(louse)
		_expect(profile.strikes == 2 and profile.afflictions.size() == 1,
				"The giant louse profile should use its two-strike bite.")
		louse.free()


func _test_two_strikes_one_action() -> void:
	_setup_world()
	var attacker: Entity = _place_entity("Louse",
			_make_entity_data([_main_hand], [_make_attack("Bite", 1, 4, 0, 2,
					_make_attack_affliction(_nits, 1.0))], []),
			Vector2i(5, 5), false)
	var target: Entity = _place_entity("Hero",
			_make_entity_data([_blood], [], []), Vector2i(6, 5), true)
	_observe_from(target)

	var hit_count: int = 0
	for attempt: int in range(50):
		Dice.seed_rng(3000 + attempt)
		_begin_action(attacker)
		_reset_target(target, 50)
		Journal.clear()
		_clear_labels()
		_actions.attack(attacker, target)
		hit_count = _journal_hit_count()
		if hit_count == 2:
			break
	_expect(hit_count == 2, "Both strikes of one attack should land.")
	_expect(_actions.has_acted(),
			"One attack action should be spent by the two strikes.")
	_expect(_actions.last_cost == TurnManager.ACTION_COST,
			"Two strikes should cost one action, not one per strike.")
	_expect(target.hit_points < 50,
			"Both landed strikes should have damaged the target.")
	_expect(target.has_affliction(_nits),
			"A bleeding target should get nits from a landed strike.")
	_expect(target.afflictions.size() == 1,
			"The second landed strike should not afflict twice.")
	_expect(_journal_afflicted_count("Nits") == 1,
			"Only the first landed strike should journal the affliction.")
	_teardown_world()


func _test_second_strike_skipped_on_kill() -> void:
	_setup_world()
	var attacker: Entity = _place_entity("Louse",
			_make_entity_data([_main_hand], [_make_attack("Bite", 1, 1, 50, 2,
					_make_attack_affliction(_nits, 1.0))], []),
			Vector2i(5, 5), false)
	var target: Entity = _place_entity("Hero",
			_make_entity_data([_blood], [], []), Vector2i(6, 5), true)
	_observe_from(target)

	for attempt: int in range(50):
		Dice.seed_rng(4000 + attempt)
		_begin_action(attacker)
		_reset_target(target, 1)
		Journal.clear()
		_clear_labels()
		_actions.attack(attacker, target)
		if target.is_dead:
			break
	_expect(target.is_dead, "The first strike should kill the frail target.")
	_expect(_journal_hit_count() == 1,
			"The second strike should be skipped once the first kills.")
	_expect(_journal_slain_count() == 1,
			"A two-strike kill should journal the slaying once.")
	_expect(_actions.last_attack_killed,
			"The attack should report that it killed its target.")
	_expect(_actions.has_acted()
			and _actions.last_cost == TurnManager.ACTION_COST,
			"A killing two-strike attack should still cost one action.")
	_expect(target.afflictions.is_empty(),
			"A killing strike should not afflict its dead target.")
	_teardown_world()


func _test_bloodless_shows_no_blood() -> void:
	_setup_world()
	var attacker: Entity = _place_entity("Louse",
			_make_entity_data([_main_hand], [_make_attack("Bite", 1, 4, 0, 1,
					_make_attack_affliction(_nits, 1.0))], []),
			Vector2i(5, 5), false)
	var target: Entity = _place_entity("Statue",
			_make_entity_data([], [], []), Vector2i(6, 5), true)
	_observe_from(target)

	for attempt: int in range(50):
		Dice.seed_rng(5000 + attempt)
		_begin_action(attacker)
		_reset_target(target, 50)
		Journal.clear()
		_clear_labels()
		_actions.attack(attacker, target)
		if _label_texts().has("NO BLOOD"):
			break
	_expect(_label_texts().has("NO BLOOD"),
			"A bloodless target should show NO BLOOD over itself.")
	_expect(target.afflictions.is_empty(),
			"A bloodless target should get nothing.")
	_expect(_journal_afflicted_count("Nits") == 0,
			"A missing-anatomy refusal should not journal an affliction.")
	_teardown_world()


func _test_immune_shows_immune() -> void:
	_setup_world()
	var attacker: Entity = _place_entity("Snake",
			_make_entity_data([_main_hand], [_make_attack("Venom Bite", 1, 4, 0, 1,
					_make_attack_affliction(_poisoning, 1.0))], []),
			Vector2i(5, 5), false)
	var immunity: ResistanceEntry = _make_resistance_entry(_poison, 100)
	var target: Entity = _place_entity("Golem",
			_make_entity_data([_blood], [], [immunity]), Vector2i(6, 5), true)
	_observe_from(target)

	for attempt: int in range(50):
		Dice.seed_rng(6000 + attempt)
		_begin_action(attacker)
		_reset_target(target, 50)
		Journal.clear()
		_clear_labels()
		_actions.attack(attacker, target)
		if _label_texts().has("IMMUNE"):
			break
	_expect(_label_texts().has("IMMUNE"),
			"A poison-immune target should show IMMUNE over itself.")
	_expect(target.afflictions.is_empty(),
			"An immune target should get nothing.")
	_expect(_journal_afflicted_count("Poisoning") == 0,
			"An immunity refusal should not journal an affliction.")
	_teardown_world()


func _test_already_afflicted_is_silent() -> void:
	_setup_world()
	var attacker: Entity = _place_entity("Louse",
			_make_entity_data([_main_hand], [_make_attack("Bite", 1, 4, 0, 1,
					_make_attack_affliction(_nits, 1.0))], []),
			Vector2i(5, 5), false)
	var target: Entity = _place_entity("Hero",
			_make_entity_data([_blood], [], []), Vector2i(6, 5), true)
	_observe_from(target)
	_expect(target.add_affliction(_nits) == Entity.AfflictResult.ADDED,
			"The hero should start this scenario already afflicted with nits.")

	var hit_count: int = 0
	for attempt: int in range(50):
		Dice.seed_rng(7000 + attempt)
		_begin_action(attacker)
		_reset_target(target, 50, _nits)
		Journal.clear()
		_clear_labels()
		_actions.attack(attacker, target)
		hit_count = _journal_hit_count()
		if hit_count == 1:
			break
	_expect(hit_count == 1, "The strike on the afflicted hero should land.")
	var texts: Array[String] = _label_texts()
	_expect(not texts.has("NO BLOOD") and not texts.has("IMMUNE"),
			"An already-afflicted target should show no affliction label.")
	_expect(_journal_afflicted_count("Nits") == 0,
			"An already-afflicted target should journal nothing new.")
	_expect(target.afflictions.size() == 1 and target.has_affliction(_nits),
			"An already-afflicted target should keep its single affliction.")
	_teardown_world()


func _test_missed_label_on_attacker() -> void:
	_setup_world()
	var attacker: Entity = _place_entity("Louse",
			_make_entity_data([_main_hand], [_make_attack("Bite", 1, 4, 0, 1,
					_make_attack_affliction(_nits, 1.0))], []),
			Vector2i(5, 5), false)
	var target: Entity = _place_entity("Hero",
			_make_entity_data([_blood], [], []), Vector2i(6, 5), true)
	_observe_from(target)

	for attempt: int in range(100):
		Dice.seed_rng(8000 + attempt)
		_begin_action(attacker)
		_reset_target(target, 50)
		Journal.clear()
		_clear_labels()
		_actions.attack(attacker, target)
		if (_label_texts().has("MISSED") and target.afflictions.is_empty()
				and _journal_afflicted_count("Nits") == 0):
			break
	_expect(_label_texts().has("MISSED"),
			"A missed strike should show MISSED over the attacker.")
	_expect(target.afflictions.is_empty(),
			"A missed strike should never afflict, even at chance 1.0.")
	_teardown_world()


func _test_tail_sweep_transients() -> void:
	var sweep: NaturalAttackData = load(
			"res://resources/natural_attacks/king_cobra_tail_sweep.tres"
			) as NaturalAttackData
	_expect(sweep != null and sweep.transient_effects.size() == 1,
			"The authored tail sweep should load with one transient.")
	if not sweep:
		return
	var effect: TransientEffectData = sweep.transient_effects[0]
	_setup_world()
	var attacker: Entity = _place_entity("Cobra",
			_make_entity_data([_main_hand], [sweep], []),
			Vector2i(5, 5), false)
	var target: Entity = _place_entity("Hero",
			_make_entity_data([_blood], [], []), Vector2i(6, 5), true)
	_observe_from(target)
	var profile: AttackProfile = Combat.attack_profile(attacker, sweep)

	var hit_landed: bool = false
	for attempt: int in range(50):
		Dice.seed_rng(11000 + attempt)
		_begin_action(attacker)
		_reset_transient_target(target)
		Journal.clear()
		_clear_labels()
		_actions.attack(attacker, target, profile)
		if target.has_property_id(&"stunned"):
			hit_landed = true
			break
	_expect(hit_landed, "The tail sweep should land a hit within tries.")
	_expect(target.has_property_id(&"stunned"),
			"A landed tail sweep should grant stunned.")
	_expect(target.active_transient_effects.size() == 1
			and target.active_transient_effects[0].get("effect") == effect,
			"A landed tail sweep should store its authored transient.")
	if target.active_transient_effects.size() == 1:
		var turns: int = int(
				target.active_transient_effects[0].get("turns_remaining", 0))
		_expect(turns >= effect.min_turns and turns <= effect.max_turns,
				"The granted duration should be within the authored "
				+ "1-3 turns (got %d)." % turns)

	var turns_before: int = 0
	if target.active_transient_effects.size() == 1:
		turns_before = int(
				target.active_transient_effects[0].get("turns_remaining", 0))
	var stacked: bool = false
	for attempt: int in range(50):
		Dice.seed_rng(12000 + attempt)
		_begin_action(attacker)
		target.is_dead = false
		target.hit_points = 50
		Journal.clear()
		_clear_labels()
		_actions.attack(attacker, target, profile)
		if (target.active_transient_effects.size() == 1
				and int(target.active_transient_effects[0].get(
						"turns_remaining", 0)) > turns_before):
			stacked = true
			break
	var turns_after: int = 0
	if target.active_transient_effects.size() == 1:
		turns_after = int(
				target.active_transient_effects[0].get("turns_remaining", 0))
	_expect(stacked
			and target.active_transient_effects.size() == 1
			and target.active_transient_effects[0].get("effect") == effect
			and turns_after >= turns_before + effect.min_turns
			and turns_after <= turns_before + effect.max_turns,
			"A second landed tail sweep should add its duration to the "
			+ "single consolidated entry.")

	var missed: bool = false
	for attempt: int in range(100):
		Dice.seed_rng(13000 + attempt)
		_begin_action(attacker)
		_reset_transient_target(target)
		Journal.clear()
		_clear_labels()
		_actions.attack(attacker, target, profile)
		if _journal_miss_count() == 1:
			missed = true
			break
	_expect(missed, "A tail sweep miss should happen within tries.")
	_expect(not target.has_property_id(&"stunned")
			and target.active_transient_effects.is_empty(),
			"A missed tail sweep should grant nothing.")
	_teardown_world()


func _test_transient_immune_shows_immune() -> void:
	var sweep: NaturalAttackData = load(
			"res://resources/natural_attacks/king_cobra_tail_sweep.tres"
			) as NaturalAttackData
	if not sweep:
		_expect(false, "The authored tail sweep should load.")
		return
	var ward: PropertyData = PropertyData.new()
	ward.id = &"test_stun_ward"
	ward.name = "Stun Ward"
	ward.immunities = [_stunned]
	_setup_world()
	var attacker: Entity = _place_entity("Cobra",
			_make_entity_data([_main_hand], [sweep], []),
			Vector2i(5, 5), false)
	var target: Entity = _place_entity("Hero",
			_make_entity_data([_blood], [], []), Vector2i(6, 5), true)
	_observe_from(target)
	target.add_property(ward)
	_expect(target.has_property_id(&"test_stun_ward"),
			"The ward fixture should actually ward stun grants.")
	var profile: AttackProfile = Combat.attack_profile(attacker, sweep)
	var hit_landed: bool = false
	for attempt: int in range(50):
		Dice.seed_rng(15000 + attempt)
		_begin_action(attacker)
		_reset_transient_target(target)
		Journal.clear()
		_clear_labels()
		_actions.attack(attacker, target, profile)
		if _label_texts().has("IMMUNE"):
			hit_landed = true
			break
	_expect(hit_landed, "The sweep should land on the warded hero.")
	_expect(_label_texts().has("IMMUNE"),
			"An immune target should show IMMUNE over itself.")
	_expect(not target.has_property_id(&"stunned")
			and target.active_transient_effects.is_empty(),
			"An immune target should gain no transient.")
	_teardown_world()


func _test_one_pick_per_action() -> void:
	_setup_world()
	var alpha: NaturalAttackData = _make_attack(
			"Alpha Bite", 1, 4, 0, 2, null)
	var beta: NaturalAttackData = _make_attack(
			"Beta Bite", 1, 4, 0, 2, null)
	var attacker: Entity = _place_entity("Striker",
			_make_entity_data([_main_hand], [alpha, beta], []),
			Vector2i(5, 5), false)
	var target: Entity = _place_entity("Hero",
			_make_entity_data([_blood], [], []), Vector2i(6, 5), true)
	_observe_from(target)
	var landed_twice: bool = false
	var same_attack_both_strikes: bool = false
	var pick_rolled_once: bool = false
	for attempt: int in range(100):
		Dice.seed_rng(14000 + attempt)
		_begin_action(attacker)
		_actions._rng.seed = 77777
		_reset_transient_target(target)
		Journal.clear()
		_clear_labels()
		_actions.attack(attacker, target)
		if _journal_hit_count() != 2:
			continue
		landed_twice = true
		var alpha_lines: int = _journal_lines_with("with its Alpha Bite")
		var beta_lines: int = _journal_lines_with("with its Beta Bite")
		same_attack_both_strikes = (
				(alpha_lines == 2 and beta_lines == 0)
				or (beta_lines == 2 and alpha_lines == 0))
		var probe: RandomNumberGenerator = RandomNumberGenerator.new()
		probe.seed = 77777
		probe.randi_range(1, 2)
		pick_rolled_once = _actions._rng.randf() == probe.randf()
		break
	_expect(landed_twice, "Both strikes should land within tries.")
	_expect(same_attack_both_strikes,
			"All strikes of one action should use the one picked attack.")
	_expect(pick_rolled_once,
			"One action should roll the weighted pick exactly once.")
	_teardown_world()


func _reset_transient_target(target: Entity) -> void:
	target.is_dead = false
	target.clear_afflictions()
	target.active_transient_effects.clear()
	target._update_properties()
	target.hit_points = 50


func _journal_lines_with(text: String) -> int:
	var result: int = 0
	for line: String in Journal.entries:
		if line.contains(text):
			result += 1
	return result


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


func _place_entity(entity_display_name: String, entity_data: EntityData,
		origin: Vector2i, playable: bool) -> Entity:
	var entity: Entity = Entity.new()
	entity.data = entity_data
	entity.display_name = entity_display_name
	entity.walkable = false
	entity.is_playable = playable
	_level.add_child(entity)
	_board.place(entity, origin)
	entity.max_hit_points = 50
	entity.hit_points = 50
	return entity


func _reset_target(target: Entity, hit_points_value: int,
		restored_affliction: AfflictionData = null) -> void:
	target.is_dead = false
	target.clear_afflictions()
	target.hit_points = hit_points_value
	if restored_affliction:
		target.add_affliction(restored_affliction)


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


func _journal_hit_count() -> int:
	var result: int = 0
	for line: String in Journal.entries:
		if line.contains(" hits ") or line.contains("critical hit"):
			result += 1
	return result


func _journal_miss_count() -> int:
	var result: int = 0
	for line: String in Journal.entries:
		if line.contains(" misses "):
			result += 1
	return result


func _journal_slain_count() -> int:
	var result: int = 0
	for line: String in Journal.entries:
		if line.contains(" slays "):
			result += 1
	return result


func _journal_afflicted_count(affliction_name: String) -> int:
	var result: int = 0
	for line: String in Journal.entries:
		if line.contains("afflicted with " + affliction_name):
			result += 1
	return result


func _report_and_finish() -> void:
	if failures.is_empty():
		print("Strike affliction tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _make_entity_data(anatomy: Array[AnatomyData],
		attacks: Array[NaturalAttackData],
		resistance_entries: Array[ResistanceEntry]) -> EntityData:
	var race: RaceData = RaceData.new()
	var body: BodyData = BodyData.new()
	body.anatomy = anatomy
	race.body = body
	var entity_data: EntityData = EntityData.new()
	entity_data.race = race
	entity_data.natural_attacks = attacks
	entity_data.resistances = resistance_entries
	var abilities: AbilityScores = AbilityScores.new()
	abilities.set_score(&"STR", 20)
	abilities.set_score(&"DEX", 10)
	entity_data.base_abilities = abilities
	return entity_data


func _make_attack(display_name: String, dice: int, sides: int, bonus: int,
		strike_count: int, attack_affliction: AttackAffliction) -> NaturalAttackData:
	var attack: NaturalAttackData = NaturalAttackData.new()
	attack.name = display_name
	attack.damage_dice = dice
	attack.damage_sides = sides
	attack.damage_bonus = bonus
	attack.ability = "STR"
	attack.strikes = strike_count
	if attack_affliction:
		attack.afflictions = [attack_affliction]
	return attack


func _make_attack_affliction(affliction: AfflictionData,
		chance_value: float) -> AttackAffliction:
	var attack_affliction: AttackAffliction = AttackAffliction.new()
	attack_affliction.affliction = affliction
	attack_affliction.chance = chance_value
	return attack_affliction


func _make_resistance_entry(
		resistance_type: ResistanceData, percent: int) -> ResistanceEntry:
	var entry: ResistanceEntry = ResistanceEntry.new()
	entry.type = resistance_type
	entry.percent = percent
	return entry


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
