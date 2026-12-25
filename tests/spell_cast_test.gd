extends Node

var failures: PackedStringArray = []
var _main_hand: AnatomyData = null
var _offhand: AnatomyData = null
var _quiver: AnatomyData = null
var _mouth: AnatomyData = null
var _enlightened_mind: AnatomyData = null
var _mind: AnatomyData = null
var _confusion: PropertyData = null
var _acid_element: ResistanceData = null
var _acid_projectile_scene: PackedScene = null
var _healing_spell: SpellData = null
var _acid_spell: SpellData = null
var _race_data: RaceData = null
var _caster_data: EntityData = null
var _level: Level = null
var _board: Board = null
var _actions: EntityActions = null
var _created_entities: Array[Entity] = []
var _created_items: Array[Item] = []
var _stats_emitted_count: int = 0


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_main_hand = load(
			"res://resources/bodyparts/shared/main_hand.tres") as AnatomyData
	_offhand = load(
			"res://resources/bodyparts/shared/offhand.tres") as AnatomyData
	_quiver = load(
			"res://resources/bodyparts/shared/quiver.tres") as AnatomyData
	_mouth = load(
			"res://resources/bodyparts/flesh/mouth.tres") as AnatomyData
	_enlightened_mind = load(
			"res://resources/bodyparts/shared/enlightened_mind.tres") as AnatomyData
	_mind = load(
			"res://resources/bodyparts/shared/mind.tres") as AnatomyData
	_confusion = load(
			"res://resources/properties/confusion.tres") as PropertyData
	_acid_element = load(
			"res://resources/resistances/acid.tres") as ResistanceData
	_acid_projectile_scene = load(
			"res://scenes/projectiles/acid_projectile.tscn") as PackedScene
	_healing_spell = load(
			"res://resources/spells/clerical/healing.tres") as SpellData
	_acid_spell = load(
			"res://resources/spells/evocation/acid_stream.tres") as SpellData
	_expect(_main_hand != null and _offhand != null and _quiver != null
			and _mouth != null and _enlightened_mind != null
			and _mind != null and _confusion != null,
			"Body part and confusion data should load.")
	_expect(_acid_element != null and _acid_projectile_scene != null,
			"Acid element and projectile scene should load.")
	_expect(_healing_spell != null and _acid_spell != null,
			"Healing and Acid Stream data should load.")
	_test_spend_mana()
	_test_starter_content()
	if (_main_hand and _offhand and _quiver and _mouth
			and _enlightened_mind and _mind and _confusion
			and _acid_element
			and _acid_projectile_scene and _healing_spell and _acid_spell):
		_race_data = RaceData.new()
		_race_data.body = BodyData.new()
		# The authored mouth speaks, so the shared caster fixture passes
		# the CAN'T SPEAK gate; dedicated tests below use other bodies.
		var anatomy: Array[AnatomyData] = [
			_main_hand, _offhand, _quiver, _mouth]
		_race_data.body.anatomy = anatomy
		_caster_data = EntityData.new()
		_caster_data.race = _race_data
		_level = Level.new()
		_board = Board.new()
		_board.name = "Board"
		_level.add_child(_board)
		add_child(_level)
		_level.ensure_references()
		_actions = EntityActions.new()
		add_child(_actions)
		_test_healing_full_hp()
		_test_healing_damaged()
		_test_not_enough_mana()
		_test_unknown_spell()
		_test_mouthless_cannot_cast()
		_test_enlightened_mind_can_cast()
		_test_confused_cannot_cast()
		_test_speech_checked_before_confusion()
		await _test_acid_hits()
		_test_acid_wall_stops_trace()
		_test_acid_falls_short()
		_test_acid_immune()
		_test_acid_kill_awards_xp_once()
		_test_acid_self_hits()
		_test_acid_self_immune()
		_test_acid_self_kill()
		_test_teleport_spell_self()
		_test_area_effect_rejected()
		_test_no_effects_rejected()
		_test_spell_and_wand_sequence()

	if is_instance_valid(_actions):
		_actions.free()
	if is_instance_valid(_level):
		_level.free()
	for entity: Entity in _created_entities:
		if is_instance_valid(entity):
			entity.free()
	for item: Item in _created_items:
		if is_instance_valid(item):
			item.free()
	if failures.is_empty():
		print("Spell cast tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _test_spend_mana() -> void:
	var entity: Entity = Entity.new()
	entity.mana_points = 5
	entity.max_mana_points = 10
	_expect(not entity.spend_mana(-1) and entity.mana_points == 5,
			"Spending a negative amount should fail and change nothing.")
	_expect(not entity.spend_mana(6) and entity.mana_points == 5,
			"Spending more mana than available should fail and change nothing.")
	_stats_emitted_count = 0
	entity.stats_changed.connect(_on_stats_changed)
	_expect(entity.spend_mana(2) and entity.mana_points == 3
			and _stats_emitted_count == 1,
			"Spending mana should subtract it and emit stats_changed once.")
	_expect(entity.spend_mana(0) and entity.mana_points == 3
			and _stats_emitted_count == 1,
			"Spending zero mana should succeed without emitting stats_changed.")
	_expect(entity.spend_mana(3) and entity.mana_points == 0
			and _stats_emitted_count == 2,
			"Spending the remaining mana should succeed and emit again.")
	entity.free()


func _on_stats_changed() -> void:
	_stats_emitted_count += 1


func _test_starter_content() -> void:
	# Exact dice and ranges are retuned during playtesting, so this checks
	# the structural contract every tier must keep instead of pinning the
	# current numbers: six DAMAGE tiers in DIRECTION, validating cleanly,
	# with dice, ranges and skill thresholds rising per tier.
	var force_bolt: SpellData = load(
			"res://resources/spells/evocation/force_bolt.tres") as SpellData
	var magic_missile: SpellData = load(
			"res://resources/spells/evocation/magic_missile.tres") as SpellData
	_expect(force_bolt != null and magic_missile != null,
			"Force Bolt and Magic Missile should load.")
	if not force_bolt or not magic_missile:
		return
	_expect(force_bolt.effects.size() == 6
			and magic_missile.effects.size() == 6,
			"Both starter spells should have six effects.")
	_expect(force_bolt.projectile_scene != null
			and magic_missile.projectile_scene != null,
			"Both starter spells should have a projectile scene.")
	_expect(force_bolt.damage_type != null
			and magic_missile.damage_type != null,
			"Both starter spells should keep their damage types.")
	_expect(force_bolt.mana_cost > 0 and magic_missile.mana_cost > 0,
			"Both starter spells should cost mana.")
	var starter_spells: Array[SpellData] = [force_bolt, magic_missile]
	for spell: SpellData in starter_spells:
		var previous_dice: int = 0
		var previous_min_range: int = 0
		var previous_max_range: int = 0
		var previous_skill_value: int = 0
		for index: int in range(spell.effects.size()):
			var effect: SpellSkillLevel = spell.effects[index]
			_expect(effect != null,
					"%s effect %d should exist." % [spell.name, index])
			if not effect:
				continue
			_expect(effect.get_kind() == MagicEffectData.Kind.DAMAGE
					and effect.get_target_kind()
					== Helper.SpellTarget.DIRECTION
					and effect.validate(spell.damage_type).is_empty(),
					"%s effect %d should be a valid DAMAGE effect."
					% [spell.name, index])
			var skill_value: int = (
					effect.skill_level.value if effect.skill_level else 0)
			_expect(effect.dice > previous_dice and effect.sides > 0
					and effect.min_range >= 1
					and effect.min_range < effect.max_range
					and effect.min_range >= previous_min_range
					and effect.max_range >= previous_max_range
					and effect.skill_level != null
					and (index == 0 or skill_value > previous_skill_value),
					"%s effect %d should rise over the previous tier."
					% [spell.name, index])
			previous_dice = effect.dice
			previous_min_range = effect.min_range
			previous_max_range = effect.max_range
			previous_skill_value = skill_value
	var projectile: Projectile = (
			force_bolt.projectile_scene.instantiate() as Projectile)
	_expect(projectile != null,
			"The starter projectile scene root should be a Projectile.")
	if projectile:
		projectile.free()


func _test_healing_full_hp() -> void:
	var caster: Entity = _make_caster("Aria", Vector2i(0, 0),
			[_healing_spell], 20)
	caster.max_hit_points = 50
	caster.hit_points = 50
	var skill_before: int = caster.get_skill_level(_healing_spell.school)
	_begin_action(caster)
	Journal.clear()
	_expect(_actions.cast_spell(caster, _healing_spell, Vector2i.ZERO),
			"Healing at full health should cast successfully.")
	_expect(_actions.has_acted(),
			"Healing at full health should spend the turn.")
	_expect(_actions.last_cost == TurnManager.ACTION_COST,
			"A cast should cost one action.")
	_expect(caster.hit_points == 50,
			"Healing at full health should not change hit points.")
	_expect(caster.mana_points == 20 - _healing_spell.mana_cost,
			"A cast should spend the spell's mana cost.")
	_expect(caster.get_skill_level(_healing_spell.school)
			== skill_before + EntityActions.SPELL_CAST_SKILL_XP,
			"A cast should exercise the school by SPELL_CAST_SKILL_XP.")
	_expect(Journal.entries == [
			"Aria cast Healing.", "Aria already felt fine."],
			"Full-health healing should journal the cast and feeling fine.")


func _test_healing_damaged() -> void:
	var caster: Entity = _make_caster("Aria", Vector2i(0, 10),
			[_healing_spell], 20)
	caster.max_hit_points = 50
	caster.hit_points = 10
	Dice.seed_rng(4242)
	var expected: int = Dice.rng.randi_range(1, 2)
	Dice.seed_rng(4242)
	_begin_action(caster)
	Journal.clear()
	_expect(_actions.cast_spell(caster, _healing_spell, Vector2i.ZERO),
			"Healing a damaged caster should succeed.")
	_expect(caster.hit_points == 10 + expected,
			"Unskilled Healing should heal %d (1d2), got %d."
			% [expected, caster.hit_points - 10])
	_expect(caster.mana_points == 20 - _healing_spell.mana_cost,
			"A damaging healing cast should spend mana.")


func _test_not_enough_mana() -> void:
	var caster: Entity = _make_caster("Aria", Vector2i(0, 20),
			[_healing_spell], _healing_spell.mana_cost - 1)
	var skill_before: int = caster.get_skill_level(_healing_spell.school)
	_begin_action(caster)
	Journal.clear()
	_expect(not _actions.cast_spell(caster, _healing_spell, Vector2i.ZERO),
			"Casting without enough mana should be refused.")
	_expect(not _actions.has_acted(),
			"A refused cast should not spend the turn.")
	_expect(caster.mana_points == _healing_spell.mana_cost - 1,
			"A refused cast should not spend mana.")
	_expect(caster.get_skill_level(_healing_spell.school) == skill_before,
			"A refused cast should not exercise the school.")
	_expect(Journal.entries
			== ["Aria does not have enough mana to cast Healing."],
			"A refused cast should journal the missing mana.")


func _test_unknown_spell() -> void:
	var caster: Entity = _make_caster("Aria", Vector2i(0, 25), [], 20)
	_begin_action(caster)
	Journal.clear()
	_expect(not _actions.cast_spell(caster, _healing_spell, Vector2i.ZERO),
			"Casting an unknown spell should be refused.")
	_expect(not _actions.has_acted() and caster.mana_points == 20,
			"An unknown spell should spend neither turn nor mana.")


func _test_mouthless_cannot_cast() -> void:
	var silent_data: EntityData = EntityData.new()
	var silent_body: BodyData = BodyData.new()
	silent_body.anatomy = [_main_hand]
	silent_data.body = silent_body
	var caster: Entity = _make_entity("Aria", silent_data, Vector2i(0, 110))
	caster.is_playable = true
	caster.known_spells = [_healing_spell]
	caster.max_mana_points = 200
	caster.mana_points = 20
	_expect(not caster.can_speak_with_body(),
			"The mouthless fixture should have no speaking part.")
	var labels_before: Array[String] = _floating_label_texts(_level)
	_begin_action(caster)
	Journal.clear()
	_expect(not _actions.cast_spell(caster, _healing_spell, Vector2i.ZERO),
			"A caster with no speaking part should not cast.")
	_expect(not _actions.has_acted(),
			"A CAN'T SPEAK refusal should not spend the turn.")
	_expect(caster.mana_points == 20,
			"A CAN'T SPEAK refusal should spend no mana.")
	_expect(Journal.entries == ["Aria can't speak."],
			"A CAN'T SPEAK refusal should journal only the speech refusal.")
	var labels_after: Array[String] = _floating_label_texts(_level)
	_expect(labels_after.size() == labels_before.size() + 1
			and not labels_after.is_empty()
			and labels_after[labels_after.size() - 1] == "CAN'T SPEAK",
			"A CAN'T SPEAK refusal should label the caster.")

	# Speech is checked before mana, so a mouthless caster with no mana
	# still gets the speech refusal, not the mana one.
	caster.mana_points = 0
	_begin_action(caster)
	Journal.clear()
	_expect(not _actions.cast_spell(caster, _healing_spell, Vector2i.ZERO),
			"A mouthless caster should not cast even without mana.")
	_expect(Journal.entries == ["Aria can't speak."],
			"The speech refusal should win over the mana refusal.")
	_expect(caster.mana_points == 0 and not _actions.has_acted(),
			"A mouthless, mana-less cast should spend nothing.")


func _test_enlightened_mind_can_cast() -> void:
	_expect(_enlightened_mind.can_speak and _mouth.can_speak,
			"The enlightened mind and mouth fixtures should speak.")
	var mind_data: EntityData = EntityData.new()
	var mind_body: BodyData = BodyData.new()
	mind_body.anatomy = [_enlightened_mind]
	mind_data.body = mind_body
	var caster: Entity = _make_entity("Aria", mind_data, Vector2i(0, 120))
	caster.known_spells = [_healing_spell]
	caster.max_mana_points = 200
	caster.mana_points = 20
	_expect(
			caster.can_speak_with_body()
			and not caster.get_body().anatomy.has(_mouth),
			"An enlightened-mind-only body should speak without a mouth.")
	_begin_action(caster)
	Journal.clear()
	_expect(_actions.cast_spell(caster, _healing_spell, Vector2i.ZERO),
			"A caster whose only part is an enlightened mind should cast.")
	_expect(_actions.has_acted(),
			"An enlightened-mind cast should spend the turn.")
	_expect(caster.mana_points == 20 - _healing_spell.mana_cost,
			"An enlightened-mind cast should spend mana.")


func _test_confused_cannot_cast() -> void:
	_expect(_mind.can_be_confused
			and _confusion.required_anatomy_flag == &"can_be_confused",
			"The mind and confusion fixtures should pair up.")
	var confused_data: EntityData = EntityData.new()
	var confused_body: BodyData = BodyData.new()
	confused_body.anatomy = [_mind, _mouth]
	confused_data.body = confused_body
	var caster: Entity = _make_entity("Aria", confused_data, Vector2i(0, 130))
	caster.is_playable = true
	caster.known_spells = [_healing_spell]
	caster.max_mana_points = 200
	caster.mana_points = 20
	caster.add_property(_confusion)
	_expect(caster.has_property_id(&"confusion"),
			"The confused fixture should actually be confused.")
	var labels_before: Array[String] = _floating_label_texts(_level)
	_begin_action(caster)
	Journal.clear()
	_expect(not _actions.cast_spell(caster, _healing_spell, Vector2i.ZERO),
			"A confused caster should not cast.")
	_expect(not _actions.has_acted(),
			"A CONFUSED refusal should not spend the turn.")
	_expect(caster.mana_points == 20,
			"A CONFUSED refusal should spend no mana.")
	_expect(Journal.entries == ["Aria is too confused to concentrate."],
			"A CONFUSED refusal should journal only the confusion line.")
	var labels_after: Array[String] = _floating_label_texts(_level)
	_expect(labels_after.size() == labels_before.size() + 1
			and not labels_after.is_empty()
			and labels_after[labels_after.size() - 1] == "CONFUSED",
			"A CONFUSED refusal should label the caster.")

	# Confusion is checked before mana, so a confused caster with no mana
	# still gets the confusion refusal, not the mana one.
	caster.mana_points = 0
	_begin_action(caster)
	Journal.clear()
	_expect(not _actions.cast_spell(caster, _healing_spell, Vector2i.ZERO),
			"A confused caster should not cast even without mana.")
	_expect(Journal.entries == ["Aria is too confused to concentrate."],
			"The confusion refusal should win over the mana refusal.")
	_expect(caster.mana_points == 0 and not _actions.has_acted(),
			"A confused, mana-less cast should spend nothing.")


func _test_speech_checked_before_confusion() -> void:
	var silent_data: EntityData = EntityData.new()
	var silent_body: BodyData = BodyData.new()
	silent_body.anatomy = [_mind]
	silent_data.body = silent_body
	var caster: Entity = _make_entity("Aria", silent_data, Vector2i(0, 140))
	caster.is_playable = true
	caster.known_spells = [_healing_spell]
	caster.max_mana_points = 200
	caster.mana_points = 20
	caster.add_property(_confusion)
	_expect(caster.has_property_id(&"confusion")
			and not caster.can_speak_with_body(),
			"The fixture should be confused and speechless.")
	_begin_action(caster)
	Journal.clear()
	_expect(not _actions.cast_spell(caster, _healing_spell, Vector2i.ZERO),
			"A speechless confused caster should not cast.")
	_expect(Journal.entries == ["Aria can't speak."],
			"The speech refusal should win over confusion.")
	_expect(caster.mana_points == 20 and not _actions.has_acted(),
			"A speech-first refusal should spend nothing.")


func _floating_label_texts(the_level: Level) -> Array[String]:
	var texts: Array[String] = []
	for child: Node in the_level.get_children():
		if child is FloatingLabel:
			texts.append((child.get_node("%Label") as Label).text)
	return texts


func _test_acid_hits() -> void:
	var caster: Entity = _make_caster("Aria", Vector2i(0, 30),
			[_acid_spell], 100)
	var target: Entity = _make_entity("Goblin", _caster_data, Vector2i(3, 30))
	target.max_hit_points = 50
	target.hit_points = 50
	_begin_action(caster)
	Journal.clear()
	_expect(_actions.cast_spell(caster, _acid_spell, Vector2i.RIGHT),
			"An Acid Stream cast should succeed.")
	_expect(_actions.has_acted(), "An Acid Stream cast should spend the turn.")
	_expect(caster.mana_points == 100 - _acid_spell.mana_cost,
			"An Acid Stream cast should spend its mana cost.")
	var dealt: int = 50 - target.hit_points
	_expect(dealt >= 2 and dealt <= 4,
			"Unskilled Acid Stream (2d2) should deal 2-4, got %d." % dealt)
	_expect(Journal.entries.size() == 2
			and Journal.entries[0] == "Aria cast Acid Stream."
			and Journal.entries[1]
					== "Aria hit Goblin with Acid Stream for %d damage."
					% dealt,
			"An Acid Stream cast should journal the cast then the hit.")
	_expect(not _actions.last_attack_killed,
			"A non-killing cast should not set last_attack_killed.")
	var projectiles: Node2D = _level.get_projectiles_node()
	_expect(projectiles.get_child_count() == 1,
			"An Acid Stream cast should spawn one projectile.")
	if projectiles.get_child_count() == 1:
		var spawned: Node = projectiles.get_child(0)
		_expect(spawned is Projectile
				and not _board.get_elements_at(Vector2i(3, 30)).has(
						spawned as Base),
				"A spell projectile should be a Projectile outside the board.")
	await get_tree().process_frame
	await get_tree().create_timer(0.05).timeout
	_expect(projectiles.get_child_count() == 0,
			"A spell projectile should be freed after the cast in tests.")

	# Specialist tier: the 4d2 effect.
	var specialist_caster: Entity = _make_caster("Aria", Vector2i(0, 40),
			[_acid_spell], 100)
	specialist_caster.skills[_acid_spell.school] = (
			_acid_spell.effects[2].skill_level.value)
	var specialist_target: Entity = _make_entity(
			"Goblin", _caster_data, Vector2i(3, 40))
	specialist_target.max_hit_points = 50
	specialist_target.hit_points = 50
	_begin_action(specialist_caster)
	Journal.clear()
	_expect(_actions.cast_spell(
			specialist_caster, _acid_spell, Vector2i.RIGHT),
			"A specialist Acid Stream cast should succeed.")
	var specialist_dealt: int = 50 - specialist_target.hit_points
	_expect(specialist_dealt >= 4 and specialist_dealt <= 8,
			"Specialist Acid Stream (4d2) should deal 4-8, got %d."
			% specialist_dealt)
	_expect(specialist_caster.mana_points == 100 - _acid_spell.mana_cost,
			"A specialist cast should spend the same mana cost.")


func _test_acid_wall_stops_trace() -> void:
	var caster: Entity = _make_caster("Aria", Vector2i(0, 50),
			[_acid_spell], 100)
	var target: Entity = _make_entity("Goblin", _caster_data, Vector2i(3, 50))
	target.max_hit_points = 50
	target.hit_points = 50
	var wall_terrain: TerrainData = TerrainData.new()
	wall_terrain.walkable = false
	_board.set_terrain(Vector2i(2, 50), wall_terrain)
	_begin_action(caster)
	Journal.clear()
	_expect(_actions.cast_spell(caster, _acid_spell, Vector2i.RIGHT),
			"An Acid Stream stopped by a wall should still cast.")
	_expect(target.hit_points == 50,
			"A wall at distance 2 should stop the trace before the target.")
	_expect(caster.mana_points == 100 - _acid_spell.mana_cost,
			"A blocked cast should still spend mana.")
	_expect(Journal.entries.size() == 1
			and Journal.entries[0] == "Aria cast Acid Stream.",
			"A blocked cast should only journal the cast.")


func _test_acid_falls_short() -> void:
	var short_spell: SpellData = _make_damage_spell("Short Spell", 3, 1, 1)
	var caster: Entity = _make_caster("Aria", Vector2i(0, 60),
			[short_spell], 10)
	var target: Entity = _make_entity("Goblin", _caster_data, Vector2i(3, 60))
	target.max_hit_points = 50
	target.hit_points = 50
	_begin_action(caster)
	Journal.clear()
	_expect(_actions.cast_spell(caster, short_spell, Vector2i.RIGHT),
			"A short-range cast should succeed.")
	_expect(target.hit_points == 50,
			"A range-1 cast should fall short of a target at distance 3.")
	_expect(caster.mana_points == 7,
			"A short-range cast should still spend mana.")


func _test_acid_immune() -> void:
	var resistant_data: EntityData = EntityData.new()
	resistant_data.race = _race_data
	var entry: ResistanceEntry = ResistanceEntry.new()
	entry.type = _acid_element
	entry.percent = 100
	var entries_list: Array[ResistanceEntry] = [entry]
	resistant_data.resistances = entries_list
	var caster: Entity = _make_caster("Aria", Vector2i(0, 70),
			[_acid_spell], 100)
	var target: Entity = _make_entity(
			"Goblin", resistant_data, Vector2i(3, 70))
	target.max_hit_points = 50
	target.hit_points = 50
	_begin_action(caster)
	Journal.clear()
	_expect(_actions.cast_spell(caster, _acid_spell, Vector2i.RIGHT),
			"An immune target should not make the cast fail.")
	_expect(target.hit_points == 50,
			"A fully acid-resistant target should take no damage.")
	_expect(caster.mana_points == 100 - _acid_spell.mana_cost,
			"An immune hit should still spend mana.")
	_expect(Journal.entries.size() == 2
			and Journal.entries[1]
					== "Aria cast Acid Stream, but it had no effect on Goblin.",
			"An immune hit should journal no effect.")


func _test_acid_kill_awards_xp_once() -> void:
	var victim_data: EntityData = EntityData.new()
	victim_data.race = _race_data
	victim_data.challenge_override = 5.0
	var expected_xp: int = Challenge.xp_for_challenge(5.0)
	_expect(expected_xp > 0, "CR 5 should pay a positive XP reward.")
	var caster: Entity = _make_caster("Aria", Vector2i(0, 80),
			[_acid_spell], 100)
	var target: Entity = _make_entity(
			"Goblin", victim_data, Vector2i(3, 80))
	target.max_hit_points = 50
	target.hit_points = 2
	_begin_action(caster)
	Journal.clear()
	_expect(_actions.cast_spell(caster, _acid_spell, Vector2i.RIGHT),
			"A killing Acid Stream cast should succeed.")
	_expect(target.is_dead, "A killing cast should leave the target dead.")
	_expect(_actions.last_attack_killed,
			"A killing cast should set last_attack_killed.")
	_expect(caster.xp == expected_xp,
			"A killing cast should award the victim's XP.")
	_expect(Journal.entries.count("Aria gains %d XP." % expected_xp) == 1,
			"A killing cast should award XP exactly once.")
	_expect(Journal.entries.size() == 4
			and Journal.entries[2] == "Aria slays Goblin."
			and Journal.entries[3] == "Aria gains %d XP." % expected_xp,
			"A killing cast should journal hit, slain and XP in order.")


func _test_acid_self_hits() -> void:
	var caster: Entity = _make_caster("Aria", Vector2i(0, 110),
			[_acid_spell], 100)
	caster.max_hit_points = 50
	caster.hit_points = 50
	caster.face(Vector2i.LEFT)
	var facing_before: Helper.Facing = caster.facing
	var skill_before: int = int(caster.skills.get(
			_acid_spell.school, SkillProgression.min_value()))
	var projectiles: Node2D = _level.get_projectiles_node()
	var projectiles_before: int = projectiles.get_child_count()
	_begin_action(caster)
	Journal.clear()
	_expect(_actions.cast_spell(caster, _acid_spell, Vector2i.ZERO),
			"An Acid Stream cast aimed at self should succeed.")
	_expect(_actions.has_acted(), "A self cast should spend the turn.")
	_expect(caster.mana_points == 100 - _acid_spell.mana_cost,
			"A self cast should spend its mana cost.")
	var dealt: int = 50 - caster.hit_points
	_expect(dealt >= 2 and dealt <= 4,
			"A self cast should damage the caster for 2-4, got %d." % dealt)
	_expect(Journal.entries.size() == 2
			and Journal.entries[0] == "Aria cast Acid Stream."
			and Journal.entries[1]
					== "Aria hit themselves with Acid Stream for %d damage."
					% dealt,
			"A self cast should journal the hit reflexively.")
	_expect(caster.facing == facing_before,
			"A self cast should not change the caster's facing.")
	_expect(int(caster.skills.get(_acid_spell.school, -1))
			== skill_before + EntityActions.SPELL_CAST_SKILL_XP,
			"A self cast should still exercise the spell's school.")
	_expect(projectiles.get_child_count() == projectiles_before,
			"A self cast should spawn no projectile.")


func _test_acid_self_immune() -> void:
	var resistant_data: EntityData = EntityData.new()
	resistant_data.race = _race_data
	var entry: ResistanceEntry = ResistanceEntry.new()
	entry.type = _acid_element
	entry.percent = 100
	var entries_list: Array[ResistanceEntry] = [entry]
	resistant_data.resistances = entries_list
	var caster: Entity = _make_entity("Aria", resistant_data, Vector2i(0, 120))
	caster.known_spells = [_acid_spell]
	caster.max_mana_points = 200
	caster.mana_points = 100
	caster.max_hit_points = 50
	caster.hit_points = 50
	_begin_action(caster)
	Journal.clear()
	_expect(_actions.cast_spell(caster, _acid_spell, Vector2i.ZERO),
			"An immune self cast should not fail.")
	_expect(caster.hit_points == 50,
			"A fully acid-resistant caster should take no self damage.")
	_expect(caster.mana_points == 100 - _acid_spell.mana_cost,
			"An immune self cast should still spend mana.")
	_expect(Journal.entries.size() == 2
			and Journal.entries[1]
					== "Aria cast Acid Stream, but it had no effect "
					+ "on themselves.",
			"An immune self cast should journal no effect reflexively.")


func _test_acid_self_kill() -> void:
	var caster: Entity = _make_caster("Aria", Vector2i(0, 130),
			[_acid_spell], 100)
	caster.hit_points = 2
	_begin_action(caster)
	Journal.clear()
	_expect(_actions.cast_spell(caster, _acid_spell, Vector2i.ZERO),
			"A killing self cast should succeed as an action.")
	_expect(caster.is_dead, "A self cast at 2 hp should kill the caster.")
	_expect(caster.mana_points == 100 - _acid_spell.mana_cost,
			"A killing self cast should still spend mana.")
	_expect(_actions.has_acted(),
			"A killing self cast should spend the turn.")
	_expect(not _actions.last_attack_killed,
			"Dying to your own spell is no kill.")
	_expect(caster.xp == 0,
			"Dying to your own spell should award no kill XP.")
	_expect(Journal.entries.size() == 2
			and Journal.entries[1]
					== "Aria hit themselves with Acid Stream for 2 damage.",
			"A killing self cast should journal only the cast and the hit, "
			+ "with no slain line.")


func _test_teleport_spell_self() -> void:
	var ground: TileMapLayer = TileMapLayer.new()
	ground.name = "Ground"
	ground.tile_set = load("res://resources/tilesets/terrain.tres") as TileSet
	_level.add_child(ground)
	for x: int in range(0, 5):
		for y: int in range(140, 143):
			ground.set_cell(Vector2i(x, y), 0, Vector2i(1, 0))
	var teleport_spell: SpellData = _make_teleport_spell(true, true)
	var caster: Entity = _make_caster("Aria", Vector2i(1, 141),
			[teleport_spell], 10)
	caster.face(Vector2i.LEFT)
	var facing_before: Helper.Facing = caster.facing
	var token: Item = Item.new()
	var token_data: ItemData = ItemData.new()
	token_data.name = "Token"
	token.data = token_data
	_level.add_child(token)
	_board.place(token, Vector2i(1, 141))
	_created_items.append(token)
	_begin_action(caster)
	Journal.speaker = null
	Journal.clear()
	_expect(_actions.cast_spell(caster, teleport_spell, Vector2i.ZERO),
			"A teleport cast aimed at self should succeed.")
	_expect(_actions.has_acted(), "A self teleport cast should spend the turn.")
	_expect(caster.mana_points == 7,
			"A self teleport cast should spend its mana cost.")
	_expect(_board.get_origin(caster) != Vector2i(1, 141),
			"A teleport spell aimed at self should move the caster.")
	_expect(_board.get_origin(token) != Vector2i(1, 141),
			"Items on the caster's tile should teleport along.")
	_expect(caster.facing == facing_before,
			"A self teleport should not change the caster's facing.")
	_expect(Journal.entries.size() == 3
			and Journal.entries[0] == "Aria cast Teleport Spell."
			and Journal.entries[1] == "Aria vanished."
			and Journal.entries[2] == "The Token vanished.",
			"A self teleport cast should journal the caster and the item.")


func _test_area_effect_rejected() -> void:
	var area_spell: SpellData = _make_damage_spell(
			"Area Spell", 3, 4, 4, Helper.SpellTarget.AREA)
	var caster: Entity = _make_caster("Aria", Vector2i(0, 90),
			[area_spell], 10)
	var target: Entity = _make_entity("Goblin", _caster_data, Vector2i(3, 90))
	target.max_hit_points = 50
	target.hit_points = 50
	_begin_action(caster)
	Journal.clear()
	_expect(not _actions.cast_spell(caster, area_spell, Vector2i.RIGHT),
			"An AREA cast should be rejected for now.")
	_expect(not _actions.has_acted(),
			"An AREA cast should not spend the turn.")
	_expect(caster.mana_points == 10 and target.hit_points == 50,
			"An AREA cast should spend no mana and deal no damage.")
	_expect(Journal.entries.size() == 1
			and Journal.entries[0] == "Nothing happened.",
			"An AREA cast should journal nothing happened.")


func _test_no_effects_rejected() -> void:
	var empty_spell: SpellData = _make_damage_spell("Empty Spell", 3, 1, 1)
	empty_spell.effects = []
	var caster: Entity = _make_caster("Aria", Vector2i(0, 95),
			[empty_spell], 10)
	_begin_action(caster)
	Journal.clear()
	_expect(not _actions.cast_spell(caster, empty_spell, Vector2i.RIGHT),
			"A spell with no effects should be rejected.")
	_expect(not _actions.has_acted() and caster.mana_points == 10,
			"A no-effect cast should spend neither turn nor mana.")
	_expect(Journal.entries.size() == 1
			and Journal.entries[0] == "Nothing happened.",
			"A no-effect cast should journal nothing happened.")


func _test_spell_and_wand_sequence() -> void:
	var fireball_data: WandData = load(
			"res://resources/items/wands/wand_of_fireball.tres") as WandData
	_expect(fireball_data != null, "Wand of Fireball data should load.")
	if not fireball_data:
		return
	var caster: Entity = _make_caster("Aria", Vector2i(0, 100),
			[_acid_spell], 100)
	caster.max_hit_points = 500
	caster.hit_points = 500
	var target: Entity = _make_entity(
			"Goblin", _caster_data, Vector2i(3, 100))
	target.max_hit_points = 500
	target.hit_points = 500
	var wand: Wand = Wand.new()
	wand.data = fireball_data
	wand.charges = 4
	_created_items.append(wand)
	_equip(caster, _main_hand, wand)

	_begin_action(caster)
	Journal.clear()
	_expect(_actions.cast_spell(caster, _acid_spell, Vector2i.RIGHT),
			"Casting Acid Stream with a wand equipped should succeed.")
	_expect(wand.get_charges() == 4 and not wand.has_been_used,
			"Casting a spell should not touch wand charges.")
	_expect(caster.mana_points == 100 - _acid_spell.mana_cost,
			"Casting should spend mana in the sequence.")

	_begin_action(caster)
	Journal.clear()
	# The Wand of Fireball's effect is authored as AREA, so it resolves
	# through the centred API aimed at the target's tile.
	_expect(_actions.zap_wand_at(caster, wand, _board.get_origin(target)),
			"Zapping after casting should succeed.")
	_expect(wand.get_charges() == 3,
			"Zapping should consume a wand charge in the sequence.")
	_expect(caster.mana_points == 100 - _acid_spell.mana_cost,
			"Zapping a wand should not touch mana.")


func _make_damage_spell(spell_name: String, mana_cost_value: int,
		min_range_value: int, max_range_value: int,
		target_kind_value: Helper.SpellTarget = Helper.SpellTarget.DIRECTION
		) -> SpellData:
	var skill_level_data: SkillLevelData = SkillLevelData.new()
	skill_level_data.value = SkillProgression.min_value()
	var effect: SpellSkillLevel = SpellSkillLevel.new()
	effect.kind = MagicEffectData.Kind.DAMAGE
	effect.skill_level = skill_level_data
	effect.target_kind = target_kind_value
	effect.min_range = min_range_value
	effect.max_range = max_range_value
	effect.dice = 2
	effect.sides = 2
	effect.damage_type = DamageData.new()
	effect.damage_element = _acid_element
	var spell: SpellData = SpellData.new()
	spell.name = spell_name
	spell.school = _acid_spell.school
	spell.mana_cost = mana_cost_value
	spell.projectile_scene = _acid_projectile_scene
	var effects: Array[SpellSkillLevel] = [effect]
	spell.effects = effects
	return spell


func _make_teleport_spell(teleport_entity: bool,
		teleport_item: bool) -> SpellData:
	var skill_level_data: SkillLevelData = SkillLevelData.new()
	skill_level_data.value = SkillProgression.min_value()
	var effect: SpellSkillLevel = SpellSkillLevel.new()
	effect.kind = MagicEffectData.Kind.TELEPORT
	effect.skill_level = skill_level_data
	effect.target_kind = Helper.SpellTarget.DIRECTION
	effect.min_range = 8
	effect.max_range = 8
	effect.teleport_entity = teleport_entity
	effect.teleport_item = teleport_item
	var spell: SpellData = SpellData.new()
	spell.name = "Teleport Spell"
	spell.school = _acid_spell.school
	spell.mana_cost = 3
	var effects: Array[SpellSkillLevel] = [effect]
	spell.effects = effects
	return spell


func _make_caster(entity_display_name: String, origin: Vector2i,
		spells: Array[SpellData], mana_value: int) -> Entity:
	var caster: Entity = _make_entity(entity_display_name, _caster_data, origin)
	caster.known_spells = spells
	caster.max_mana_points = 200
	caster.mana_points = mana_value
	return caster


func _make_entity(entity_display_name: String, entity_data: EntityData,
		origin: Vector2i) -> Entity:
	var entity: Entity = Entity.new()
	entity.data = entity_data
	entity.display_name = entity_display_name
	entity.max_hit_points = 50
	entity.hit_points = 50
	_level.add_child(entity)
	_board.place(entity, origin)
	_created_entities.append(entity)
	return entity


func _equip(entity: Entity, part: AnatomyData, item: Item) -> void:
	var slot_items: Array = entity.equipment.get(part, [])
	slot_items.append(item)
	entity.equipment[part] = slot_items
	item.is_equipped = true


func _begin_action(actor: Entity) -> void:
	_actions.begin_turn(actor)
	_actions.board = _board


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
