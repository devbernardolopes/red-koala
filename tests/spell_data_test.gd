extends Node

var failures: PackedStringArray = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	var acid_stream: SpellData = load(
			"res://resources/spells/acid_stream.tres") as SpellData
	var healing: SpellData = load(
			"res://resources/spells/healing.tres") as SpellData
	var force_bolt: SpellData = load(
			"res://resources/spells/force_bolt.tres") as SpellData
	var magic_missile: SpellData = load(
			"res://resources/spells/magic_missile.tres") as SpellData
	_expect(acid_stream != null, "Acid Stream data should load.")
	_expect(healing != null, "Healing data should load.")
	_expect(force_bolt != null, "Force Bolt data should load.")
	_expect(magic_missile != null, "Magic Missile data should load.")

	var acid_element: ResistanceData = load(
			"res://resources/resistances/acid.tres") as ResistanceData
	var acid_projectile_scene: PackedScene = load(
			"res://scenes/projectiles/acid_projectile.tscn") as PackedScene
	_expect(acid_element != null, "Acid resistance data should load.")
	_expect(acid_projectile_scene != null,
			"Acid projectile scene should load.")

	if acid_stream:
		_test_acid_stream(acid_stream, acid_element, acid_projectile_scene)
	if healing:
		_test_healing(healing)
	if acid_stream:
		_test_effect_selection(acid_stream)
	if acid_stream and healing:
		_test_kinds(acid_stream, healing)
		_test_spell_helpers(acid_stream)
		_test_magic_sources(acid_stream, healing)
		_test_journal_magic_lines(healing)

	if failures.is_empty():
		print("Spell data tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _test_acid_stream(spell: SpellData, acid_element: ResistanceData,
		acid_projectile_scene: PackedScene) -> void:
	_expect(spell.effects.size() == 6,
			"Acid Stream should have six effects.")
	_expect(spell.damage_type != null,
			"Acid Stream should keep its spell-level damage type.")
	_expect(spell.projectile_scene != null,
			"Acid Stream should have a projectile scene.")
	_expect(spell.projectile_scene == acid_projectile_scene,
			"Acid Stream should use the acid projectile scene.")
	var expected_dice: Array[int] = [2, 3, 4, 5, 6, 7]
	var expected_min_range: Array[int] = [3, 4, 6, 8, 10, 12]
	var expected_max_range: Array[int] = [6, 7, 9, 11, 13, 15]
	var expected_skill_values: Array[int] = [-1000, 0, 200, 500, 1000, 2000]
	for index: int in range(spell.effects.size()):
		var effect: SpellSkillLevel = spell.effects[index]
		_expect(effect != null, "Acid Stream effect %d should exist." % index)
		if not effect:
			continue
		_expect(effect.dice == expected_dice[index],
				"Acid Stream effect %d should roll %d dice."
				% [index, expected_dice[index]])
		_expect(effect.sides == 2,
				"Acid Stream effect %d should roll 2-sided dice." % index)
		_expect(effect.min_range == expected_min_range[index],
				"Acid Stream effect %d should have minimum range %d."
				% [index, expected_min_range[index]])
		_expect(effect.max_range == expected_max_range[index],
				"Acid Stream effect %d should have maximum range %d."
				% [index, expected_max_range[index]])
		_expect(effect.damage_element == acid_element,
				"Acid Stream effect %d should deal acid damage." % index)
		_expect(effect.get_target_kind() == Helper.SpellTarget.DIRECTION,
				"Acid Stream effect %d should target a direction." % index)
		_expect(effect.skill_level != null
				and effect.skill_level.value == expected_skill_values[index],
				"Acid Stream effect %d should be authored for skill value %d."
				% [index, expected_skill_values[index]])


func _test_healing(spell: SpellData) -> void:
	_expect(spell.effects.size() == 6, "Healing should have six effects.")
	var expected_dice: Array[int] = [1, 5, 10, 15, 20, 25]
	var expected_skill_values: Array[int] = [-1000, 0, 200, 500, 1000, 2000]
	for index: int in range(spell.effects.size()):
		var effect: SpellSkillLevel = spell.effects[index]
		_expect(effect != null, "Healing effect %d should exist." % index)
		if not effect:
			continue
		_expect(effect.dice == expected_dice[index],
				"Healing effect %d should roll %d dice."
				% [index, expected_dice[index]])
		_expect(effect.sides == 2,
				"Healing effect %d should roll 2-sided dice." % index)
		_expect(effect.healing_effect,
				"Healing effect %d should be a healing effect." % index)
		_expect(effect.get_target_kind() == Helper.SpellTarget.SELF,
				"Healing effect %d should target SELF." % index)
		_expect(effect.skill_level != null
				and effect.skill_level.value == expected_skill_values[index],
				"Healing effect %d should be authored for skill value %d."
				% [index, expected_skill_values[index]])


