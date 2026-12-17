extends Node

var failures: PackedStringArray = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_average_gain()
	_test_expected_max_hit_points()
	_test_same_kind_same_challenge()
	_test_power_is_monotonic()
	_test_benchmark_inversion()
	_test_benchmark_gear_scaling()
	_test_snap_challenge()
	_test_challenge_override()
	_test_power_bonuses()
	_test_weighted_natural_dpr()
	_test_authored_power_bonuses_in_range()
	_test_xp_for_challenge()
	_test_xp_reward()
	_test_transient_speed_property_xp()
	_test_level_chart()
	_test_breakdown()
	_test_danger()
	_test_null_safety()
	_report_and_finish()


func _test_average_gain() -> void:
	var no_dice: DiceProgression = _make_progression(5, 0, 0, 3)
	_expect_approx(no_dice.average_gain(), 3.0, 0.001,
			"average_gain without dice should be the fixed bonus.")
	var dice: DiceProgression = _make_progression(5, 2, 8, 1)
	_expect_approx(dice.average_gain(), 10.0, 0.001,
			"average_gain of 2d8+1 should be 10.0.")


func _test_expected_max_hit_points() -> void:
	var level_one: Entity = _build_entity({"hp_base": 10})
	_expect(level_one.get_expected_max_hit_points() == 10,
			"Expected HP at level 1 should equal the progression base.")
	level_one.free()

	var previous_expected: int = -1
	for expected_level: int in range(1, 7):
		var leveled: Entity = _build_entity({"level": expected_level})
		var expected_hp: int = leveled.get_expected_max_hit_points()
		_expect(expected_hp > previous_expected,
				"Expected HP should grow monotonically with level.")
		previous_expected = expected_hp
		leveled.free()

	var rolled: Entity = _build_entity({
		"level": 10, "hp_base": 8, "hp_dice_count": 2, "hp_sides": 6,
		"hp_fixed": 0, "con": 12,
	})
	var expected_hp: int = rolled.get_expected_max_hit_points()
	Dice.seed_rng(4242)
	var total_hp: int = 0
	var runs: int = 400
	for _run_index: int in range(runs):
		rolled._init_pools()
		total_hp += rolled.max_hit_points
	var mean_hp: float = float(total_hp) / float(runs)
	_expect(absf(mean_hp - float(expected_hp)) <= 0.05 * float(expected_hp),
			"Expected HP %.2f should match the mean rolled HP %.2f within 5%%."
			% [float(expected_hp), mean_hp])
	rolled.free()


func _test_same_kind_same_challenge() -> void:
	var options: Dictionary = {
		"level": 10, "hp_base": 8, "hp_dice_count": 2, "hp_sides": 6,
		"hp_fixed": 0, "con": 12,
	}
	var first: Entity = _build_entity(options)
	var first_cr: float = Challenge.challenge_rating(first)
	var first_expected: int = first.get_expected_max_hit_points()
	var saw_different_roll: bool = false
	for _attempt: int in range(50):
		var twin: Entity = _build_entity(options)
		if twin.max_hit_points != first.max_hit_points:
			saw_different_roll = true
		_expect(twin.get_expected_max_hit_points() == first_expected,
				"Same-kind entities should share expected HP.")
		_expect(Challenge.challenge_rating(twin) == first_cr,
				"Same-kind same-level entities should share challenge rating.")
		twin.free()
		if saw_different_roll:
			break
	_expect(saw_different_roll,
			"Repeated builds should eventually roll different max HP.")
	first.free()


func _test_power_is_monotonic() -> void:
	var base_power: float = _power_of({})
	_expect(_power_of({"level": 6}) >= base_power,
			"Raising level should never lower power.")
	_expect(_power_of({"con": 16}) >= base_power,
			"Raising CON should never lower power.")
	_expect(_power_of({"str": 16}) >= base_power,
			"Raising STR (damage) should never lower power.")
	_expect(_power_of({"speed": 7.5}) >= base_power,
			"Raising speed should never lower power.")
	_expect(_power_of({"natural_armor": 3}) >= base_power,
			"Raising natural armor should never lower power.")
	_expect(_power_of({"natural_armor": -2}) <= base_power,
			"Lowering AC should never raise power.")


