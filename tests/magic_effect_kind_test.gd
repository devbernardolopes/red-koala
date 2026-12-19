extends Node

var failures: PackedStringArray = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_validate()
	_test_bonus()
	_test_authored_effects()
	_test_pick()
	_test_kind_accessors()
	_report_and_finish()


func _test_validate() -> void:
	var damage_type: DamageData = DamageData.new()

	var no_dice: MagicEffectData = _make_effect(MagicEffectData.Kind.DAMAGE)
	no_dice.damage_type = damage_type
	_expect_flagged(no_dice, null, "dice",
			"DAMAGE without dice should be flagged.")

	var no_sides: MagicEffectData = _make_effect(MagicEffectData.Kind.DAMAGE)
	no_sides.dice = 2
	no_sides.damage_type = damage_type
	_expect_flagged(no_sides, null, "dice",
			"DAMAGE without sides should be flagged.")

	var no_type: MagicEffectData = _make_effect(MagicEffectData.Kind.DAMAGE)
	no_type.dice = 2
	no_type.sides = 6
	_expect_flagged(no_type, null, "damage type",
			"DAMAGE without a resolvable damage type should be flagged.")
	_expect(no_type.validate(damage_type).is_empty(),
			"DAMAGE with a fallback damage type should validate.")

	var valid_damage: MagicEffectData = _make_effect(MagicEffectData.Kind.DAMAGE)
	valid_damage.dice = 2
	valid_damage.sides = 6
	valid_damage.damage_type = damage_type
	_expect(valid_damage.validate().is_empty(),
			"A complete DAMAGE effect should validate.")

	var healing_no_dice: MagicEffectData = _make_effect(
			MagicEffectData.Kind.HEALING)
	_expect_flagged(healing_no_dice, null, "HEALING",
			"HEALING without dice should be flagged.")

	var healing_typed: MagicEffectData = _make_effect(
			MagicEffectData.Kind.HEALING)
	healing_typed.dice = 1
	healing_typed.sides = 4
	healing_typed.damage_type = damage_type
	_expect_flagged(healing_typed, null, "damage type",
			"HEALING with a damage type should be flagged.")

	var teleport_no_flag: MagicEffectData = _make_effect(
			MagicEffectData.Kind.TELEPORT)
	_expect_flagged(teleport_no_flag, null, "TELEPORT",
			"TELEPORT without flags should be flagged.")

	var teleport_typed: MagicEffectData = _make_effect(
			MagicEffectData.Kind.TELEPORT)
	teleport_typed.teleport_item = true
	teleport_typed.damage_type = damage_type
	_expect_flagged(teleport_typed, null, "damage type",
			"TELEPORT with a damage type should be flagged.")

	var valid_teleport: MagicEffectData = _make_effect(
			MagicEffectData.Kind.TELEPORT)
	valid_teleport.teleport_entity = true
	_expect(valid_teleport.validate().is_empty(),
			"A TELEPORT effect with a flag should validate.")

	var valid_healing: MagicEffectData = _make_effect(
			MagicEffectData.Kind.HEALING)
	valid_healing.dice = 1
	valid_healing.sides = 4
	_expect(valid_healing.validate().is_empty(),
			"A complete HEALING effect should validate.")

	var transient_no_effects: MagicEffectData = _make_effect(
			MagicEffectData.Kind.TRANSIENT)
	_expect_flagged(transient_no_effects, null, "TRANSIENT",
			"TRANSIENT without any transient effect should be flagged.")

	var transient_area: MagicEffectData = _make_effect(
			MagicEffectData.Kind.TRANSIENT)
	transient_area.transients = [TransientEffectData.new()]
	transient_area.target_kind = Helper.SpellTarget.AREA
	_expect_flagged(transient_area, null, "TRANSIENT",
			"TRANSIENT with an AREA target should be flagged.")

	var valid_transient_self: MagicEffectData = _make_effect(
			MagicEffectData.Kind.TRANSIENT)
	valid_transient_self.transients = [TransientEffectData.new()]
	_expect(valid_transient_self.validate().is_empty(),
			"A SELF TRANSIENT effect with a transient should validate.")

	var valid_transient_direction: MagicEffectData = _make_effect(
			MagicEffectData.Kind.TRANSIENT)
	valid_transient_direction.transients = [TransientEffectData.new()]
	valid_transient_direction.target_kind = Helper.SpellTarget.DIRECTION
	_expect(valid_transient_direction.validate().is_empty(),
			"A DIRECTION TRANSIENT effect with a transient should validate.")

	var transient_with_path: MagicEffectData = _make_effect(
			MagicEffectData.Kind.TRANSIENT)
	transient_with_path.transients = [TransientEffectData.new()]
	transient_with_path.path_volatiles = [VolatileSpawn.new()]
	_expect_flagged(transient_with_path, null, "path_volatiles",
			"TRANSIENT with path volatiles should be flagged.")

	_expect(MagicEffectData.new().validate().is_empty(),
			"A NONE effect should have no validation errors.")