func _test_effect_selection(acid_stream: SpellData) -> void:
	# A caster who lacks the spell's school counts as Unskilled.
	var unskilled_caster: Entity = Entity.new()
	_expect(Spells.get_effect(acid_stream, unskilled_caster)
			== acid_stream.effects[0],
			"An Unskilled caster should get the unskilled Acid Stream effect.")
	unskilled_caster.free()

	var specialist_value: int = acid_stream.effects[2].skill_level.value
	var specialist_caster: Entity = Entity.new()
	specialist_caster.skills[acid_stream.school] = specialist_value
	_expect(Spells.get_effect(acid_stream, specialist_caster)
			== acid_stream.effects[2],
			"A caster at the Specialist value should get the specialist effect.")
	specialist_caster.skills[acid_stream.school] = specialist_value - 1
	_expect(Spells.get_effect(acid_stream, specialist_caster)
			== acid_stream.effects[1],
			"A caster value between tiers should get the lower tier's effect.")
	specialist_caster.free()

	# A spell with no school reads the caster as Unskilled too.
	var school_less_effects: Array[SpellSkillLevel] = [
			_make_effect(-1000), _make_effect(0)]
	var school_less_spell: SpellData = _make_spell(null, school_less_effects)
	var school_less_caster: Entity = Entity.new()
	_expect(Spells.get_effect(school_less_spell, school_less_caster)
			== school_less_effects[0],
			"A spell with no school should use the unskilled effect.")
	school_less_caster.free()

	# Below every authored level, the lowest authored effect wins.
	var proficient_first_effects: Array[SpellSkillLevel] = [
			_make_effect(0), _make_effect(200)]
	var proficient_first_spell: SpellData = _make_spell(
			acid_stream.school, proficient_first_effects)
	var below_tiers_caster: Entity = Entity.new()
	_expect(Spells.get_effect(proficient_first_spell, below_tiers_caster)
			== proficient_first_effects[0],
			"A caster below every tier should get the lowest authored effect.")
	below_tiers_caster.free()

	# Null entries and entries without a skill level are skipped.
	var usable_effect: SpellSkillLevel = _make_effect(0)
	var messy_effects: Array[SpellSkillLevel] = []
	messy_effects.append(null)
	messy_effects.append(SpellSkillLevel.new())
	messy_effects.append(usable_effect)
	var messy_spell: SpellData = _make_spell(acid_stream.school, messy_effects)
	var messy_caster: Entity = Entity.new()
	_expect(Spells.get_effect(messy_spell, messy_caster) == usable_effect,
			"Selection should skip null entries and missing skill levels.")
	messy_caster.free()

	var effect_less_spell: SpellData = _make_spell(
			acid_stream.school, [])
	var effect_less_caster: Entity = Entity.new()
	_expect(Spells.get_effect(effect_less_spell, effect_less_caster) == null,
			"A spell with no effects should return null.")
	effect_less_caster.free()


func _test_kinds(acid_stream: SpellData, healing: SpellData) -> void:
	_expect(Spells.get_kind(healing, healing.effects[0])
			== MagicEffectData.Kind.HEALING,
			"Healing should classify as HEALING.")
	_expect(acid_stream.effects[0].damage_type == null,
			"Acid Stream effects should rely on the spell-level damage type.")
	_expect(Spells.get_kind(acid_stream, acid_stream.effects[0])
			== MagicEffectData.Kind.DAMAGE,
			"Acid Stream should classify as DAMAGE through the fallback.")
	_expect(acid_stream.effects[0].get_kind() == MagicEffectData.Kind.NONE,
			"Acid Stream without the fallback should not classify as DAMAGE.")
	_expect(Spells.get_kind(acid_stream, null) == MagicEffectData.Kind.NONE,
			"A missing effect should classify as NONE.")

	var fireball_data: WandData = load(
			"res://resources/items/wands/wand_of_fireball.tres") as WandData
	var healing_wand_data: WandData = load(
			"res://resources/items/wands/wand_of_healing.tres") as WandData
	_expect(fireball_data != null and healing_wand_data != null,
			"Wand data should load for kind checks.")
	if fireball_data:
		var fireball_effect: WandEffectData = fireball_data.get_effect_for(
				Helper.MysticModifier.NONE)
		_expect(fireball_effect != null
				and fireball_effect.get_kind() == MagicEffectData.Kind.DAMAGE,
				"A wand damage effect should still classify as DAMAGE.")
	if healing_wand_data:
		var healing_effect: WandEffectData = healing_wand_data.get_effect_for(
				Helper.MysticModifier.NONE)
		_expect(healing_effect != null
				and healing_effect.get_kind() == MagicEffectData.Kind.HEALING,
				"A wand healing effect should still classify as HEALING.")