func _test_benchmark_inversion() -> void:
	_expect(Challenge.benchmark_power(0) == Challenge.benchmark_power(1),
			"Benchmark level should clamp at 1.")
	_expect(Challenge.benchmark_power(99) == Challenge.benchmark_power(40),
			"Benchmark level should clamp at 40.")
	var previous_power: float = -1.0
	for bench_level: int in range(1, 41):
		var bench_power: float = Challenge.benchmark_power(bench_level)
		_expect(bench_power > previous_power,
				"Benchmark power should increase with level.")
		previous_power = bench_power
		var bench_ac: float = (
				float(Challenge.BENCH_AC)
				+ Challenge.BENCH_AC_PER_LEVEL * float(bench_level - 1))
		var bench_damage_modifier: float = (
				float(Challenge.BENCH_ATTACK_ABILITY_MOD)
				+ Challenge.BENCH_DAMAGE_PER_LEVEL * float(bench_level - 1))
		var synthetic_damage_bonus: int = (
				roundi(bench_damage_modifier)
				- Challenge.BENCH_ATTACK_ABILITY_MOD)
		var synthetic: Entity = _build_entity({
			"level": bench_level, "str": 14, "con": 14, "dex": 10,
			"natural_armor": roundi(bench_ac) - 10,
			"speed": Challenge.BENCH_SPEED,
			"attack_dice": Challenge.BENCH_DICE,
			"attack_sides": Challenge.BENCH_SIDES,
			"damage_bonus": synthetic_damage_bonus,
			"hp_base": int(Challenge.BENCH_HP_BASE),
			"hp_dice_count": 1, "hp_sides": 8, "hp_fixed": 1,
		})
		# Entity AC and damage modifiers are integers while the benchmark
		# gear growth is fractional (AC +0.25/level, damage +0.5/level), so
		# the rounded-gear synthetic above can only match the benchmark
		# power approximately; measured worst error is about 0.53 CR.
		_expect_approx(Challenge.raw_challenge(synthetic), float(bench_level),
				0.6,
				"Benchmark-matching entity at level %d should invert to CR %d."
				% [bench_level, bench_level])
		synthetic.free()


func _test_benchmark_gear_scaling() -> void:
	_expect_approx(Challenge.benchmark_power(1),
			_no_growth_benchmark_power(1), 0.000001,
			"Level 1 benchmark should match the no-growth benchmark.")
	for bench_level: int in range(2, 41):
		_expect(Challenge.benchmark_power(bench_level)
				> _no_growth_benchmark_power(bench_level),
				"Gear scaling should raise benchmark power at level %d."
				% bench_level)
	var monster_options: Array[Dictionary] = [
		{"level": 10},
		{"level": 20, "hp_base": 80, "str": 16, "con": 14,
				"natural_armor": 2, "attack_dice": 2, "attack_sides": 10},
	]
	for options: Dictionary in monster_options:
		var monster: Entity = _build_entity(options)
		_expect(Challenge.raw_challenge(monster)
				<= _raw_challenge_no_growth(monster) + 0.000001,
				"Gear scaling should never raise a fixed monster's CR.")
		monster.free()


## Benchmark power without gear growth, recomputed from the public
## BENCH_* constants and proficiency bonus.
func _no_growth_benchmark_power(bench_level: int) -> float:
	var expected_hp: float = roundf(
			Challenge.BENCH_HP_BASE
			+ Challenge.BENCH_HP_PER_LEVEL * float(bench_level - 1))
	var defense_factor: float = clampf(
			1.0 + Challenge.AC_STEP * (float(Challenge.BENCH_AC) - 10.0),
			Challenge.DEFENSE_MIN, INF)
	var total_attack_bonus: int = (
			Challenge.BENCH_ATTACK_ABILITY_MOD
			+ Combat.proficiency_bonus(bench_level))
	var average_dice: float = (
			float(Challenge.BENCH_DICE)
			* (float(Challenge.BENCH_SIDES) + 1.0) / 2.0)
	var average_hit: float = maxf(
			0.0, average_dice + float(Challenge.BENCH_ATTACK_ABILITY_MOD))
	var hit_chance: float = clampf(
			(21.0 - float(Challenge.REFERENCE_AC - total_attack_bonus)) / 20.0,
			Challenge.HIT_MIN, Challenge.HIT_MAX)
	var dpr: float = (
			(hit_chance * average_hit + 0.05 * average_dice)
			* (Challenge.BENCH_SPEED / Challenge.REFERENCE_SPEED))
	return sqrt(maxf(expected_hp * defense_factor, 0.0)
			* maxf(dpr, Challenge.DPR_FLOOR))