func _test_bonus() -> void:
	# Cone of Cold's unskilled level is authored as 4d4+4.
	var cone: SpellData = load(
			"res://resources/spells/evocation/cone_of_cold.tres") as SpellData
	_expect(cone != null, "Cone of Cold should load for the bonus checks.")
	var unskilled: SpellSkillLevel = null
	if cone:
		for effect: SpellSkillLevel in cone.effects:
			if effect and effect.skill_level \
					and String(effect.skill_level.id) == "unskilled":
				unskilled = effect
	_expect(unskilled != null, "Cone of Cold should have an unskilled level.")
	if unskilled:
		_expect(unskilled.dice == 4 and unskilled.sides == 4
				and unskilled.bonus == 4,
				"Unskilled Cone of Cold should be 4d4+4.")
		_expect(unskilled.min_roll() == 8 and unskilled.max_roll() == 20,
				"4d4+4 should read as 8-20.")
		Dice.seed_rng(20260214)
		var seen_min: int = unskilled.max_roll()
		var seen_max: int = unskilled.min_roll()
		var in_range: bool = true
		for _roll_index: int in 20000:
			var rolled: int = unskilled.roll()
			in_range = in_range and rolled >= 8 and rolled <= 20
			seen_min = mini(seen_min, rolled)
			seen_max = maxi(seen_max, rolled)
		_expect(in_range, "4d4+4 rolls should stay within [8, 20].")
		_expect(seen_min == 8 and seen_max == 20,
				"4d4+4 rolls should reach both extremes.")

	# A healing effect heals by dice + bonus through the same roll().
	var healing: MagicEffectData = _make_effect(MagicEffectData.Kind.HEALING)
	healing.dice = 2
	healing.sides = 6
	healing.bonus = 3
	Dice.seed_rng(777)
	var heal_in_range: bool = true
	for _roll_index: int in 2000:
		var healed: int = healing.roll()
		heal_in_range = heal_in_range and healed >= 5 and healed <= 15
	_expect(heal_in_range, "2d6+3 healing rolls should stay within [5, 15].")
	_expect(healing.validate().is_empty(),
			"A HEALING effect with a bonus should validate.")

	# Bonus 0 reproduces the old dice-only behaviour exactly.
	var plain: MagicEffectData = _make_effect(MagicEffectData.Kind.DAMAGE)
	plain.dice = 3
	plain.sides = 8
	Dice.seed_rng(31337)
	var expected_total: int = 0
	for _roll_index: int in 100:
		expected_total += Dice.roll(3, 8, 0)
	Dice.seed_rng(31337)
	var actual_total: int = 0
	for _roll_index: int in 100:
		actual_total += plain.roll()
	_expect(actual_total == expected_total,
			"A bonus of 0 should reproduce the old dice-only rolls.")

	# A bonus with no dice is allowed and rolls as just the bonus; with
	# neither dice nor bonus the effect is still flagged.
	var bonus_only: MagicEffectData = _make_effect(MagicEffectData.Kind.HEALING)
	bonus_only.bonus = 4
	_expect(bonus_only.validate().is_empty(),
			"A bonus with no dice should be allowed.")
	_expect(bonus_only.roll() == 4 and bonus_only.min_roll() == 4
			and bonus_only.max_roll() == 4,
			"A bonus-only effect should roll exactly its bonus.")
	var nothing: MagicEffectData = _make_effect(MagicEffectData.Kind.HEALING)
	_expect_flagged(nothing, null, "HEALING",
			"An effect with zero dice and zero bonus should still be flagged.")
	_expect(nothing.roll() == 0,
			"An effect with zero dice and zero bonus should roll 0.")