func _test_spell_helpers(acid_stream: SpellData) -> void:
	var caster: Entity = Entity.new()
	caster.mana_points = acid_stream.mana_cost - 1
	_expect(not Spells.can_afford(acid_stream, caster),
			"A caster below the mana cost should not afford the spell.")
	_expect(not Spells.knows(acid_stream, caster),
			"A caster who has not learned the spell should not know it.")
	caster.mana_points = acid_stream.mana_cost
	_expect(Spells.can_afford(acid_stream, caster),
			"A caster at the mana cost should afford the spell.")
	caster.known_spells = [acid_stream]
	_expect(Spells.knows(acid_stream, caster),
			"A caster who learned the spell should know it.")
	caster.free()


func _test_magic_sources(acid_stream: SpellData, healing: SpellData) -> void:
	var acid_source: MagicSource = MagicSource.from_spell(
			acid_stream, acid_stream.effects[0])
	_expect(acid_source.kind == MagicSource.Kind.SPELL,
			"A spell source should have kind SPELL.")
	_expect(acid_source.spell == acid_stream
			and acid_source.effect == acid_stream.effects[0],
			"A spell source should carry its spell and effect.")
	_expect(acid_source.projectile_scene == acid_stream.projectile_scene
			and acid_source.projectile_scene != null,
			"A spell source should carry the spell's projectile scene.")
	_expect(acid_source.damage_type_fallback == acid_stream.damage_type,
			"A spell source should fall back to the spell's damage type.")
	_expect(acid_source.get_kind() == MagicEffectData.Kind.DAMAGE,
			"An Acid Stream source should classify as DAMAGE.")
	_expect(acid_source.get_display_name() == "Acid Stream",
			"A spell source should display the spell's name.")

	var healing_source: MagicSource = MagicSource.from_spell(
			healing, healing.effects[0])
	_expect(healing_source.get_kind() == MagicEffectData.Kind.HEALING,
			"A Healing source should classify as HEALING.")
	_expect(healing_source.get_display_name() == "Healing",
			"A Healing source should display the spell's name.")

	var fireball_data: WandData = load(
			"res://resources/items/wands/wand_of_fireball.tres") as WandData
	if fireball_data:
		var wand: Wand = Wand.new()
		wand.data = fireball_data
		var fireball_effect: WandEffectData = fireball_data.get_effect_for(
				Helper.MysticModifier.NONE)
		var wand_source: MagicSource = MagicSource.from_wand(
				wand, fireball_effect)
		_expect(wand_source.kind == MagicSource.Kind.WAND,
				"A wand source should have kind WAND.")
		_expect(wand_source.wand == wand
				and wand_source.effect == fireball_effect,
				"A wand source should carry its wand and effect.")
		_expect(wand_source.projectile_scene
				== fireball_data.projectile_scene
				and wand_source.projectile_scene != null,
				"A wand source should carry the wand data's projectile scene.")
		_expect(wand_source.get_kind() == MagicEffectData.Kind.DAMAGE,
				"A Fireball wand source should classify as DAMAGE.")
		_expect(wand_source.get_display_name() == "Wand of Fireball",
				"A wand source should display the wand's name.")
		wand.free()

	var empty_source: MagicSource = MagicSource.from_spell(null, null)
	_expect(empty_source.get_kind() == MagicEffectData.Kind.NONE,
			"A source without an effect should classify as NONE.")


func _test_journal_magic_lines(healing: SpellData) -> void:
	var actor: Entity = Entity.new()
	actor.display_name = "Aria"
	var source: MagicSource = MagicSource.from_spell(
			healing, healing.effects[0])
	Journal.clear()
	Journal.magic_used(actor, source)
	_expect(Journal.entries == ["Aria cast Healing."],
			"A spell cast should journal as casting the spell.")
	Journal.clear()
	Journal.magic_no_effect(actor, source, actor)
	_expect(Journal.entries
			== ["Aria cast Healing, but it had no effect on Aria."],
			"A spell with no effect should journal casting it.")
	Journal.clear()
	Journal.spell_no_mana(actor, healing)
	_expect(Journal.entries
			== ["Aria does not have enough mana to cast Healing."],
			"Not enough mana should journal the missing mana.")
	actor.free()


func _make_effect(value: int) -> SpellSkillLevel:
	var skill_level_data: SkillLevelData = SkillLevelData.new()
	skill_level_data.value = value
	var spell_effect: SpellSkillLevel = SpellSkillLevel.new()
	spell_effect.skill_level = skill_level_data
	return spell_effect


func _make_spell(school: SkillData,
		spell_effects: Array[SpellSkillLevel]) -> SpellData:
	var synthetic_spell: SpellData = SpellData.new()
	synthetic_spell.school = school
	synthetic_spell.effects = spell_effects
	return synthetic_spell


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
