extends Node

var failures: PackedStringArray = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_level_one_values()
	_test_fixed_bonus_catch_up()
	_test_catch_up_matches_level_ups()
	_test_class_wins()
	_test_null_progressions()
	_test_natural_regeneration()
	_test_gain_xp()
	_test_authored_progressions()
	_report_and_finish()


func _test_level_one_values() -> void:
	var class_data: ClassData = ClassData.new()
	class_data.hp_progression = _make_progression(12, 1, 8, 0)
	class_data.mana_progression = _make_progression(4, 1, 4, 0)
	var classed_data: EntityData = _make_kind(
			_make_progression(99, 1, 6, 0), _make_progression(77, 1, 6, 0),
			10, 10)
	var classed: Entity = _make_entity(classed_data, class_data, 1)
	_expect(classed.max_hit_points == 12 and classed.hit_points == 12,
			"Classed level-1 HP should come from the class progression base.")
	_expect(classed.max_mana_points == 4 and classed.mana_points == 4,
			"Classed level-1 mana should come from the class progression.")
	classed.free()

	var classless_data: EntityData = _make_kind(
			_make_progression(9, 1, 6, 0), _make_progression(3, 1, 4, 0),
			10, 10)
	var classless: Entity = _make_entity(classless_data, null, 1)
	_expect(classless.max_hit_points == 9 and classless.hit_points == 9,
			"Classless level-1 HP should come from the entity progression.")
	_expect(classless.max_mana_points == 3 and classless.mana_points == 3,
			"Classless level-1 mana should come from the entity progression.")
	classless.free()


func _test_fixed_bonus_catch_up() -> void:
	var hp_progression: DiceProgression = _make_progression(10, 0, 0, 3)
	_expect(hp_progression.roll_gain() == 3,
			"A progression without dice should gain only its fixed bonus.")
	var entity_data: EntityData = _make_kind(
			hp_progression, _make_progression(2, 0, 0, 1), 14, 10)
	var entity: Entity = _make_entity(entity_data, null, 4)
	# CON 14 gives +2, so each level grants 3 + 2 = 5 HP; WIS 10 gives +0.
	_expect(entity.max_hit_points == 25 and entity.hit_points == 25,
			"Level 4 should start with base plus three fixed HP gains.")
	_expect(entity.max_mana_points == 5 and entity.mana_points == 5,
			"Level 4 should start with base plus three fixed mana gains.")
	entity._init_values()
	_expect(entity.max_hit_points == 25 and entity.max_mana_points == 5,
			"Initialising pools again should give identical values.")
	entity.free()


func _test_catch_up_matches_level_ups() -> void:
	var entity_data: EntityData = _make_kind(
			_make_progression(10, 2, 6, 0), _make_progression(4, 1, 4, 0),
			12, 12)
	var leveled: Entity = _make_entity(entity_data, null, 1)
	Dice.seed_rng(4242)
	for _step: int in range(3):
		leveled._level_up()

	var placed: Entity = _make_entity(entity_data, null, 4)
	Dice.seed_rng(4242)
	placed._init_values()
	_expect(placed.level == 4 and leveled.level == 4,
			"Both entities should end at level 4.")
	_expect(placed.max_hit_points == leveled.max_hit_points
			and placed.max_mana_points == leveled.max_mana_points,
			"Catch-up at placement should equal three real level-ups.")
	_expect(placed.max_hit_points > 10,
			"Catch-up should actually grant the rolled HP gains.")
	leveled.free()
	placed.free()


func _test_class_wins() -> void:
	var class_data: ClassData = ClassData.new()
	class_data.hp_progression = _make_progression(10, 0, 0, 2)
	class_data.mana_progression = _make_progression(6, 0, 0, 1)
	var entity_data: EntityData = _make_kind(
			_make_progression(50, 0, 0, 99), _make_progression(50, 0, 0, 99),
			10, 10)
	var entity: Entity = _make_entity(entity_data, class_data, 3)
	_expect(entity.max_hit_points == 14,
			"Class HP progression should win over the entity's own.")
	_expect(entity.max_mana_points == 8,
			"Class mana progression should win over the entity's own.")
	entity.free()


