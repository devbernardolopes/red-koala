extends Node

## Fumbling (new-features-04 phase 6): with fumble_chance forced to 1.0 a
## fumbling entity attacking with an equipped weapon drops it in the same
## action (FUMBLING label, journal line, 1 action spent, attack voided)
## instead of attacking; a cursed weapon stays equipped with a stuck-to-
## the-hand line. Natural attacks, spells, wands and explicit throws never
## fumble, and no roll happens without the property or an equipped weapon.
## Gate order: hard refusals, paralysis, stun roll, then fumble — one roll
## per attack action. Expectations derive from the authored properties and
## items. (AttackResult's natural-1 flag is `natural_one`, not `fumble`.)

## The real after_item_change drives HUD updates this bare test universe
## has no HUD for; the action layer only needs the held-move cancellation.
class FumblingTestUniverse:
	extends Universe

	func after_item_change() -> void:
		pass


var failures: PackedStringArray = []

var _fumbling: PropertyData = null
var _stunned: PropertyData = null
var _paralysis: PropertyData = null
var _literacy_skill: SkillData = null
var _human_race: RaceData = null
var _quiver: AnatomyData = null
var _main_hand: AnatomyData = null
var _offhand: AnatomyData = null
var _healing_spell: SpellData = null
var _sword_data: WeaponData = null
var _dagger_data: WeaponData = null
var _bow_data: WeaponData = null
var _arrow_data: WeaponData = null
var _chakram_data: WeaponData = null
var _class_data: ClassData = null
var _base_abilities: AbilityScores = null

