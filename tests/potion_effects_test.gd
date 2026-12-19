extends Node

## Data-driven potion effects: every authored potion and mystic modifier
## through drinking and thrown-flask impact, dice ranges, caps and
## clamps, ability targeting, level/XP boundaries with reversible pool
## gains, transient-only recovery, cursed stun, and journal visibility.

var failures: PackedStringArray = []

var _main_hand: AnatomyData = null
var _right_hand: AnatomyData = null
var _blood: AnatomyData = null
var _mind: AnatomyData = null
var _healing: ConsumableData = null
var _energy: ConsumableData = null
var _ability_potion: ConsumableData = null
var _level_potion: ConsumableData = null
var _recovery: ConsumableData = null
var _poisoning: AfflictionData = null
var _nits: AfflictionData = null
var _flask_scene: PackedScene = null
var _created_entities: Array[Entity] = []
var _created_items: Array[Item] = []
var _levels: Array[Level] = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_main_hand = load(
			"res://resources/bodyparts/shared/main_hand.tres") as AnatomyData
	_right_hand = load(
			"res://resources/bodyparts/flesh/right_hand.tres") as AnatomyData
	_blood = load(
			"res://resources/bodyparts/shared/blood.tres") as AnatomyData
	_mind = load(
			"res://resources/bodyparts/shared/mind.tres") as AnatomyData
	_healing = load(
			"res://resources/items/potions/potion_of_healing.tres"
			) as ConsumableData
	_energy = load(
			"res://resources/items/potions/potion_of_gain_energy.tres"
			) as ConsumableData
	_ability_potion = load(
			"res://resources/items/potions/potion_of_gain_ability.tres"
			) as ConsumableData
	_level_potion = load(
			"res://resources/items/potions/potion_of_gain_level.tres"
			) as ConsumableData
	_recovery = load(
			"res://resources/items/potions/potion_of_recovery.tres"
			) as ConsumableData
	_poisoning = load(
			"res://resources/afflictions/poisoning.tres") as AfflictionData
	_nits = load("res://resources/afflictions/nits.tres") as AfflictionData
	_flask_scene = load(
			"res://scenes/items/tools/glass_flask.tscn") as PackedScene
	_expect(_main_hand != null and _right_hand != null
			and _blood != null and _mind != null and _healing != null
			and _energy != null and _ability_potion != null
			and _level_potion != null and _recovery != null
			and _poisoning != null and _nits != null and _flask_scene != null,
			"Potion effect test content should load.")
	if (_main_hand and _right_hand and _blood and _mind
			and _healing and _energy
			and _ability_potion and _level_potion and _recovery
			and _poisoning and _nits and _flask_scene):
		await _test_authored_content()
		await _test_healing()
		await _test_drink_journal_order()
		await _test_gain_energy()
		await _test_gain_ability()
		await _test_gain_level()
		await _test_recovery()
		await _test_thrown_flask_journal()

	for level: Level in _levels:
		if is_instance_valid(level):
			level.free()
	for entity: Entity in _created_entities:
		if is_instance_valid(entity):
			entity.free()
	await get_tree().process_frame
	for item: Item in _created_items:
		if is_instance_valid(item) and item.get_parent() == null:
			item.free()
	Journal.speaker = null
	Journal.clear()
	if failures.is_empty():
		print("Potion effect tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _test_authored_content() -> void:
	_expect(_healing.id == &"potion_of_healing"
			and _healing.name == "Potion of Healing",
			"Healing potion identity should be authored.")
	_expect(_effects_for(_healing, Helper.MysticModifier.CURSED).size() == 1
			and _effects_for(_healing, Helper.MysticModifier.NONE).size() == 1
			and _effects_for(_healing, Helper.MysticModifier.BLESSED).size() == 2,
			"Healing should author one cursed/uncursed and two blessed effects.")
	var cursed_heal: ConsumableEffectData = _effects_for(
			_healing, Helper.MysticModifier.CURSED)[0]
	_expect(cursed_heal.kind == ConsumableEffectData.Kind.HEAL_HIT_POINTS
			and cursed_heal.dice_count == 4 and cursed_heal.dice_sides == 4,
			"Cursed healing should be 4d4.")
	_expect(_energy.id == &"potion_of_gain_energy"
			and _ability_potion.id == &"potion_of_gain_ability"
			and _level_potion.id == &"potion_of_gain_level",
			"The gain potions should carry their authored ids.")
	_expect(_level_potion.effects.size() == 3
			and _ability_potion.effects.size() == 3,
			"Gain Level and Gain Ability should author one effect per "
			+ "modifier.")

	var sickness: PropertyData = load(
			"res://resources/properties/sickness.tres") as PropertyData
	_expect(sickness != null and sickness.id == &"sickness",
			"The sickness property resource should exist.")
	var correct_inebriation: StringName = StringName("ineb" + "riation")
	var inebriation: PropertyData = load(
			"res://resources/properties/" + String(correct_inebriation)
			+ ".tres") as PropertyData
	_expect(inebriation != null and inebriation.id == correct_inebriation,
			"The inebriation property should use the corrected spelling.")
	var blessed_remove: ConsumableEffectData = _first_kind(
			_recovery, Helper.MysticModifier.BLESSED,
			ConsumableEffectData.Kind.REMOVE_TRANSIENTS)
	var removed_ids: Array[StringName] = []
	for property: PropertyData in blessed_remove.properties:
		removed_ids.append(property.id)
	for expected_id: StringName in [
			&"blindness", &"confusion", &"deafness", &"hallucination",
			correct_inebriation, &"petrifying", &"sickness", &"stunned"]:
		_expect(removed_ids.has(expected_id),
				"Blessed Recovery should remove transient %s." % expected_id)


func _test_healing() -> void:
	# Uncursed 6d4 with an exact seeded roll.
	var entity: Entity = _make_entity(10, 10, 1)
	add_child(entity)
	await get_tree().process_frame
	entity.max_hit_points = 50
	entity.hit_points = 20
	Dice.seed_rng(101)
	var expected_roll: int = _sim_roll(101, 6, 4, 0)
	_expect(entity.apply_consumable_effects(
			_healing, Helper.MysticModifier.NONE),
			"Uncursed healing below full should apply.")
	_expect(entity.hit_points == 20 + expected_roll,
			"Uncursed healing should roll exactly 6d4.")

	# Blessed at near-full: heal clamps, then max grows by 1.
	var blessed_entity: Entity = _make_entity(10, 10, 1)
	add_child(blessed_entity)
	await get_tree().process_frame
	blessed_entity.max_hit_points = 50
	blessed_entity.hit_points = 49
	_expect(blessed_entity.apply_consumable_effects(
			_healing, Helper.MysticModifier.BLESSED),
			"Blessed healing should apply through its max increase.")
	_expect(blessed_entity.max_hit_points == 51
			and blessed_entity.hit_points == 50,
			"Blessed healing should clamp at the old max, then add +1 max.")

	# Cursed at full: nothing applies.
	var full_entity: Entity = _make_entity(10, 10, 1)
	add_child(full_entity)
	await get_tree().process_frame
	full_entity.max_hit_points = 50
	full_entity.hit_points = 50
	_expect(not full_entity.apply_consumable_effects(
			_healing, Helper.MysticModifier.CURSED)
			and full_entity.hit_points == 50,
			"Cursed healing at full hit points should apply nothing.")


func _test_drink_journal_order() -> void:
	var entity: Entity = _make_entity(10, 10, 1)
	add_child(entity)
	await get_tree().process_frame
	entity.is_playable = true
	entity.max_hit_points = 50
	entity.hit_points = 10
	Journal.speaker = entity
	var flask: GlassFlask = _make_flask(_healing,
			Helper.MysticModifier.BLESSED)
	entity.inventory = [flask]
	Journal.clear()
	Dice.seed_rng(202)
	var heal_roll: int = _sim_roll(202, 8, 4, 0)
	_expect(entity.drink(flask), "Drinking a full blessed flask should work.")
	_expect(flask.mystic_known and flask.data == null,
			"Drinking should reveal the modifier and empty the flask.")
	_expect(Journal.entries.size() >= 3
			and Journal.entries[0].contains("drank")
			and Journal.entries[0].contains("Potion of Healing"),
			"The drank line should identify the liquid first.")
	_expect(Journal.entries[1].contains("healed %d hit points" % heal_roll),
			"The heal journal line should follow the drank line.")
	_expect(_journal_has("maximum hit points"),
			"The blessed max increase should journal after healing.")
	Journal.speaker = null


func _test_gain_energy() -> void:
	var entity: Entity = _make_entity(10, 10, 1)
	add_child(entity)
	await get_tree().process_frame
	entity.max_mana_points = 40
	entity.mana_points = 5
	Dice.seed_rng(303)
	var restore_roll: int = _sim_roll(303, 3, 9, 7)
	_expect(entity.apply_consumable_effects(
			_energy, Helper.MysticModifier.NONE)
			and entity.mana_points == 5 + restore_roll,
			"Uncursed Gain Energy should restore exactly 3d9+7.")

	var blessed_entity: Entity = _make_entity(10, 10, 1)
	add_child(blessed_entity)
	await get_tree().process_frame
	blessed_entity.max_mana_points = 40
	blessed_entity.mana_points = 38
	_expect(blessed_entity.apply_consumable_effects(
			_energy, Helper.MysticModifier.BLESSED)
			and blessed_entity.mana_points == 40
			and blessed_entity.max_mana_points == 46,
			"Blessed Gain Energy should restore (clamped) then add +6 max.")

	var cursed_entity: Entity = _make_entity(10, 10, 1)
	add_child(cursed_entity)
	await get_tree().process_frame
	cursed_entity.max_mana_points = 40
	cursed_entity.mana_points = 30
	Dice.seed_rng(404)
	var drain_roll: int = _sim_roll(404, 3, 9, 7)
	_expect(cursed_entity.apply_consumable_effects(
			_energy, Helper.MysticModifier.CURSED)
			and cursed_entity.max_mana_points == 37
			and cursed_entity.mana_points == 30 - drain_roll,
			"Cursed Gain Energy should lose 3 max, then drain 3d9+7.")

	var dry_entity: Entity = _make_entity(10, 10, 1)
	add_child(dry_entity)
	await get_tree().process_frame
	dry_entity.max_mana_points = 2
	dry_entity.mana_points = 2
	_expect(dry_entity.apply_consumable_effects(
			_energy, Helper.MysticModifier.CURSED)
			and dry_entity.max_mana_points == 0
			and dry_entity.mana_points == 0,
			"Cursed Gain Energy pools should clamp at zero, never below.")
	_expect(not dry_entity.apply_consumable_effects(
			_energy, Helper.MysticModifier.NONE),
			"Restoring into a zero-max pool should apply nothing.")


func _test_gain_ability() -> void:
	# Uncursed: exactly the seeded random eligible ability rises.
	var entity: Entity = _make_entity(10, 10, 1)
	add_child(entity)
	await get_tree().process_frame
	Dice.seed_rng(505)
	var eligible: Array[StringName] = []
	for code: StringName in AbilityScores.CODES:
		eligible.append(code)
	var expected_code: StringName = eligible[
			_sim_pick(505, eligible.size())]
	_expect(entity.apply_consumable_effects(
			_ability_potion, Helper.MysticModifier.NONE),
			"Uncursed Gain Ability should apply.")
	var only_expected_rose: bool = true
	for code: StringName in AbilityScores.CODES:
		var expected_score: int = 11 if code == expected_code else 10
		only_expected_rose = only_expected_rose \
				and entity.get_ability_score(code) == expected_score
	_expect(only_expected_rose,
			"Uncursed Gain Ability should raise exactly one random ability.")
	entity._update_abilities()
	_expect(entity.get_ability_score(expected_code) == 11,
			"The ability gain should persist through recomputation.")

	# Cursed: a score at the minimum is not eligible to fall.
	var cursed_entity: Entity = _make_entity_with_scores(
			{&"STR": 1}, null)
	add_child(cursed_entity)
	await get_tree().process_frame
	Dice.seed_rng(606)
	var cursed_eligible: Array[StringName] = []
	for code: StringName in AbilityScores.CODES:
		if code != &"STR":
			cursed_eligible.append(code)
	var cursed_expected: StringName = cursed_eligible[
			_sim_pick(606, cursed_eligible.size())]
	_expect(cursed_entity.apply_consumable_effects(
			_ability_potion, Helper.MysticModifier.CURSED)
			and cursed_entity.get_ability_score(&"STR") == 1
			and cursed_entity.get_ability_score(cursed_expected) == 9,
			"Cursed Gain Ability should lower one eligible ability only.")

	# Blessed: every eligible ability rises; capped and minimal scores
	# behave (cap respected, minimum still rises).
	var caps: AbilityScores = AbilityScores.new()
	for code: StringName in AbilityScores.CODES:
		caps.set_score(code, 30)
	caps.set_score(&"STR", 11)
	var blessed_entity: Entity = _make_entity_with_scores(
			{&"STR": 11, &"CHA": 1}, caps)
	add_child(blessed_entity)
	await get_tree().process_frame
	_expect(blessed_entity.apply_consumable_effects(
			_ability_potion, Helper.MysticModifier.BLESSED),
			"Blessed Gain Ability should apply.")
	_expect(blessed_entity.get_ability_score(&"STR") == 11
			and blessed_entity.get_ability_score(&"DEX") == 11
			and blessed_entity.get_ability_score(&"CHA") == 2,
			"Blessed Gain Ability should raise every eligible ability "
			+ "without passing the cap.")

	# Nothing eligible: applies nothing.
	var capped_entity: Entity = _make_entity_with_scores({}, caps)
	add_child(capped_entity)
	await get_tree().process_frame
	for code: StringName in AbilityScores.CODES:
		capped_entity.abilities[code] = caps.get_score(code)
	_expect(not capped_entity.apply_consumable_effects(
			_ability_potion, Helper.MysticModifier.NONE),
			"Gain Ability with every score capped should apply nothing.")


func _test_gain_level() -> void:
	# Fixed progression gains: +5 HP, +3 mana per level.
	var entity: Entity = _make_entity(10, 10, 3)
	add_child(entity)
	await get_tree().process_frame
	_expect(entity.level == 3 and entity.max_hit_points == 30
			and entity.max_mana_points == 16
			and entity.xp == int(Helper.LEVEL_CHART[3]),
			"A level 3 fixture should start at base plus two fixed gains.")
	_expect(entity.apply_consumable_effects(
			_level_potion, Helper.MysticModifier.NONE)
			and entity.level == 4 and entity.max_hit_points == 35
			and entity.max_mana_points == 19
			and entity.hit_points == 35 and entity.mana_points == 19
			and entity.xp == int(Helper.LEVEL_CHART[4]),
			"Uncursed Gain Level should advance one level at its "
			+ "starting XP with tracked pool gains.")

	# Blessed: one level plus seeded random XP below the next threshold.
	var blessed_entity: Entity = _make_entity(10, 10, 3)
	add_child(blessed_entity)
	await get_tree().process_frame
	Dice.seed_rng(707)
	var segment: int = (int(Helper.LEVEL_CHART[5])
			- int(Helper.LEVEL_CHART[4]))
	var bonus_rng: RandomNumberGenerator = RandomNumberGenerator.new()
	bonus_rng.seed = 707
	var expected_bonus: int = bonus_rng.randi_range(0, segment - 1)
	_expect(blessed_entity.apply_consumable_effects(
			_level_potion, Helper.MysticModifier.BLESSED)
			and blessed_entity.level == 4
			and blessed_entity.xp
			== int(Helper.LEVEL_CHART[4]) + expected_bonus
			and blessed_entity.xp < int(Helper.LEVEL_CHART[5]),
			"Blessed Gain Level should add random XP below the next "
			+ "threshold.")

	# Cursed loss reverses exactly the gained level's pools, from the
	# current pools, and lands at the lower level's starting XP.
	entity.hit_points = 10
	entity.mana_points = 5
	_expect(entity.apply_consumable_effects(
			_level_potion, Helper.MysticModifier.CURSED)
			and entity.level == 3 and entity.max_hit_points == 30
			and entity.max_mana_points == 16
			and entity.hit_points == 5 and entity.mana_points == 2
			and entity.xp == int(Helper.LEVEL_CHART[3]),
			"Cursed Gain Level should reverse the lost level's exact "
			+ "tracked gains.")

	# A fixture placed at level 4 carries its tracked gains from setup.
	var placed_entity: Entity = _make_entity(10, 10, 4)
	add_child(placed_entity)
	await get_tree().process_frame
	_expect(placed_entity.apply_consumable_effects(
			_level_potion, Helper.MysticModifier.CURSED)
			and placed_entity.level == 3
			and placed_entity.max_hit_points == 30
			and placed_entity.max_mana_points == 16,
			"Level loss should reverse a placed level's tracked gain.")

	# Level 1 cursed: XP to zero, nothing else; a second drink at zero
	# XP applies nothing.
	var first_entity: Entity = _make_entity(10, 10, 1)
	add_child(first_entity)
	await get_tree().process_frame
	first_entity.xp = 50
	var first_pools: Vector2i = Vector2i(
			first_entity.max_hit_points, first_entity.max_mana_points)
	_expect(first_entity.apply_consumable_effects(
			_level_potion, Helper.MysticModifier.CURSED)
			and first_entity.level == 1 and first_entity.xp == 0
			and Vector2i(first_entity.max_hit_points,
					first_entity.max_mana_points) == first_pools,
			"Cursed Gain Level at level 1 should only zero XP.")
	_expect(not first_entity.apply_consumable_effects(
			_level_potion, Helper.MysticModifier.CURSED),
			"Cursed Gain Level at level 1 with zero XP should apply "
			+ "nothing.")


func _test_recovery() -> void:
	# Blessed: unafflicts, removes the full transient list, leaves other
	# transients and permanent grants alone.
	var blessed_entity: Entity = _make_recovery_entity()
	add_child(blessed_entity)
	await get_tree().process_frame
	_setup_recovery_state(blessed_entity)
	blessed_entity.is_playable = true
	Journal.speaker = blessed_entity
	Journal.clear()
	_expect(blessed_entity.apply_consumable_effects(
			_recovery, Helper.MysticModifier.BLESSED),
			"Blessed Recovery should apply.")
	_expect(blessed_entity.afflictions.is_empty(),
			"Blessed Recovery should unafflict every carried affliction.")
	for removed_id: StringName in [
			&"blindness", &"confusion", &"deafness", &"hallucination",
			StringName("ineb" + "riation"), &"petrifying", &"sickness",
			&"stunned"]:
		_expect(not _has_transient(blessed_entity, removed_id),
				"Blessed Recovery should remove transient %s." % removed_id)
	_expect(_has_transient(blessed_entity, &"quickness"),
			"Blessed Recovery should leave unlisted transients alone.")
	_expect(blessed_entity.has_property_id(&"blindness"),
			"Recovery must not remove permanent (added) blindness.")
	_expect(_journal_has("afflictions are cleared"),
			"Blessed Recovery should journal the unaffliction.")
	Journal.speaker = null

	# Uncursed: unafflicts, removes only blindness/confusion/stunned.
	var uncursed_entity: Entity = _make_recovery_entity()
	add_child(uncursed_entity)
	await get_tree().process_frame
	_setup_recovery_state(uncursed_entity)
	_expect(uncursed_entity.apply_consumable_effects(
			_recovery, Helper.MysticModifier.NONE),
			"Uncursed Recovery should apply.")
	_expect(uncursed_entity.afflictions.is_empty()
			and not _has_transient(uncursed_entity, &"blindness")
			and not _has_transient(uncursed_entity, &"confusion")
			and not _has_transient(uncursed_entity, &"stunned")
			and _has_transient(uncursed_entity, &"deafness"),
			"Uncursed Recovery should unafflict and remove only its "
			+ "three transients.")

	# Cursed: unafflicts, no transient removal, 4d4 damage, transient
	# stunned 1-3 turns applied.
	var cursed_entity: Entity = _make_recovery_entity()
	add_child(cursed_entity)
	await get_tree().process_frame
	_setup_recovery_state(cursed_entity)
	cursed_entity.max_hit_points = 50
	cursed_entity.hit_points = 50
	Dice.seed_rng(808)
	var damage_roll: int = _sim_roll(808, 4, 4, 0)
	# Transient durations roll on Dice.rng (seeded above).
	_expect(cursed_entity.apply_consumable_effects(
			_recovery, Helper.MysticModifier.CURSED),
			"Cursed Recovery should apply.")
	_expect(cursed_entity.afflictions.is_empty(),
			"Cursed Recovery should still unafflict.")
	_expect(cursed_entity.hit_points == 50 - damage_roll,
			"Cursed Recovery should deal exactly 4d4 untyped damage.")
	_expect(_has_transient(cursed_entity, &"blindness")
			and _has_transient(cursed_entity, &"confusion"),
			"Cursed Recovery should not remove other transients "
			+ "(blind %d, confusion %d, hp %d, dead %s)."
			% [_transient_turns(cursed_entity, &"blindness"),
					_transient_turns(cursed_entity, &"confusion"),
					cursed_entity.hit_points, cursed_entity.is_dead])
	var stun_turns: int = _transient_turns(cursed_entity, &"stunned")
	# The fixture's 10-turn stun consolidates with the new 1-3 turns.
	_expect(stun_turns >= 11 and stun_turns <= 13,
			"Cursed Recovery should add transient stunned for 1-3 turns "
			+ "onto the existing entry.")


func _test_thrown_flask_journal() -> void:
	var universe: Universe = Universe.new()
	var level: Level = Level.new()
	_levels.append(level)
	add_child(level)
	var board: Board = Board.new()
	board.name = "Board"
	level.add_child(board)
	level.board = board
	var items_node: Node2D = Node2D.new()
	items_node.name = "Items"
	level.add_child(items_node)
	var decals_node: Node2D = Node2D.new()
	decals_node.name = "Decals"
	level.add_child(decals_node)
	level.ensure_references()
	var actions: EntityActions = EntityActions.new()
	add_child(actions)
	actions.board = board

	var turn_manager: TurnManager = TurnManager.new()
	turn_manager.perception = Perception.new(board)
	universe.turn_manager = turn_manager
	universe.active_level = level

	var thrower: Entity = _make_entity(40, 10, 1)
	level.add_child(thrower)
	board.place(thrower, Vector2i(0, 120))
	thrower.is_playable = true
	universe.party = [thrower]
	universe.current_player_entity = thrower
	Journal.speaker = thrower

	# Visible monster: effect applies and journals "was affected".
	var visible_target: Entity = _make_entity(10, 10, 1)
	level.add_child(visible_target)
	board.place(visible_target, Vector2i(2, 120))
	visible_target.max_hit_points = 50
	visible_target.hit_points = 20
	var visible_flask: GlassFlask = _make_flask(_healing,
			Helper.MysticModifier.NONE)
	level.items_node.add_child(visible_flask)
	thrower.inventory = [visible_flask]
	actions.begin_turn(thrower)
	Journal.clear()
	_expect(universe.is_entity_visible_to_party(visible_target),
			"The adjacent target should be party-visible for the throw.")
	_expect(actions.throw_item(thrower, visible_flask, Vector2i(4, 120)),
			"Throwing the healing flask at the visible target should work.")
	_expect(visible_target.hit_points > 20
			and visible_target.hit_points <= 44,
			"The thrown flask should heal through the shared drink path.")
	_expect(_journal_has("broke on") and _journal_has("was affected"),
			"A visible thrown effect should journal break and effect.")

	# Invisible monster: effect still applies, effect line withheld.
	var hidden_target: Entity = _make_entity(10, 10, 1)
	level.add_child(hidden_target)
	board.place(hidden_target, Vector2i(2, 160))
	hidden_target.max_hit_points = 50
	hidden_target.hit_points = 20
	var invisibility: PropertyData = PropertyData.new()
	invisibility.id = &"invisibility"
	hidden_target.add_property(invisibility)
	board.place(thrower, Vector2i(0, 160))
	var hidden_flask: GlassFlask = _make_flask(_healing,
			Helper.MysticModifier.NONE)
	level.items_node.add_child(hidden_flask)
	thrower.inventory = [hidden_flask]
	actions.begin_turn(thrower)
	Journal.clear()
	_expect(not universe.is_entity_visible_to_party(hidden_target),
			"The invisible target should not be party-visible.")
	_expect(actions.throw_item(thrower, hidden_flask, Vector2i(4, 160)),
			"Throwing at the invisible target should work.")
	_expect(hidden_target.hit_points > 20,
			"The thrown flask should still affect an unseen target.")
	_expect(_journal_has("broke on")
			and not _journal_has("was affected"),
			"An unseen monster's thrown effect should not journal.")

	actions.free()
	turn_manager.free()
	universe.free()
	Journal.speaker = null


func _setup_recovery_state(entity: Entity) -> void:
	# Blindness requires the can_see anatomy flag; give the fixture eyes
	# so its blindness transients and permanent grant take hold.
	var eyes: AnatomyData = load(
			"res://resources/bodyparts/flesh/eyes.tres") as AnatomyData
	var body: BodyData = entity.get_body()
	if body and eyes and not body.anatomy.has(eyes):
		body.anatomy.append(eyes)
	entity.add_affliction(_poisoning)
	entity.add_affliction(_nits)
	for property_id: StringName in [
			&"blindness", &"confusion", &"deafness", &"hallucination",
			StringName("ineb" + "riation"), &"petrifying", &"sickness",
			&"stunned", &"quickness"]:
		var property: PropertyData = _load_property(property_id)
		_expect(property != null,
				"Recovery fixture property %s should load." % property_id)
		var effect: TransientEffectData = TransientEffectData.new()
		effect.properties = [property]
		effect.min_turns = 10
		effect.max_turns = 10
		entity.apply_transient_effect(effect)
	entity._update_properties()
	# A permanent blindness source that recovery must leave intact. This
	# appends directly: try_add_property would refuse it as ALREADY_HAS
	# beside the transient source.
	entity.added_properties.append(_load_property(&"blindness"))
	entity._update_properties()


func _make_recovery_entity() -> Entity:
	return _make_entity(10, 10, 1)


func _has_transient(entity: Entity, property_id: StringName) -> bool:
	return _transient_turns(entity, property_id) > 0


func _transient_turns(entity: Entity, property_id: StringName) -> int:
	for active_entry: Dictionary in entity.active_transient_effects:
		var effect: TransientEffectData = active_entry.get("effect")
		if not effect:
			continue
		for property: PropertyData in effect.properties:
			if property and property.id == property_id:
				return int(active_entry.get("turns_remaining", 0))
	return 0


func _load_property(property_id: StringName) -> PropertyData:
	return (load("res://resources/properties/%s.tres" % property_id)
			as PropertyData)


func _effects_for(data: ConsumableData,
		modifier: Helper.MysticModifier) -> Array[ConsumableEffectData]:
	var result: Array[ConsumableEffectData] = []
	for effect: ConsumableEffectData in data.effects:
		if effect and effect.mystic_modifier == modifier:
			result.append(effect)
	return result


func _first_kind(data: ConsumableData, modifier: Helper.MysticModifier,
		kind: ConsumableEffectData.Kind) -> ConsumableEffectData:
	for effect: ConsumableEffectData in _effects_for(data, modifier):
		if effect.kind == kind:
			return effect
	return null


func _journal_has(text: String) -> bool:
	for entry: String in Journal.entries:
		if entry.to_lower().contains(text.to_lower()):
			return true
	return false


func _sim_roll(seed_value: int, count: int, sides: int, bonus: int) -> int:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value
	var total: int = bonus
	for _die: int in range(count):
		total += rng.randi_range(1, sides)
	return total


func _sim_pick(seed_value: int, count: int) -> int:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value
	return rng.randi_range(0, count - 1)


func _make_entity(strength: int, dexterity: int,
		start_level: int) -> Entity:
	return _make_entity_with_scores(
			{&"STR": strength, &"DEX": dexterity}, null, start_level)


func _make_entity_with_scores(scores: Dictionary,
		caps: AbilityScores, start_level: int = 1) -> Entity:
	var race: RaceData = RaceData.new()
	var body: BodyData = BodyData.new()
	body.anatomy = [_main_hand, _right_hand, _blood, _mind]
	race.body = body
	race.ability_caps = caps
	var abilities: AbilityScores = AbilityScores.new()
	for code: StringName in AbilityScores.CODES:
		abilities.set_score(code, 10)
	for code: Variant in scores.keys():
		abilities.set_score(code, int(scores[code]))
	var entity_data: EntityData = EntityData.new()
	entity_data.race = race
	entity_data.base_abilities = abilities
	entity_data.hp_progression = _make_progression(20, 5)
	entity_data.mana_progression = _make_progression(10, 3)
	var entity: Entity = Entity.new()
	entity.data = entity_data
	entity.level = start_level
	var visual: Polygon2D = Polygon2D.new()
	visual.polygon = PackedVector2Array([
		Vector2(-8, -8), Vector2(8, -8), Vector2(8, 8), Vector2(-8, 8),
	])
	entity.add_child(visual)
	_created_entities.append(entity)
	return entity


func _make_progression(base: int, fixed_gain: int) -> DiceProgression:
	var progression: DiceProgression = DiceProgression.new()
	progression.base = base
	progression.dice_sides = 0
	progression.fixed_bonus = fixed_gain
	return progression


func _make_flask(liquid: ConsumableData,
		modifier: Helper.MysticModifier) -> GlassFlask:
	var flask: GlassFlask = _flask_scene.instantiate() as GlassFlask
	flask.set_liquid(liquid)
	flask.liquid_amount = 100
	flask.mystic_modifier = modifier
	_created_items.append(flask)
	return flask


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)