## [method Challenge.raw_challenge] inverted against the no-growth
## benchmark curve instead of the geared one.
func _raw_challenge_no_growth(entity: Entity) -> float:
	var entity_power: float = Challenge.power(entity)
	if entity_power <= 0.0:
		return 0.0
	var first_power: float = _no_growth_benchmark_power(1)
	if entity_power <= first_power:
		return entity_power / first_power
	for bench_level: int in range(1, 40):
		var low_power: float = _no_growth_benchmark_power(bench_level)
		var high_power: float = _no_growth_benchmark_power(bench_level + 1)
		if entity_power <= high_power:
			return (float(bench_level)
					+ (entity_power - low_power) / (high_power - low_power))
	return 40.0


func _test_snap_challenge() -> void:
	_expect_approx(Challenge.snap_challenge(-2.0), 0.0, 0.001,
			"Negative CR should snap to 0.")
	_expect_approx(Challenge.snap_challenge(0.06), 0.0, 0.001,
			"CR 0.06 is nearest to 0.")
	_expect_approx(Challenge.snap_challenge(0.1), 0.125, 0.001,
			"CR 0.1 should snap to 0.125.")
	_expect_approx(Challenge.snap_challenge(0.3), 0.25, 0.001,
			"CR 0.3 should snap to 0.25.")
	_expect_approx(Challenge.snap_challenge(0.4), 0.5, 0.001,
			"CR 0.4 should snap to 0.5.")
	_expect_approx(Challenge.snap_challenge(0.9), 1.0, 0.001,
			"CR 0.9 should snap to 1.")
	_expect_approx(Challenge.snap_challenge(7.4), 7.0, 0.001,
			"CR 7.4 should snap to 7.")
	_expect_approx(Challenge.snap_challenge(99.0), 40.0, 0.001,
			"CR above 40 should snap to 40.")


func _test_challenge_override() -> void:
	var entity: Entity = _build_entity({})
	(entity.data as EntityData).challenge_override = 6.0
	_expect_approx(Challenge.raw_challenge(entity), 6.0, 0.001,
			"challenge_override should be the raw challenge rating.")
	_expect_approx(Challenge.challenge_rating(entity), 6.0, 0.001,
			"challenge_override should survive snapping unchanged.")
	entity.free()

	var weak: Entity = _build_entity({"level": 1, "hp_base": 1})
	(weak.data as EntityData).challenge_override = 0.25
	_expect_approx(Challenge.raw_challenge(weak), 0.25, 0.001,
			"challenge_override should ignore weak stats.")
	weak.free()


func _test_power_bonuses() -> void:
	var base_power: float = _power_of({"level": 5})
	var boosted: float = _power_of({"level": 5, "property_bonus": 0.2})
	_expect_approx(boosted, base_power * 1.2, base_power * 0.0001,
			"A property power bonus of 0.2 should multiply power by 1.2.")
	var weakened: float = _power_of({"level": 5, "property_bonus": -0.2})
	_expect_approx(weakened, base_power * 0.8, base_power * 0.0001,
			"A negative property power bonus should lower power.")
	var clamped_high: float = _power_of({"level": 5, "property_bonus": 5.0})
	_expect_approx(clamped_high, base_power * 2.0, base_power * 0.0001,
			"Summed power bonuses should clamp at BONUS_MAX.")
	var clamped_low: float = _power_of({"level": 5, "property_bonus": -5.0})
	_expect_approx(clamped_low, base_power * 0.5, base_power * 0.0001,
			"Summed power bonuses should clamp at BONUS_MIN.")

	var striking_base: float = _power_of({"level": 5, "strikes": 2})
	var striking_afflicted: float = _power_of({
		"level": 5, "strikes": 2, "attack_affliction_bonus": 0.4,
		"attack_affliction_chance": 0.5,
	})
	_expect_approx(striking_afflicted, striking_base * 1.3,
			striking_base * 0.0001,
			"An attack affliction should add (1 - 0.5^2) * 0.4 = 0.3.")

	var plain_power: float = _power_of({"level": 5})
	var carried_power: float = _power_of({
		"level": 5, "carried_affliction_bonus": 0.5,
	})
	_expect_approx(carried_power, plain_power, plain_power * 0.0001,
			"A carried affliction should not change power.")