func _test_authored_effects() -> void:
	var wand_paths: Array[String] = []
	_collect_tres("res://resources/items/wands", wand_paths)
	_expect(not wand_paths.is_empty(), "Should find wand resources to check.")
	for path: String in wand_paths:
		var wand_data: WandData = load(path) as WandData
		_expect(wand_data != null, "WandData should load: %s" % path)
		if not wand_data:
			continue
		for effect: MysticEffectData in wand_data.effects:
			_expect(effect != null, "%s should have no null effects." % path)
			if effect:
				_expect(effect.validate().is_empty(),
						"%s effect %s should validate cleanly."
						% [path, effect.get_kind()])

	var spell_paths: Array[String] = []
	_collect_tres("res://resources/spells", spell_paths)
	_expect(not spell_paths.is_empty(), "Should find spell resources to check.")
	for path: String in spell_paths:
		var spell: SpellData = load(path) as SpellData
		_expect(spell != null, "SpellData should load: %s" % path)
		if not spell:
			continue
		for effect: SpellSkillLevel in spell.effects:
			_expect(effect != null, "%s should have no null effects." % path)
			if effect:
				_expect(effect.validate(spell.damage_type).is_empty(),
						"%s effect %s should validate cleanly."
						% [path, effect.get_kind()])

	var fireball: WandData = load(
			"res://resources/items/wands/wand_of_fireball.tres") as WandData
	_expect(fireball != null
			and fireball.get_effect_for(Helper.MysticModifier.NONE) != null
			and fireball.get_effect_for(Helper.MysticModifier.NONE).get_kind()
			== MagicEffectData.Kind.DAMAGE,
			"Fireball effects should be DAMAGE.")
	var teleport_wand: WandData = load(
			"res://resources/items/wands/wand_of_teleportation.tres") as WandData
	_expect(teleport_wand != null
			and teleport_wand.get_effect_for(Helper.MysticModifier.BLESSED)
			!= null
			and teleport_wand.get_effect_for(Helper.MysticModifier.BLESSED)
			.get_kind() == MagicEffectData.Kind.TELEPORT,
			"Teleportation effects should be TELEPORT.")


func _test_pick() -> void:
	var cursed: MysticEffectData = _make_mystic(Helper.MysticModifier.CURSED)
	var unmodified: MysticEffectData = _make_mystic(Helper.MysticModifier.NONE)
	var blessed: MysticEffectData = _make_mystic(Helper.MysticModifier.BLESSED)
	var effects: Array = [unmodified, cursed, blessed]
	_expect(MysticEffectData.pick(effects, Helper.MysticModifier.BLESSED)
			== blessed,
			"Pick should prefer the exact modifier over NONE.")
	_expect(MysticEffectData.pick(effects, Helper.MysticModifier.CURSED)
			== cursed,
			"Pick should find the exact cursed effect.")
	_expect(MysticEffectData.pick(effects, Helper.MysticModifier.NONE)
			== unmodified,
			"Pick should return the NONE effect for NONE.")

	var no_fallback: Array = [cursed, blessed]
	_expect(MysticEffectData.pick(no_fallback, Helper.MysticModifier.NONE)
			== null,
			"Pick should return null when no exact or NONE effect exists.")

	var with_nulls: Array = [null, unmodified]
	_expect(MysticEffectData.pick(with_nulls, Helper.MysticModifier.NONE)
			== unmodified,
			"Pick should skip null entries.")
	_expect(MysticEffectData.pick([], Helper.MysticModifier.BLESSED) == null,
			"Pick from an empty list should return null.")


func _test_kind_accessors() -> void:
	var healing: MagicEffectData = _make_effect(MagicEffectData.Kind.HEALING)
	healing.target_kind = Helper.SpellTarget.DIRECTION
	_expect(healing.get_kind() == MagicEffectData.Kind.HEALING,
			"get_kind should return the authored kind.")
	_expect(healing.get_target_kind() == Helper.SpellTarget.SELF,
			"HEALING should always target SELF.")

	var damage: MagicEffectData = _make_effect(MagicEffectData.Kind.DAMAGE)
	damage.target_kind = Helper.SpellTarget.DIRECTION
	_expect(damage.get_target_kind() == Helper.SpellTarget.DIRECTION,
			"Other kinds should keep their authored target.")

	_expect(MagicEffectData.new().get_kind() == MagicEffectData.Kind.NONE,
			"A fresh effect should be NONE.")


func _report_and_finish() -> void:
	if failures.is_empty():
		print("Magic effect kind tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _make_effect(effect_kind: MagicEffectData.Kind) -> MagicEffectData:
	var effect: MagicEffectData = MagicEffectData.new()
	effect.kind = effect_kind
	return effect


func _make_mystic(modifier: Helper.MysticModifier) -> MysticEffectData:
	var effect: MysticEffectData = MysticEffectData.new()
	effect.mystic_modifier = modifier
	return effect


func _expect_flagged(effect: MagicEffectData, fallback_damage_type: DamageData,
		needle: String, failure: String) -> void:
	var errors: PackedStringArray = effect.validate(fallback_damage_type)
	var found: bool = false
	for error_text: String in errors:
		if error_text.contains(needle):
			found = true
	_expect(found, failure)


func _collect_tres(dir_path: String, result: Array[String]) -> void:
	var dir: DirAccess = DirAccess.open(dir_path)
	if not dir:
		_expect(false, "Should open directory: %s" % dir_path)
		return
	dir.list_dir_begin()
	var file_name: String = dir.get_next()
	while file_name != "":
		if dir.current_is_dir():
			_collect_tres(dir_path.path_join(file_name), result)
		elif file_name.ends_with(".tres"):
			result.append(dir_path.path_join(file_name))
		file_name = dir.get_next()
	dir.list_dir_end()
	result.sort()


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