func _test_null_progressions() -> void:
	var entity_data: EntityData = _make_kind(null, null, 10, 10)
	var entity: Entity = _make_entity(entity_data, null, 3)
	_expect(entity.max_hit_points == 3 and entity.hit_points == 3,
			"Null HP progression should give base 1 plus the minimum gain.")
	_expect(entity.max_mana_points == 0 and entity.mana_points == 0,
			"Null mana progression should give 0 mana.")
	_expect(entity.restore_mana(5) == 0 and entity.mana_points == 0,
			"Restoring mana at max 0 should apply nothing.")
	_expect(not entity.spend_mana(1),
			"Spending mana at max 0 should fail.")
	_expect(entity.spend_mana(0),
			"Spending 0 mana should succeed even at max 0.")
	entity.tick_regeneration()
	entity._level_up()
	_expect(entity.max_hit_points == 4 and entity.max_mana_points == 0,
			"Null progressions should keep granting the minimum HP gain only.")
	entity.free()


func _test_natural_regeneration() -> void:
	# CON 18 (+4) and WIS 8 (-1) give different intervals, so this also
	# pins mana regeneration to WIS rather than reusing the HP interval.
	var entity_data: EntityData = _make_kind(
			_make_progression(50, 0, 0, 0), _make_progression(40, 0, 0, 2),
			18, 8)
	var entity: Entity = _make_entity(entity_data, null, 5)
	var hp_interval: int = Combat.regen_interval(
			entity.get_ability_modifier(&"CON"))
	var mana_interval: int = Combat.regen_interval(
			entity.get_ability_modifier(&"WIS"))
	var amount: int = Combat.regen_amount(entity.level)
	_expect(hp_interval != mana_interval,
			"The regeneration fixture should separate the CON and WIS intervals.")
	_expect(amount > 0 and entity.max_hit_points > amount
			and entity.max_mana_points > amount,
			"The regeneration fixture should leave room below both pools.")
	entity.hit_points = entity.max_hit_points - amount
	entity.mana_points = entity.max_mana_points - amount
	for _tick: int in range(hp_interval - 1):
		entity.tick_regeneration()
	_expect(entity.hit_points == entity.max_hit_points - amount
			and entity.mana_points == entity.max_mana_points - amount,
			"Neither pool should regenerate before its interval elapses.")
	entity.tick_regeneration()
	_expect(entity.hit_points == entity.max_hit_points
			and entity.hp_regen_progress == 0,
			"HP should regenerate by the tick amount at the CON interval.")
	_expect(entity.mana_points == entity.max_mana_points - amount
			and entity.mana_regen_progress == hp_interval,
			"Mana should still be accumulating towards the WIS interval.")
	for _tick: int in range(mana_interval - hp_interval):
		entity.tick_regeneration()
	_expect(entity.mana_points == entity.max_mana_points
			and entity.mana_regen_progress == 0,
			"Mana should regenerate by the tick amount at the WIS interval.")
	for _tick: int in range(3):
		entity.tick_regeneration()
	_expect(entity.hit_points == entity.max_hit_points
			and entity.mana_points == entity.max_mana_points
			and entity.hp_regen_progress == 0
			and entity.mana_regen_progress == 0,
			"Full pools should stay full with both counters held at zero.")
	entity.hit_points = entity.max_hit_points - amount
	entity.mana_points = entity.max_mana_points - amount
	entity.hp_regen_progress = 3
	entity.mana_regen_progress = 4
	entity.is_phasing = true
	entity.tick_regeneration()
	_expect(entity.hit_points == entity.max_hit_points - amount
			and entity.mana_points == entity.max_mana_points - amount
			and entity.hp_regen_progress == 3
			and entity.mana_regen_progress == 4,
			"Phasing should inhibit regeneration without advancing or "
			+ "resetting either counter.")
	entity.free()