func _test_weighted_natural_dpr() -> void:
	var weak: NaturalAttackData = NaturalAttackData.new()
	weak.name = "Weak Bite"
	weak.damage_dice = 1
	weak.damage_sides = 6
	weak.weight = 3
	var heavy: NaturalAttackData = NaturalAttackData.new()
	heavy.name = "Heavy Bite"
	heavy.damage_dice = 2
	heavy.damage_sides = 6
	heavy.weight = 1
	var attacks: Array[NaturalAttackData] = [weak, heavy]
	var entity: Entity = _build_pool_entity(attacks)
	var total_weight: float = float(weak.weight + heavy.weight)
	var expected_dpr: float = 0.0
	for attack: NaturalAttackData in attacks:
		var profile: AttackProfile = Combat.attack_profile(entity, attack)
		var damage_modifier: int = (
				entity.get_ability_modifier(profile.ability)
				+ entity.get_skill_bonus(profile.skill)
				+ profile.damage_bonus)
		var attack_dpr: float = Challenge._damage_per_round(
				profile.damage_dice, profile.damage_sides,
				float(damage_modifier),
				Combat.attack_bonus(entity, profile), profile.strikes,
				entity.get_effective_speed())
		expected_dpr += float(attack.weight) / total_weight * attack_dpr
	_expect_approx(float(Challenge.breakdown(entity)["dpr"]), expected_dpr,
			0.001,
			"Damage per round should be the weight-averaged expectation "
			+ "of the melee pool.")
	_expect(Challenge.power(entity) == Challenge.power(entity),
			"Repeated power calls should be deterministic, never a "
			+ "single random pick.")
	entity.free()

	var ranged_only: NaturalAttackData = NaturalAttackData.new()
	ranged_only.name = "Spit"
	ranged_only.damage_dice = 4
	ranged_only.damage_sides = 6
	ranged_only.weight = 5
	ranged_only.ranged = true
	var ranged_entity: Entity = _build_pool_entity([ranged_only])
	var unarmed_entity: Entity = _build_pool_entity([])
	_expect_approx(float(Challenge.breakdown(ranged_entity)["dpr"]),
			float(Challenge.breakdown(unarmed_entity)["dpr"]), 0.000001,
			"A ranged-only pool should count as unarmed in CR.")
	ranged_entity.free()
	unarmed_entity.free()


## An entity at level 5 with the given natural attacks and plain 10s, for
## pool-expectation checks; mirrors [_build_entity]'s construction.
func _build_pool_entity(attacks: Array[NaturalAttackData]) -> Entity:
	var entity_data: EntityData = EntityData.new()
	var race: RaceData = RaceData.new()
	race.base_speed = 5.0
	entity_data.race = race
	var abilities: AbilityScores = AbilityScores.new()
	for code: StringName in AbilityScores.CODES:
		abilities.set_score(code, 10)
	entity_data.base_abilities = abilities
	entity_data.hp_progression = _make_progression(10, 1, 6, 0)
	entity_data.natural_attacks = attacks
	var entity: Entity = Entity.new()
	entity.data = entity_data
	entity.level = 5
	entity._update_abilities()
	entity._init_values()
	return entity


func _test_authored_power_bonuses_in_range() -> void:
	var paths: Array[String] = []
	_collect_resource_paths("res://resources", paths)
	var property_count: int = 0
	var affliction_count: int = 0
	for path: String in paths:
		var parent_name: String = path.get_base_dir().get_file()
		if parent_name != "properties" and parent_name != "afflictions":
			continue
		var loaded: Resource = load(path) as Resource
		if loaded is PropertyData:
			property_count += 1
			var property_bonus: float = (loaded as PropertyData).power_bonus
			_expect(property_bonus >= -0.5 and property_bonus <= 1.0,
					"%s power bonus should be within the export range." % path)
		elif loaded is AfflictionData:
			affliction_count += 1
			var affliction_bonus: float = (loaded as AfflictionData).power_bonus
			_expect(affliction_bonus >= -0.5 and affliction_bonus <= 1.0,
					"%s power bonus should be within the export range." % path)
	_expect(property_count > 0, "Authored properties should be scanned.")
	_expect(affliction_count > 0, "Authored afflictions should be scanned.")


func _collect_resource_paths(dir_path: String, results: Array[String]) -> void:
	var dir: DirAccess = DirAccess.open(dir_path)
	if not dir:
		return
	dir.list_dir_begin()
	var file_name: String = dir.get_next()
	while file_name != "":
		if not file_name.begins_with("."):
			var child_path: String = dir_path.path_join(file_name)
			if dir.current_is_dir():
				_collect_resource_paths(child_path, results)
			elif file_name.ends_with(".tres"):
				results.append(child_path)
		file_name = dir.get_next()
	dir.list_dir_end()