var _level: Level = null
var _board: Board = null
var _actions: EntityActions = null
var _universe: Universe = null
var _turn_manager: TurnManager = null
var _observer: Entity = null
var _created_entities: Array[Entity] = []
var _created_items: Array[Item] = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_fumbling = load(
			"res://resources/properties/fumbling.tres") as PropertyData
	_stunned = load(
			"res://resources/properties/stunned.tres") as PropertyData
	_paralysis = load(
			"res://resources/properties/paralysis.tres") as PropertyData
	_literacy_skill = load(
			"res://resources/skills/literacy.tres") as SkillData
	_human_race = load(
			"res://resources/races/human.tres") as RaceData
	_quiver = load(
			"res://resources/bodyparts/shared/quiver.tres") as AnatomyData
	_main_hand = load(
			"res://resources/bodyparts/shared/main_hand.tres") as AnatomyData
	_offhand = load(
			"res://resources/bodyparts/shared/offhand.tres") as AnatomyData
	_healing_spell = load(
			"res://resources/spells/clerical/healing.tres") as SpellData
	_sword_data = load(
			"res://resources/items/weapons/long_sword.tres") as WeaponData
	_dagger_data = load(
			"res://resources/items/weapons/dagger.tres") as WeaponData
	_bow_data = load(
			"res://resources/items/weapons/bow.tres") as WeaponData
	_arrow_data = load(
			"res://resources/items/weapons/arrow.tres") as WeaponData
	_chakram_data = load(
			"res://resources/items/weapons/chakram.tres") as WeaponData
	_class_data = load(
			"res://resources/classes/barbarian.tres") as ClassData
	_expect(_fumbling != null and _stunned != null and _paralysis != null
			and _literacy_skill != null and _human_race != null
			and _quiver != null and _main_hand != null
			and _offhand != null and _healing_spell != null
			and _sword_data != null and _dagger_data != null
			and _bow_data != null and _arrow_data != null
			and _chakram_data != null and _class_data != null,
			"Fumbling test content should load.")
	if not (_fumbling and _stunned and _paralysis and _literacy_skill
			and _human_race and _quiver and _main_hand and _offhand
			and _healing_spell and _sword_data and _dagger_data
			and _bow_data and _arrow_data and _chakram_data
			and _class_data):
		_report_and_finish()
		return
	_base_abilities = AbilityScores.new()
	for code: StringName in AbilityScores.CODES:
		_base_abilities.set_score(code, 10)
	_expect(_fumbling.id == &"fumbling",
			"The authored fumbling should carry the fumbling id.")

	_level = Level.new()
	_board = Board.new()
	_board.name = "Board"
	_level.add_child(_board)
	_level.board = _board
	var items_node: Node2D = Node2D.new()
	items_node.name = "Items"
	_level.add_child(items_node)
	var decals_node: Node2D = Node2D.new()
	decals_node.name = "Decals"
	_level.add_child(decals_node)
	var entities_node: Node2D = Node2D.new()
	entities_node.name = "Entities"
	_level.add_child(entities_node)
	add_child(_level)
	_level.ensure_references()

	_universe = FumblingTestUniverse.new()
	_universe.active_level = _level
	_turn_manager = TurnManager.new()
	_turn_manager.perception = Perception.new(_board)
	_universe.turn_manager = _turn_manager
	_universe.held_move = HeldMove.new()

	_actions = EntityActions.new()
	add_child(_actions)
	_actions.board = _board
	_actions.perception = _turn_manager.perception
	# actions.universe stays null except in the held-move scenario: a bare
	# universe has no HUD panels for after_item_change to refresh.
	_expect(_actions.fumble_chance == 0.25,
			"The default fumble chance should be 25%.")
	_actions.stun_chance = 0.0

	_observer = _make_actor("Observer", Vector2i(50, 50), true, false)
	_universe.party = [_observer]
	_universe.current_player_entity = _observer

	_test_natural_one_rename()
	_test_melee_fumble_drop()
	_test_no_roll_cases()
	_test_multi_strike_rolls_once()
	_test_bow_fumble()
	_test_thrown_fumble()
	_test_cursed_fumble()
	_test_stun_then_fumble()
	_test_paralysis_then_fumble()
	_test_bump_held_throw_and_cast()

	Journal.speaker = null
	if is_instance_valid(_universe):
		_universe.free()
	if is_instance_valid(_turn_manager):
		_turn_manager.free()
	for item: Item in _created_items:
		if is_instance_valid(item):
			item.free()
	for entity: Entity in _created_entities:
		if is_instance_valid(entity):
			entity.free()
	if is_instance_valid(_actions):
		_actions.free()
	if is_instance_valid(_level):
		_level.free()
	_report_and_finish()


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _report_and_finish() -> void:
	if failures.is_empty():
		print("Fumbling tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _test_natural_one_rename() -> void:
	var actor: Entity = _make_actor("Aria", Vector2i(0, 0), true, false)
	var foe: Entity = _make_actor("Goblin", Vector2i(1, 0), false, false)
	var profile: AttackProfile = Combat.attack_profile(actor)
	var saw_natural_one: bool = false
	for trial: int in range(500):
		Dice.seed_rng(1000 + trial)
		var result: AttackResult = Combat.resolve_attack(actor, foe, profile)
		if result.natural == 1:
			saw_natural_one = true
			_expect(result.natural_one and not result.hit
					and not result.critical,
					"A natural 1 should flag natural_one and miss.")
			break
	_expect(saw_natural_one,
			"Seeded trials should produce a natural 1.")


func _test_melee_fumble_drop() -> void:
	var actor: Entity = _make_actor("Aria", Vector2i(0, 20), true, true)
	var sword: Item = _make_item(_sword_data, false)
	actor.inventory = [sword]
	_expect(actor.equip(sword) == Entity.EquipResult.EQUIPPED,
			"The sword fixture should equip.")
	var foe: Entity = _make_actor("Goblin", Vector2i(1, 20), false, false)
	foe.team = Helper.EntityTeam.FOE
	_actions.fumble_chance = 1.0
	_begin(actor)
	Journal.clear()
	var labels_before: Array[String] = _floating_label_texts(_level)
	_expect(_actions.attack(actor, foe),
			"A fumbled attack should return as a spent action.")
	_expect(foe.hit_points == 50
			and not _journal_has_attack_on("Goblin"),
			"A fumbled attack should be voided before any strike.")
	_expect_fumbled(labels_before, "Aria", "melee", sword)
	_expect(not sword.is_equipped and not actor.inventory.has(sword),
			"A fumbled sword should leave hand and inventory.")
	_expect(_board.get_origin(sword) == Vector2i(0, 20)
			and _board.get_elements_at(Vector2i(0, 20)).has(sword),
			"A fumbled sword should land on the attacker's tile.")
	_expect(actor.get_equipped_items().is_empty(),
			"A fumbled attack should leave every slot free.")
	_expect(Journal.entries.has("Aria fumbles and drops the %s."
			% _sword_data.name),
			"The fumble should journal dropping the authored weapon name.")


func _test_no_roll_cases() -> void:
	# Without the fumbling property, chance 1.0 changes nothing.
	var calm: Entity = _make_actor("Aria", Vector2i(0, 40), true, false)
	var calm_sword: Item = _make_item(_sword_data, false)
	calm.inventory = [calm_sword]
	_expect(calm.equip(calm_sword) == Entity.EquipResult.EQUIPPED,
			"The calm sword fixture should equip.")
	var calm_foe: Entity = _make_actor("Goblin", Vector2i(1, 40),
			false, false)
	_actions.fumble_chance = 1.0
	_actions._rng.seed = 31337
	_begin(calm)
	Journal.clear()
	var labels_before: Array[String] = _floating_label_texts(_level)
	Dice.seed_rng(1234)
	_expect(_actions.attack(calm, calm_foe)
			and _journal_has_attack_on("Goblin"),
			"A non-fumbling attack should happen at fumble chance 1.0.")
	_expect(calm_sword.is_equipped
			and not _new_label_texts(labels_before).has("FUMBLING"),
			"A non-fumbling attack should keep its weapon and show nothing.")
	_expect_rng_untouched(31337, "An attack without the fumbling property")

	# With the property but chance 0.0, the attack proceeds as normal.
	var steady: Entity = _make_actor("Bryn", Vector2i(0, 60), true, true)
	var steady_sword: Item = _make_item(_sword_data, false)
	steady.inventory = [steady_sword]
	_expect(steady.equip(steady_sword) == Entity.EquipResult.EQUIPPED,
			"The steady sword fixture should equip.")
	var steady_foe: Entity = _make_actor("Goblin", Vector2i(1, 60),
			false, false)
	_actions.fumble_chance = 0.0
	_begin(steady)
	Journal.clear()
	labels_before = _floating_label_texts(_level)
	Dice.seed_rng(1234)
	_expect(_actions.attack(steady, steady_foe)
			and _journal_has_attack_on("Goblin"),
			"At fumble chance 0.0 the fumbling attack should happen.")
	_expect(steady_sword.is_equipped
			and not _new_label_texts(labels_before).has("FUMBLING"),
			"At fumble chance 0.0 the weapon should stay equipped.")

	# Unarmed and natural attacks carry no weapon: no roll is consumed,
	# even on a multi-strike profile, and the attack proceeds.
	var claw: NaturalAttackData = NaturalAttackData.new()
	claw.name = "Claw"
	claw.strikes = 3
	claw.damage_dice = 1
	claw.damage_sides = 4
	var brawler: Entity = _make_actor("Cara", Vector2i(0, 80), true, true)
	var brawler_foe: Entity = _make_actor("Goblin", Vector2i(1, 80),
			false, false)
	var natural_profile: AttackProfile = Combat.attack_profile(
			brawler, claw)
	_expect(natural_profile.weapon == null
			and natural_profile.strikes == claw.strikes,
			"The natural fixture profile should be weaponless and "
			+ "multi-strike.")
	_actions.fumble_chance = 1.0
	_actions._rng.seed = 777
	_begin(brawler)
	Journal.clear()
	labels_before = _floating_label_texts(_level)
	Dice.seed_rng(4321)
	_expect(_actions.attack(brawler, brawler_foe, natural_profile)
			and _actions.has_acted(),
			"A natural multi-strike attack should proceed and spend.")
	_expect(_journal_attack_line_count() >= 1,
			"A natural multi-strike attack should strike.")
	_expect(not _new_label_texts(labels_before).has("FUMBLING"),
			"A natural attack should never show FUMBLING.")
	_expect_rng_untouched(777, "A natural attack without a weapon")


func _test_multi_strike_rolls_once() -> void:
	var actor: Entity = _make_actor("Aria", Vector2i(0, 100), true, true)
	var sword: Item = _make_item(_sword_data, false)
	actor.inventory = [sword]
	_expect(actor.equip(sword) == Entity.EquipResult.EQUIPPED,
			"The multi-strike sword fixture should equip.")
	var foe: Entity = _make_actor("Goblin", Vector2i(1, 100), false, false)
	var profile: AttackProfile = Combat.attack_profile(actor)
	profile.strikes = 3
	_actions.fumble_chance = 1.0
	_actions._rng.seed = 4242
	_begin(actor)
	Journal.clear()
	var labels_before: Array[String] = _floating_label_texts(_level)
	_expect(_actions.attack(actor, foe, profile),
			"A fumbled multi-strike attack should spend the action.")
	_expect(foe.hit_points == 50
			and not _journal_has_attack_on("Goblin"),
			"A fumbled multi-strike attack should land no strike.")
	_expect_fumbled(labels_before, "Aria", "multi-strike", sword)
	_expect_rng_after_one_roll(4242, "A multi-strike fumble")


func _test_bow_fumble() -> void:
	var actor: Entity = _make_actor("Aria", Vector2i(0, 120), true, true)
	var bow: Item = _make_item(_bow_data, false)
	var arrow: Item = _make_item(_arrow_data, false)
	actor.inventory = [bow, arrow]
	_expect(actor.equip(bow) == Entity.EquipResult.EQUIPPED,
			"The bow fixture should equip.")
	_expect(actor.equip(arrow) == Entity.EquipResult.EQUIPPED,
			"The arrow fixture should equip.")
	_expect(Ranged.can_use(actor),
			"The fixture should have a usable ranged loadout.")
	_actions.fumble_chance = 1.0
	_begin(actor)
	Journal.clear()
	var labels_before: Array[String] = _floating_label_texts(_level)
	_expect(_actions.fire_ranged(actor, Vector2i.RIGHT),
			"A fumbled shot should return as a spent action.")
	_expect(not _journal_has("fired"),
			"A fumbled shot should not journal a shot.")
	_expect_fumbled(labels_before, "Aria", "bow shot", bow)
	_expect(not bow.is_equipped and not actor.inventory.has(bow)
			and _board.get_origin(bow) == Vector2i(0, 120),
			"A fumbled shot should drop the launcher on the shooter's tile.")
	_expect(arrow.is_equipped and actor.inventory.has(arrow),
			"A fumbled shot should keep the ammo equipped and carried.")

	# Control: at chance 0.0 the same loadout fires and keeps the bow.
	var control: Entity = _make_actor("Bryn", Vector2i(0, 140), true, true)
	var control_bow: Item = _make_item(_bow_data, false)
	var control_arrow: Item = _make_item(_arrow_data, false)
	control.inventory = [control_bow, control_arrow]
	_expect(control.equip(control_bow) == Entity.EquipResult.EQUIPPED,
			"The control bow fixture should equip.")
	_expect(control.equip(control_arrow) == Entity.EquipResult.EQUIPPED,
			"The control arrow fixture should equip.")
	_actions.fumble_chance = 0.0
	_begin(control)
	Journal.clear()
	_expect(_actions.fire_ranged(control, Vector2i.RIGHT)
			and _journal_has("fired"),
			"At fumble chance 0.0 the shot should fire.")
	_expect(control_bow.is_equipped,
			"At fumble chance 0.0 the bow should stay equipped.")


func _test_thrown_fumble() -> void:
	var thrown_race: RaceData = RaceData.new()
	thrown_race.base_speed = 5.0
	thrown_race.body = BodyData.new()
	thrown_race.body.anatomy = [_quiver, _main_hand, _offhand]
	var chakram_data: EntityData = EntityData.new()
	chakram_data.race = thrown_race
	chakram_data.base_abilities = _base_abilities
	var actor: Entity = _make_actor_with_data(
			"Aria", chakram_data, Vector2i(0, 160), true, true)
	var chakram: Item = _make_item(_chakram_data, false)
	actor.inventory = [chakram]
	_expect(actor.equip(chakram) == Entity.EquipResult.EQUIPPED,
			"The chakram fixture should equip.")
	_expect(Ranged.can_use(actor),
			"The chakram fixture should have a usable thrown loadout.")
	_actions.fumble_chance = 1.0
	_begin(actor)
	Journal.clear()
	var labels_before: Array[String] = _floating_label_texts(_level)
	_expect(_actions.fire_ranged(actor, Vector2i.RIGHT),
			"A fumbled throw-shot should return as a spent action.")
	_expect(not _journal_has("fired"),
			"A fumbled throw-shot should not journal a shot.")
	_expect_fumbled(labels_before, "Aria", "thrown shot", chakram)
	_expect(not chakram.is_equipped and not actor.inventory.has(chakram)
			and _board.get_origin(chakram) == Vector2i(0, 160),
			"A fumbled thrown weapon should drop at the thrower's feet.")


func _test_cursed_fumble() -> void:
	var actor: Entity = _make_actor("Aria", Vector2i(0, 180), true, true)
	var sword: Item = _make_item(_sword_data, false)
	actor.inventory = [sword]
	_expect(actor.equip(sword) == Entity.EquipResult.EQUIPPED,
			"The cursed sword fixture should equip first.")
	sword.mystic_modifier = Helper.MysticModifier.CURSED
	var foe: Entity = _make_actor("Goblin", Vector2i(1, 180), false, false)
	_actions.fumble_chance = 1.0
	_begin(actor)
	Journal.clear()
	var labels_before: Array[String] = _floating_label_texts(_level)
	_expect(_actions.attack(actor, foe),
			"A cursed fumble should still spend and void the attack.")
	_expect(foe.hit_points == 50
			and not _journal_has_attack_on("Goblin"),
			"A cursed fumble should land no strike.")
	_expect(_actions.has_acted()
			and _actions.last_cost == TurnManager.ACTION_COST,
			"A cursed fumble should spend one action.")
	_expect(_last_label_is(labels_before, "FUMBLING"),
			"A cursed fumble should label FUMBLING.")
	_expect(sword.is_equipped and actor.inventory.has(sword),
			"A cursed weapon should stay equipped through a fumble.")
	_expect(_journal_stuck_line("Aria", _sword_data.name),
			"A cursed fumble should journal the weapon stuck to the hand.")


func _test_stun_then_fumble() -> void:
	var actor: Entity = _make_actor("Aria", Vector2i(0, 200), true, true)
	actor.add_property(_stunned)
	var sword: Item = _make_item(_sword_data, false)
	actor.inventory = [sword]
	_expect(actor.equip(sword) == Entity.EquipResult.EQUIPPED,
			"The stun-order sword fixture should equip.")
	var foe: Entity = _make_actor("Goblin", Vector2i(1, 200), false, false)
	_actions.fumble_chance = 1.0
	_actions.stun_chance = 1.0
	_actions._rng.seed = 99
	_begin(actor)
	Journal.clear()
	var labels_before: Array[String] = _floating_label_texts(_level)
	_expect(_actions.attack(actor, foe),
			"A stunned fumbling attack should spend the action on stun.")
	_expect(_last_label_is(labels_before, "STUNNED"),
			"Stun should win over the fumble roll.")
	_expect(not Journal.entries.has("Aria is fumbling.")
			and not _journal_has("fumbles"),
			"A triggered stun should never reach the fumble roll.")
	_expect(sword.is_equipped and foe.hit_points == 50,
			"A triggered stun should keep the weapon and the target.")
	var probe: RandomNumberGenerator = RandomNumberGenerator.new()
	probe.seed = 99
	probe.randf()
	_expect(_actions._rng.randf() == probe.randf(),
			"A stunned attack should consume only the stun roll.")

	# At stun chance 0.0 the same attempt reaches the fumble roll.
	_actions.stun_chance = 0.0
	_begin(actor)
	Journal.clear()
	labels_before = _floating_label_texts(_level)
	_expect(_actions.attack(actor, foe),
			"A fumbling attack past a passed stun roll should spend.")
	_expect_fumbled(labels_before, "Aria", "post-stun attack", sword)
	_expect(not sword.is_equipped and foe.hit_points == 50,
			"The post-stun fumble should drop the sword and void the hit.")


func _test_paralysis_then_fumble() -> void:
	var actor: Entity = _make_actor("Aria", Vector2i(0, 220), true, true)
	actor.add_property(_paralysis)
	var sword: Item = _make_item(_sword_data, false)
	actor.inventory = [sword]
	_expect(actor.equip(sword) == Entity.EquipResult.EQUIPPED,
			"The paralysis-order sword fixture should equip.")
	var foe: Entity = _make_actor("Goblin", Vector2i(1, 220), false, false)
	_actions.fumble_chance = 1.0
	_actions._rng.seed = 55
	_begin(actor)
	Journal.clear()
	var labels_before: Array[String] = _floating_label_texts(_level)
	_expect(not _actions.attack(actor, foe),
			"A paralyzed fumbling attack should refuse for free.")
	_expect(_last_label_is(labels_before, "PARALYZED")
			and not _journal_has("fumbles"),
			"Paralysis should win over both stun and fumble.")
	_expect(sword.is_equipped and not _actions.has_acted(),
			"A paralyzed attack should keep the weapon and spend nothing.")
	_expect_rng_untouched(55, "A paralyzed fumbling attack")


func _test_bump_held_throw_and_cast() -> void:
	# Bumping a hostile goes through attack() and can fumble.
	var bumper: Entity = _make_actor("Aria", Vector2i(0, 240), true, true)
	bumper.team = Helper.EntityTeam.FRIEND
	var bump_sword: Item = _make_item(_sword_data, false)
	bumper.inventory = [bump_sword]
	_expect(bumper.equip(bump_sword) == Entity.EquipResult.EQUIPPED,
			"The bump sword fixture should equip.")
	var bump_foe: Entity = _make_actor("Goblin", Vector2i(1, 240),
			false, false)
	bump_foe.team = Helper.EntityTeam.FOE
	_actions.fumble_chance = 1.0
	_begin(bumper)
	Journal.clear()
	var labels_before: Array[String] = _floating_label_texts(_level)
	_expect(_actions.bump(bumper, Vector2i.RIGHT)
			and _actions.has_acted(),
			"A fumbled bump attack should spend the action.")
	_expect(bump_foe.hit_points == 50
			and not _journal_has_attack_on("Goblin"),
			"A fumbled bump should land no strike.")
	_expect_fumbled(labels_before, "Aria", "bump attack", bump_sword)

	# The fumble cancels a held move like stun and paralysis do.
	var held_actor: Entity = _make_actor("Bryn", Vector2i(0, 260),
			true, true)
	held_actor.team = Helper.EntityTeam.FRIEND
	var held_sword: Item = _make_item(_sword_data, false)
	held_actor.inventory = [held_sword]
	_expect(held_actor.equip(held_sword) == Entity.EquipResult.EQUIPPED,
			"The held sword fixture should equip.")
	var held_foe: Entity = _make_actor("Goblin", Vector2i(1, 260),
			false, false)
	held_foe.team = Helper.EntityTeam.FOE
	_universe.held_move.start(&"right", held_actor)
	_actions.universe = _universe
	_begin(held_actor)
	Journal.clear()
	_expect(_actions.bump(held_actor, Vector2i.RIGHT),
			"A held fumbled bump should spend the action.")
	_expect(not _universe.held_move.active
			and not _universe._path_move_active,
			"A fumble should cancel held-key/click-to-move.")
	_actions.universe = null

	# An explicit throw_item never fumbles.
	var thrower: Entity = _make_actor("Cara", Vector2i(0, 280), true, true)
	var thrown: Item = _make_item(_dagger_data, false)
	thrower.inventory = [thrown]
	_actions.fumble_chance = 1.0
	_begin(thrower)
	Journal.clear()
	labels_before = _floating_label_texts(_level)
	_expect(_actions.throw_item(thrower, thrown, Vector2i(3, 280))
			and _actions.has_acted(),
			"A fumbling entity's explicit throw should succeed.")
	_expect(_board.get_origin(thrown) == Vector2i(3, 280)
			and not _new_label_texts(labels_before).has("FUMBLING"),
			"An explicit throw should land and never fumble.")

	# Casting never fumbles, even with a weapon in hand.
	var caster: Entity = _make_actor("Dara", Vector2i(0, 300), true, true)
	caster.hit_points = 10
	caster.known_spells = [_healing_spell]
	caster.max_mana_points = 200
	caster.mana_points = 20
	var cast_sword: Item = _make_item(_sword_data, false)
	caster.inventory = [cast_sword]
	_expect(caster.equip(cast_sword) == Entity.EquipResult.EQUIPPED,
			"The caster sword fixture should equip.")
	_begin(caster)
	Journal.clear()
	labels_before = _floating_label_texts(_level)
	_expect(_actions.cast_spell(caster, _healing_spell, Vector2i.ZERO)
			and _actions.has_acted(),
			"A fumbling cast should succeed and spend the turn.")
	_expect(caster.mana_points == 20 - _healing_spell.mana_cost
			and cast_sword.is_equipped
			and not _new_label_texts(labels_before).has("FUMBLING"),
			"A cast should spend mana, keep the weapon and never fumble.")


func _make_actor(entity_name: String, origin: Vector2i, playable: bool,
		fumbling: bool) -> Entity:
	return _make_actor_with_data(
			entity_name, _human_entity_data(), origin, playable, fumbling)


func _make_actor_with_data(entity_name: String, entity_data: EntityData,
		origin: Vector2i, playable: bool, fumbling: bool) -> Entity:
	var entity: Entity = Entity.new()
	entity.data = entity_data
	entity.entity_class = _class_data
	entity.display_name = entity_name
	entity.is_playable = playable
	entity.walkable = false
	_add_polygon(entity)
	_level.entities_node.add_child(entity)
	entity.max_hit_points = 50
	entity.hit_points = 50
	entity.skills[_literacy_skill] = SkillProgression.min_value()
	_board.place(entity, origin)
	_created_entities.append(entity)
	if fumbling:
		entity.add_property(_fumbling)
	return entity


func _human_entity_data() -> EntityData:
	var entity_data: EntityData = EntityData.new()
	entity_data.race = _human_race
	entity_data.base_abilities = _base_abilities
	return entity_data


func _make_item(item_data: ItemData, with_parent: bool) -> Item:
	var item: Item = Item.new()
	item.data = item_data
	_add_polygon(item)
	if with_parent:
		_level.items_node.add_child(item)
	_created_items.append(item)
	return item


func _add_polygon(node: Node2D) -> void:
	var polygon: Polygon2D = Polygon2D.new()
	polygon.polygon = PackedVector2Array([
		Vector2(-8, -8), Vector2(8, -8), Vector2(8, 8), Vector2(-8, 8),
	])
	node.add_child(polygon)


func _begin(actor: Entity) -> void:
	_actions.begin_turn(actor)
	_actions.board = _board


func _expect_fumbled(labels_before: Array[String], actor_name: String,
		context: String, _weapon: Item) -> void:
	_expect(_actions.has_acted(),
			"A fumbled %s should spend the action." % context)
	_expect(_actions.last_cost == TurnManager.ACTION_COST,
			"A fumbled %s should cost ACTION_COST." % context)
	_expect(_last_label_is(labels_before, "FUMBLING"),
			"A fumbled %s should label FUMBLING." % context)
	_expect(Journal.entries.has("%s fumbles and drops the %s." % [
			actor_name, _weapon.data.name]),
			"A fumbled %s should journal dropping its weapon." % context)


func _last_label_is(labels_before: Array[String], expected: String) -> bool:
	var labels_after: Array[String] = _floating_label_texts(_level)
	return (labels_after.size() == labels_before.size() + 1
			and not labels_after.is_empty()
			and labels_after[labels_after.size() - 1] == expected)


func _expect_rng_untouched(seed_value: int, context: String) -> void:
	var probe: RandomNumberGenerator = RandomNumberGenerator.new()
	probe.seed = seed_value
	_expect(_actions._rng.randf() == probe.randf(),
			"%s should not consume any fumble roll." % context.capitalize())


func _expect_rng_after_one_roll(seed_value: int, context: String) -> void:
	var probe: RandomNumberGenerator = RandomNumberGenerator.new()
	probe.seed = seed_value
	probe.randf()
	_expect(_actions._rng.randf() == probe.randf(),
			"%s should roll the fumble exactly once." % context.capitalize())


func _journal_has(text: String) -> bool:
	for entry: String in Journal.entries:
		if entry.to_lower().contains(text.to_lower()):
			return true
	return false


func _journal_has_attack_on(target_name: String) -> bool:
	for entry: String in Journal.entries:
		if (entry.contains(target_name)
				and (entry.contains(" misses ")
						or entry.contains(" hits ")
						or entry.contains(" critical hit "))):
			return true
	return false


func _journal_attack_line_count() -> int:
	var count: int = 0
	for entry: String in Journal.entries:
		if (entry.contains(" misses ")
				or entry.contains(" hits ")
				or entry.contains(" critical hit ")):
			count += 1
	return count


## Labels shown since [param labels_before] was taken; floating labels from
## earlier scenarios stay in the level, so whole-list checks would see them.
func _new_label_texts(labels_before: Array[String]) -> Array[String]:
	var result: Array[String] = []
	var labels_after: Array[String] = _floating_label_texts(_level)
	for index: int in range(labels_before.size(), labels_after.size()):
		result.append(labels_after[index])
	return result


## Whether any journal entry is the stuck-to-the-hand fumble line for
## [param actor_name] carrying a weapon named [param weapon_name]. The item
## text may carry its known mystic modifier word, so match on the parts.
func _journal_stuck_line(actor_name: String, weapon_name: String) -> bool:
	for entry: String in Journal.entries:
		if (entry.contains(actor_name + " fumbles, but")
				and entry.contains(weapon_name)
				and entry.contains("stuck to " + actor_name + "'s hand")):
			return true
	return false


func _floating_label_texts(the_level: Level) -> Array[String]:
	var texts: Array[String] = []
	for child: Node in the_level.get_children():
		if child is FloatingLabel:
			texts.append((child.get_node("%Label") as Label).text)
	return texts


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