func _test_gain_xp() -> void:
	var classless_data: EntityData = _make_kind(
			_make_progression(10, 0, 0, 3), null, 14, 10)
	var classless: Entity = _make_entity(classless_data, null, 1)
	var xp_to_level_two: int = (
			int(Helper.LEVEL_CHART.get(2, 0))
			- int(Helper.LEVEL_CHART.get(1, 0)))
	_expect(classless.gain_xp(xp_to_level_two) == 1 and classless.level == 2,
			"Classless entity should gain a level from XP.")
	_expect(classless.max_hit_points == 15 and classless.hit_points == 15,
			"Classless level-up should grant HP from its own progression.")
	classless.free()

	var class_data: ClassData = ClassData.new()
	class_data.hp_progression = _make_progression(12, 0, 0, 2)
	class_data.mana_progression = _make_progression(5, 0, 0, 0)
	var classed_data: EntityData = _make_kind(
			_make_progression(10, 0, 0, 99), null, 10, 10)
	var classed: Entity = _make_entity(classed_data, class_data, 1)
	var xp_to_level_three: int = (
			int(Helper.LEVEL_CHART.get(3, 0))
			- int(Helper.LEVEL_CHART.get(1, 0)))
	_expect(classed.gain_xp(xp_to_level_three) == 2 and classed.level == 3,
			"Classed entity should gain two levels from XP.")
	_expect(classed.max_hit_points == 16,
			"Classed level-ups should grant HP from the class progression.")
	_expect(classed.max_mana_points == 5,
			"A mana progression without dice or bonus should never gain mana.")
	classed.free()


func _test_authored_progressions() -> void:
	var wizard: ClassData = load(
			"res://resources/classes/wizard.tres") as ClassData
	_expect(wizard != null and wizard.hp_progression != null
			and wizard.hp_progression.base == 10
			and wizard.hp_progression.dice_sides == 6,
			"Wizard HP progression should preserve base 10 and 1d6.")
	_expect(wizard != null and wizard.mana_progression != null
			and wizard.mana_progression.base == 6
			and wizard.mana_progression.dice_sides == 2,
			"Wizard mana progression should preserve base 6 and 1d2.")
	var barbarian: ClassData = load(
			"res://resources/classes/barbarian.tres") as ClassData
	_expect(barbarian != null and barbarian.mana_progression != null
			and barbarian.mana_progression.base == 1
			and barbarian.mana_progression.dice_sides == 1,
			"Barbarian mana progression should preserve base 1 and 1d1.")

	var authored: Dictionary = {
		"res://resources/entities/aberrations/beholder.tres": [220, 50],
		"res://resources/entities/demons/basic_demon.tres": [30, 0],
		"res://resources/entities/dragons/adult_red_dragon.tres": [260, 40],
		"res://resources/entities/dragons/baby_red_dragon.tres": [178, 0],
		"res://resources/entities/echoes/ghost.tres": [22, 0],
		"res://resources/entities/fungi/yellow_mold.tres": [5, 0],
		"res://resources/entities/humans/human.tres": [8, 2],
	}
	for path: Variant in authored.keys():
		var entity_data: EntityData = load(path) as EntityData
		_expect(entity_data != null and entity_data.hp_progression != null,
				"%s should have an HP progression." % path)
		if not entity_data or not entity_data.hp_progression:
			continue
		var expected_bases: Array = authored[path]
		_expect(entity_data.hp_progression.base == int(expected_bases[0]),
				"%s HP base should be %d." % [path, int(expected_bases[0])])
		var expected_mana_base: int = int(expected_bases[1])
		if expected_mana_base == 0:
			_expect(entity_data.mana_progression == null,
					"%s should have no mana progression." % path)
		else:
			_expect(entity_data.mana_progression != null
					and entity_data.mana_progression.base == expected_mana_base,
					"%s mana base should be %d." % [path, expected_mana_base])


func _report_and_finish() -> void:
	if failures.is_empty():
		print("Dice progression tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _make_progression(base: int, dice_count: int, dice_sides: int,
		fixed_bonus: int) -> DiceProgression:
	var progression: DiceProgression = DiceProgression.new()
	progression.base = base
	progression.dice_count = dice_count
	progression.dice_sides = dice_sides
	progression.fixed_bonus = fixed_bonus
	return progression


func _make_kind(hp_progression: DiceProgression,
		mana_progression: DiceProgression,
		con_score: int, wis_score: int) -> EntityData:
	var entity_data: EntityData = EntityData.new()
	entity_data.race = RaceData.new()
	var abilities: AbilityScores = AbilityScores.new()
	abilities.set_score(&"CON", con_score)
	abilities.set_score(&"WIS", wis_score)
	entity_data.base_abilities = abilities
	entity_data.hp_progression = hp_progression
	entity_data.mana_progression = mana_progression
	return entity_data


func _make_entity(entity_data: EntityData, entity_class_data: ClassData,
		start_level: int) -> Entity:
	var entity: Entity = Entity.new()
	entity.data = entity_data
	entity.entity_class = entity_class_data
	entity.level = start_level
	entity._update_abilities()
	entity._init_values()
	return entity


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