func _test_xp_for_challenge() -> void:
	var previous_xp: int = 0
	for step: int in range(0, 161):
		var cr_value: float = float(step) * 0.25
		var xp_value: int = Challenge.xp_for_challenge(cr_value)
		_expect(xp_value >= 1,
				"XP for CR %.2f should be at least 1." % cr_value)
		_expect(xp_value >= previous_xp,
				"XP should be non-decreasing in CR (CR %.2f)." % cr_value)
		previous_xp = xp_value
	for level_value: int in range(1, 40):
		var low_xp: int = int(Helper.LEVEL_CHART.get(level_value, 0))
		var high_xp: int = int(Helper.LEVEL_CHART.get(level_value + 1, 0))
		var expected: int = maxi(1, roundi(
				float(high_xp - low_xp) / Challenge.KILLS_PER_LEVEL))
		_expect(Challenge.xp_for_challenge(float(level_value)) == expected,
				"XP for integer CR %d should follow the level chart." % level_value)
	var sub_one_expected: int = maxi(1, roundi(
			float(int(Helper.LEVEL_CHART.get(2, 0))) * 0.5
			/ Challenge.KILLS_PER_LEVEL))
	_expect(Challenge.xp_for_challenge(0.5) == sub_one_expected,
			"Sub-1 CR XP should scale from the first chart segment.")


func _test_xp_reward() -> void:
	var playable: Entity = _build_entity({})
	playable.is_playable = true
	_expect(Challenge.xp_reward(playable) == 0,
			"A playable entity should pay no XP.")
	playable.free()

	var bare: Entity = Entity.new()
	_expect(Challenge.xp_reward(bare) >= 1,
			"A non-playable entity with no stats should pay at least 1 XP.")
	bare.free()

	var normal: Entity = _build_entity({"level": 5})
	_expect(Challenge.xp_reward(normal)
			== Challenge.xp_for_challenge(Challenge.challenge_rating(normal)),
			"XP reward should equal xp_for_challenge(challenge_rating).")
	normal.free()

	var missing: Entity = null
	_expect(Challenge.xp_reward(missing) == 0,
			"XP reward of a missing entity should be 0.")


func _test_transient_speed_property_xp() -> void:
	var plain_xp: int = _xp_of_speed(5.0)
	var innate_slow_xp: int = _xp_of_speed(2.5)
	var innate_quick_xp: int = _xp_of_speed(7.5)

	# Transient slowness slows the victim but must not cut its XP reward.
	var slowed: Entity = _build_entity({"level": 5})
	var slowed_before: int = Challenge.xp_reward(slowed)
	slowed.apply_transient_effects(
			[_make_transient_property_effect(&"slowness")])
	_expect(is_equal_approx(slowed.get_effective_speed(), 2.5),
			"Precondition: transient slowness should really slow the victim.")
	_expect(is_equal_approx(slowed.get_challenge_speed(), 5.0),
			"Transient slowness should not count toward challenge speed.")
	_expect(Challenge.xp_reward(slowed) == slowed_before
			and slowed_before == plain_xp,
			"A victim worth the same XP slowed or not.")
	slowed.free()

	# Transient quickness likewise must not raise the reward.
	var quickened: Entity = _build_entity({"level": 5})
	var quickened_before: int = Challenge.xp_reward(quickened)
	quickened.apply_transient_effects(
			[_make_transient_property_effect(&"quickness")])
	_expect(is_equal_approx(quickened.get_effective_speed(), 7.5),
			"Precondition: transient quickness should really speed the victim.")
	_expect(is_equal_approx(quickened.get_challenge_speed(), 5.0),
			"Transient quickness should not count toward challenge speed.")
	_expect(Challenge.xp_reward(quickened) == quickened_before
			and quickened_before == plain_xp,
			"A victim worth the same XP quickened or not.")
	quickened.free()

	# Innate speed properties still count in full.
	var innate_slow: Entity = _build_entity({"level": 5})
	(innate_slow.data as EntityData).properties = [_make_property(&"slowness")]
	innate_slow._update_properties()
	_expect(is_equal_approx(innate_slow.get_challenge_speed(), 2.5)
			and Challenge.xp_reward(innate_slow) == innate_slow_xp,
			"Innate slowness should count toward challenge speed and XP.")
	innate_slow.free()

	var innate_quick: Entity = _build_entity({"level": 5})
	(innate_quick.data as EntityData).properties = [
			_make_property(&"quickness")]
	innate_quick._update_properties()
	_expect(is_equal_approx(innate_quick.get_challenge_speed(), 7.5)
			and Challenge.xp_reward(innate_quick) == innate_quick_xp,
			"Innate quickness should count toward challenge speed and XP.")
	innate_quick.free()

	# Equipment speed properties count too, and a transient duplicate of
	# the same property on top changes nothing.
	var equipped: Entity = _build_entity({"level": 5})
	var boots_data: ItemData = ItemData.new()
	boots_data.properties = [_make_property(&"quickness")]
	var boots: Item = Item.new()
	boots.data = boots_data
	var slot: AnatomyData = AnatomyData.new()
	var equipped_body: BodyData = BodyData.new()
	equipped_body.anatomy = [slot]
	((equipped.data as EntityData).race as RaceData).body = equipped_body
	equipped.equipment[slot] = [boots]
	equipped._update_properties()
	_expect(is_equal_approx(equipped.get_effective_speed(), 7.5)
			and is_equal_approx(equipped.get_challenge_speed(), 7.5)
			and Challenge.xp_reward(equipped) == innate_quick_xp,
			"Equipment quickness should count toward challenge speed and XP.")
	equipped.apply_transient_effects(
			[_make_transient_property_effect(&"quickness")])
	_expect(is_equal_approx(equipped.get_challenge_speed(), 7.5)
			and Challenge.xp_reward(equipped) == innate_quick_xp,
			"A transient duplicate of equipped quickness should not "
			+ "change challenge speed or XP.")
	equipped.free()
	boots.free()

	# Mixed sources: innate slowness counts even while a transient
	# quickness brings the effective speed back to plain.
	var mixed: Entity = _build_entity({"level": 5})
	(mixed.data as EntityData).properties = [_make_property(&"slowness")]
	mixed._update_properties()
	mixed.apply_transient_effects(
			[_make_transient_property_effect(&"quickness")])
	_expect(is_equal_approx(mixed.get_effective_speed(), 5.0)
			and is_equal_approx(mixed.get_challenge_speed(), 2.5)
			and Challenge.xp_reward(mixed) == innate_slow_xp,
			"Innate slowness should keep counting under transient quickness.")
	mixed.free()


func _xp_of_speed(speed_value: float) -> int:
	var entity: Entity = _build_entity({"level": 5, "speed": speed_value})
	var result: int = Challenge.xp_reward(entity)
	entity.free()
	return result


func _make_property(property_id: StringName) -> PropertyData:
	var property: PropertyData = PropertyData.new()
	property.id = property_id
	return property


func _make_transient_property_effect(
		property_id: StringName) -> TransientEffectData:
	var effect: TransientEffectData = TransientEffectData.new()
	effect.properties = [_make_property(property_id)]
	effect.min_turns = 2
	effect.max_turns = 2
	return effect


func _test_level_chart() -> void:
	_expect(Helper.LEVEL_CHART.size() == 40,
			"The level chart should have exactly levels 1..40.")
	_expect(int(Helper.LEVEL_CHART.get(1, -1)) == 0,
			"Level 1 should need no XP.")
	var previous_xp: int = -1
	for chart_level: int in range(1, 41):
		_expect(Helper.LEVEL_CHART.has(chart_level),
				"The level chart should contain level %d." % chart_level)
		var threshold: int = int(Helper.LEVEL_CHART.get(chart_level, 0))
		_expect(threshold > previous_xp,
				"The level chart should strictly increase at level %d."
				% chart_level)
		previous_xp = threshold
	for segment_level: int in range(3, 41):
		var segment: int = (
				int(Helper.LEVEL_CHART.get(segment_level, 0))
				- int(Helper.LEVEL_CHART.get(segment_level - 1, 0)))
		var previous_segment: int = (
				int(Helper.LEVEL_CHART.get(segment_level - 1, 0))
				- int(Helper.LEVEL_CHART.get(segment_level - 2, 0)))
		_expect(segment <= 2 * previous_segment,
				"Chart segment at level %d should be at most twice the previous segment."
				% segment_level)
	_expect(Challenge.xp_for_challenge(1.0) >= 5,
			"CR 1 should pay at least 5 XP on the new chart.")
	_expect(Challenge.xp_for_challenge(0.125) >= 1,
			"CR 0.125 should pay at least 1 XP.")
	for round_trip_level: int in range(2, 41):
		var threshold: int = int(
				Helper.LEVEL_CHART.get(round_trip_level, 0))
		_expect(Helper.level_for_xp(threshold) == round_trip_level,
				"level_for_xp at the level %d threshold should return %d."
				% [round_trip_level, round_trip_level])
		_expect(Helper.level_for_xp(threshold - 1) == round_trip_level - 1,
				"level_for_xp just below level %d should return %d."
				% [round_trip_level, round_trip_level - 1])


func _test_breakdown() -> void:
	var entity: Entity = _build_entity({"level": 5, "property_bonus": 0.1})
	var values: Dictionary = Challenge.breakdown(entity)
	_expect_approx(float(values["power"]), Challenge.power(entity), 0.0001,
			"Breakdown power should agree with power().")
	_expect_approx(float(values["raw_cr"]), Challenge.raw_challenge(entity),
			0.0001, "Breakdown raw CR should agree with raw_challenge().")
	_expect_approx(float(values["cr"]), Challenge.challenge_rating(entity),
			0.0001, "Breakdown CR should agree with challenge_rating().")
	_expect(int(values["xp"]) == Challenge.xp_reward(entity),
			"Breakdown XP should agree with xp_reward().")
	_expect(int(values["ac"]) == Combat.armor_class(entity),
			"Breakdown AC should agree with armor_class().")
	_expect(is_finite(float(values["ehp"])) and float(values["ehp"]) > 0.0,
			"Breakdown EHP should be positive and finite.")
	_expect(is_finite(float(values["dpr"])),
			"Breakdown DPR should be finite.")
	entity.free()

	var missing: Entity = null
	var empty_values: Dictionary = Challenge.breakdown(missing)
	_expect(float(empty_values["power"]) == 0.0
			and int(empty_values["xp"]) == 0,
			"Breakdown of a missing entity should be zeroed.")


func _test_danger() -> void:
	var viewer: Entity = _build_entity({"level": 10})
	_expect(_danger_for_cr(10.0, viewer) == Challenge.Danger.FAIR,
			"CR equal to the viewer's level should be FAIR.")
	_expect(_danger_for_cr(40.0, viewer) == Challenge.Danger.DEADLY,
			"CR far above the viewer's level should be DEADLY.")
	_expect(_danger_for_cr(0.0, viewer) == Challenge.Danger.TRIVIAL,
			"CR far below the viewer's level should be TRIVIAL.")
	_expect(_danger_for_cr(7.0, viewer) == Challenge.Danger.TRIVIAL,
			"CR 3 below the viewer should be TRIVIAL.")
	_expect(_danger_for_cr(8.0, viewer) == Challenge.Danger.EASY,
			"CR 2 below the viewer should be EASY.")
	_expect(_danger_for_cr(9.0, viewer) == Challenge.Danger.EASY,
			"CR 1 below the viewer should be EASY.")
	_expect(_danger_for_cr(11.0, viewer) == Challenge.Danger.FAIR,
			"CR 1 above the viewer should be FAIR.")
	_expect(_danger_for_cr(14.0, viewer) == Challenge.Danger.HARD,
			"CR 4 above the viewer should be HARD.")
	_expect(_danger_for_cr(15.0, viewer) == Challenge.Danger.DEADLY,
			"CR 5 above the viewer should be DEADLY.")

	var previous_danger: int = -1
	for cr_value: int in range(0, 41):
		var current_danger: int = int(_danger_for_cr(float(cr_value), viewer))
		_expect(current_danger >= previous_danger,
				"Danger should never get easier as CR grows.")
		previous_danger = current_danger

	var missing_target: Entity = null
	_expect(Challenge.danger(missing_target, viewer)
			== Challenge.Danger.TRIVIAL,
			"Danger of a missing target should be TRIVIAL.")
	_expect(Challenge.danger(viewer, missing_target)
			== Challenge.Danger.TRIVIAL,
			"Danger for a missing viewer should be TRIVIAL.")
	viewer.free()

	_expect(Challenge.danger_name(Challenge.Danger.TRIVIAL) == "Trivial",
			"TRIVIAL should be named Trivial.")
	_expect(Challenge.danger_name(Challenge.Danger.EASY) == "Easy",
			"EASY should be named Easy.")
	_expect(Challenge.danger_name(Challenge.Danger.FAIR) == "Fair",
			"FAIR should be named Fair.")
	_expect(Challenge.danger_name(Challenge.Danger.HARD) == "Hard",
			"HARD should be named Hard.")
	_expect(Challenge.danger_name(Challenge.Danger.DEADLY) == "Deadly",
			"DEADLY should be named Deadly.")


func _danger_for_cr(cr_value: float, viewer: Entity) -> Challenge.Danger:
	var target: Entity = _build_entity({"level": 1})
	(target.data as EntityData).challenge_override = cr_value
	var result: Challenge.Danger = Challenge.danger(target, viewer)
	target.free()
	return result


func _test_null_safety() -> void:
	var bare: Entity = Entity.new()
	_expect(is_finite(Challenge.power(bare)),
			"power should be finite without data.")
	_expect(is_finite(Challenge.raw_challenge(bare)),
			"raw challenge should be finite without data.")
	_expect(is_finite(Challenge.challenge_rating(bare)),
			"challenge rating should be finite without data.")
	_expect(bare.get_expected_max_hit_points() >= 1,
			"Expected HP without data should still be positive.")
	bare.free()

	var dataless: Entity = Entity.new()
	dataless.data = EntityData.new()
	dataless._update_abilities()
	dataless._init_values()
	_expect(is_finite(Challenge.power(dataless)),
			"power should be finite without abilities, race or attacks.")
	_expect(is_finite(Challenge.challenge_rating(dataless)),
			"challenge rating should be finite without abilities, race or attacks.")
	dataless.free()

	var missing: Entity = null
	_expect(Challenge.power(missing) == 0.0,
			"power of a missing entity should be 0.")
	_expect(Challenge.raw_challenge(missing) == 0.0,
			"raw challenge of a missing entity should be 0.")
	_expect(is_finite(Challenge.benchmark_power(0)),
			"benchmark power should be finite at level 0.")


func _report_and_finish() -> void:
	if failures.is_empty():
		print("Challenge tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _power_of(options: Dictionary) -> float:
	var entity: Entity = _build_entity(options)
	var result: float = Challenge.power(entity)
	entity.free()
	return result


func _build_entity(options: Dictionary) -> Entity:
	var entity_data: EntityData = EntityData.new()
	var race: RaceData = RaceData.new()
	race.base_speed = float(options.get("speed", 5.0))
	race.natural_armor = int(options.get("natural_armor", 0))
	entity_data.race = race
	var abilities: AbilityScores = AbilityScores.new()
	abilities.set_score(&"STR", int(options.get("str", 10)))
	abilities.set_score(&"DEX", int(options.get("dex", 10)))
	abilities.set_score(&"CON", int(options.get("con", 10)))
	abilities.set_score(&"INT", 10)
	abilities.set_score(&"WIS", 10)
	abilities.set_score(&"CHA", 10)
	entity_data.base_abilities = abilities
	entity_data.hp_progression = _make_progression(
			int(options.get("hp_base", 10)),
			int(options.get("hp_dice_count", 1)),
			int(options.get("hp_sides", 6)),
			int(options.get("hp_fixed", 0)))
	var attack: NaturalAttackData = NaturalAttackData.new()
	attack.damage_dice = int(options.get("attack_dice", 1))
	attack.damage_sides = int(options.get("attack_sides", 6))
	attack.damage_bonus = int(options.get("damage_bonus", 0))
	attack.attack_bonus = int(options.get("attack_bonus", 0))
	attack.strikes = int(options.get("strikes", 1))
	attack.ability = "STR"
	if options.has("attack_affliction_bonus"):
		var affliction_data: AfflictionData = AfflictionData.new()
		affliction_data.id = &"test_attack_affliction"
		affliction_data.power_bonus = float(options["attack_affliction_bonus"])
		var attack_affliction: AttackAffliction = AttackAffliction.new()
		attack_affliction.affliction = affliction_data
		attack_affliction.chance = float(
				options.get("attack_affliction_chance", 1.0))
		attack.afflictions = [attack_affliction]
	entity_data.natural_attacks = [attack]
	if options.has("property_bonus"):
		var bonus_property: PropertyData = PropertyData.new()
		bonus_property.id = &"test_power_bonus"
		bonus_property.power_bonus = float(options["property_bonus"])
		entity_data.properties = [bonus_property]
	var entity: Entity = Entity.new()
	entity.data = entity_data
	entity.level = int(options.get("level", 1))
	entity._update_abilities()
	entity._init_values()
	if options.has("carried_affliction_bonus"):
		var carried: AfflictionData = AfflictionData.new()
		carried.id = &"test_carried_affliction"
		carried.power_bonus = float(options["carried_affliction_bonus"])
		entity.afflictions.append(carried)
	return entity


func _make_progression(base: int, dice_count: int, dice_sides: int,
		fixed_bonus: int) -> DiceProgression:
	var progression: DiceProgression = DiceProgression.new()
	progression.base = base
	progression.dice_count = dice_count
	progression.dice_sides = dice_sides
	progression.fixed_bonus = fixed_bonus
	return progression


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)


func _expect_approx(actual: float, expected: float, tolerance: float,
		failure: String) -> void:
	if absf(actual - expected) > tolerance:
		failures.append("%s (got %f, expected %f)" % [failure, actual, expected])
