extends Node

var failures: PackedStringArray = []

var _main_hand: AnatomyData = null
var _fire_element: ResistanceData = null
var _harm_type: DamageData = null
var _level: Level = null
var _board: Board = null
var _actions: EntityActions = null
var _created_entities: Array[Entity] = []
var _created_items: Array[Item] = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_main_hand = load(
			"res://resources/bodyparts/shared/main_hand.tres") as AnatomyData
	_fire_element = load(
			"res://resources/resistances/fire.tres") as ResistanceData
	_harm_type = load("res://resources/damages/harm.tres") as DamageData
	_expect(_main_hand != null and _fire_element != null and _harm_type != null,
			"Body part, fire element and harm type should load.")
	if _main_hand and _fire_element and _harm_type:
		_test_weapon_beats_natural()
		_test_natural_beats_unarmed()
		_test_entity_list_replaces_race()
		_test_unarmed_fallback()
		_test_authored_attacks()
		_test_weighted_pools()
		_test_ranged_only_unarmed()
		_test_pools_respect_replacement()
		_test_fire_immune_target()
	_cleanup()
	_report_and_finish()


func _test_weapon_beats_natural() -> void:
	var claw: NaturalAttackData = _make_natural(
			"Claw", 3, 6, 2, 0, "STR", _harm_type, _fire_element)
	var entity_data: EntityData = _make_kind([claw], [], 12, 10)
	var entity: Entity = Entity.new()
	entity.data = entity_data
	var weapon_item: Item = Item.new()
	var weapon_data: WeaponData = WeaponData.new()
	weapon_data.damage_dice = 2
	weapon_data.damage_sides = 4
	weapon_data.damage_bonus = 1
	weapon_data.attack_bonus = 3
	weapon_item.data = weapon_data
	entity.equipment[_main_hand] = [weapon_item]

	var profile: AttackProfile = Combat.attack_profile(entity)
	_expect(profile.weapon == weapon_item and profile.natural_attack == null,
			"An equipped weapon should beat a natural attack.")
	_expect(profile.damage_dice == 2 and profile.damage_sides == 4
			and profile.damage_bonus == 1 and profile.attack_bonus == 3,
			"Weapon profile fields should come from the weapon.")
	var explicit_profile: AttackProfile = Combat.attack_profile(entity, claw)
	_expect(explicit_profile.weapon == weapon_item
			and explicit_profile.natural_attack == null,
			"An equipped weapon should beat even an explicitly given "
			+ "natural attack.")
	entity.free()
	weapon_item.free()


func _test_natural_beats_unarmed() -> void:
	var claw: NaturalAttackData = _make_natural(
			"Claw", 3, 6, 2, 1, "DEX", _harm_type, _fire_element)
	var entity: Entity = Entity.new()
	entity.data = _make_kind([claw], [], 12, 14)

	var profile: AttackProfile = Combat.attack_profile(entity)
	_expect(profile.weapon == null and profile.natural_attack == claw,
			"A natural attack should beat the unarmed fallback.")
	_expect(profile.damage_dice == 3 and profile.damage_sides == 6
			and profile.damage_bonus == 2 and profile.attack_bonus == 1,
			"Natural profile dice and bonuses should match the resource.")
	_expect(profile.ability == &"DEX",
			"Natural profile ability should match the resource.")
	_expect(profile.damage_type == _harm_type.id
			and profile.damage_element == _fire_element,
			"Natural profile type and element should match the resource.")
	_expect(not profile.grants_skill and profile.skill == null,
			"Natural attacks should grant no weapon skill.")
	entity.free()


func _test_entity_list_replaces_race() -> void:
	var race_claw: NaturalAttackData = _make_natural(
			"Race Claw", 9, 6, 0, 0, "STR", null, null)
	var entity_claw: NaturalAttackData = _make_natural(
			"Entity Claw", 4, 6, 0, 0, "STR", null, null)
	var overriding: Entity = Entity.new()
	overriding.data = _make_kind([race_claw], [entity_claw], 12, 10)
	_expect(overriding.get_natural_attacks().size() == 1
			and overriding.get_natural_attacks()[0] == entity_claw,
			"A non-empty entity list should replace the race list.")
	_expect(Combat.attack_profile(overriding).damage_dice == 4,
			"The entity attack should drive the profile.")
	overriding.free()

	var inheriting: Entity = Entity.new()
	inheriting.data = _make_kind([race_claw], [], 12, 10)
	_expect(Combat.attack_profile(inheriting).damage_dice == 9,
			"An empty entity list should inherit the race list.")
	inheriting.free()


func _test_unarmed_fallback() -> void:
	var entity: Entity = Entity.new()
	entity.data = _make_kind([], [], 12, 10)
	var profile: AttackProfile = Combat.attack_profile(entity)
	_expect(profile.weapon == null and profile.natural_attack == null,
			"An entity with no attacks should fall back to unarmed.")
	_expect(profile.damage_dice == 1 and profile.damage_sides == 1
			and profile.ability == &"STR" and profile.damage_element == null
			and profile.damage_type == &"physical",
			"The unarmed fallback should stay 1d1 STR physical.")
	entity.free()


func _test_authored_attacks() -> void:
	var dragon_race: RaceData = load(
			"res://resources/races/dragon.tres") as RaceData
	_expect(dragon_race != null and dragon_race.natural_attacks.size() == 2
			and dragon_race.natural_attacks[0].id == &"dragon_claw"
			and dragon_race.natural_attacks[1].id == &"dragon_bite",
			"Dragon race should carry claw then bite.")
	var baby_data: EntityData = load(
			"res://resources/entities/dragons/baby_red_dragon.tres") as EntityData
	_expect(baby_data != null and baby_data.natural_attacks.size() == 2
			and baby_data.natural_attacks[0].id == &"baby_dragon_claw",
			"Baby dragon should override with its weaker claw.")
	var adult_data: EntityData = load(
			"res://resources/entities/dragons/adult_red_dragon.tres") as EntityData
	var adult: Entity = Entity.new()
	adult.data = adult_data
	_expect(adult.get_natural_attacks().size() == 2
			and adult.get_natural_attacks()[0].id == &"dragon_claw",
			"Adult dragon should inherit the race attacks.")
	adult.free()
	var beholder_data: EntityData = load(
			"res://resources/entities/aberrations/beholder.tres") as EntityData
	_expect(beholder_data != null
			and beholder_data.natural_attacks.size() == 1
			and beholder_data.natural_attacks[0].id == &"beholder_bite",
			"Beholder should carry its bite.")
	var human_data: EntityData = load(
			"res://resources/entities/humans/human.tres") as EntityData
	_expect(human_data != null and human_data.natural_attacks.is_empty()
			and human_data.race.natural_attacks.is_empty(),
			"Humans should have no natural attacks.")

	var claw: NaturalAttackData = load(
			"res://resources/natural_attacks/dragon_claw.tres") as NaturalAttackData
	_expect(claw != null and claw.damage_dice == 3 and claw.damage_sides == 6
			and claw.damage_bonus == 2 and claw.ability == "STR"
			and claw.damage_element != null
			and claw.damage_element.id == &"fire",
			"Authored dragon claw should load with its numbers.")


func _test_fire_immune_target() -> void:
	var race: RaceData = RaceData.new()
	race.body = BodyData.new()
	var anatomy: Array[AnatomyData] = [_main_hand]
	race.body.anatomy = anatomy

	var claw: NaturalAttackData = _make_natural(
			"Claw", 2, 6, 0, 20, "STR", _harm_type, _fire_element)
	var attacker_data: EntityData = EntityData.new()
	attacker_data.race = race
	attacker_data.natural_attacks = [claw]
	var attacker_abilities: AbilityScores = AbilityScores.new()
	attacker_abilities.set_score(&"STR", 14)
	attacker_data.base_abilities = attacker_abilities

	var fire_entry: ResistanceEntry = ResistanceEntry.new()
	fire_entry.type = _fire_element
	fire_entry.percent = 100
	var target_data: EntityData = EntityData.new()
	target_data.race = race
	target_data.resistances = [fire_entry]
	target_data.base_abilities = AbilityScores.new()

	_level = Level.new()
	_board = Board.new()
	_board.name = "Board"
	_level.add_child(_board)
	add_child(_level)
	_level.ensure_references()
	_actions = EntityActions.new()
	add_child(_actions)

	var attacker: Entity = _place_entity("Dragon", attacker_data, Vector2i(0, 70))
	var target: Entity = _place_entity("Goblin", target_data, Vector2i(1, 70))
	target.max_hit_points = 50
	target.hit_points = 50

	var hit_confirmed: bool = false
	var hit_line: String = ""
	for attempt: int in range(20):
		Dice.seed_rng(1000 + attempt)
		_begin_action(attacker)
		Journal.clear()
		_actions.attack(attacker, target)
		for line: String in Journal.entries:
			if line.contains(" hits "):
				hit_confirmed = true
				hit_line = line
		if hit_confirmed:
			break
	_expect(hit_confirmed, "The fire claw should land a hit within a few tries.")
	_expect(target.hit_points == 50,
			"A fire-immune target should take 0 from a fire natural attack.")
	_expect(hit_line.contains("with its Claw"),
			"The journal should name the natural attack: %s" % hit_line)


func _cleanup() -> void:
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


func _report_and_finish() -> void:
	if failures.is_empty():
		print("Natural attack tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _test_weighted_pools() -> void:
	var bite: NaturalAttackData = load(
			"res://resources/natural_attacks/king_cobra_bite.tres"
			) as NaturalAttackData
	var sweep: NaturalAttackData = load(
			"res://resources/natural_attacks/king_cobra_tail_sweep.tres"
			) as NaturalAttackData
	var spit: NaturalAttackData = load(
			"res://resources/natural_attacks/king_cobra_spit.tres"
			) as NaturalAttackData
	var cobra_data: EntityData = load(
			"res://resources/entities/snakes/king_cobra.tres") as EntityData
	_expect(bite != null and sweep != null and spit != null
			and cobra_data != null,
			"The authored cobra attacks and entity data should load.")
	if not (bite and sweep and spit and cobra_data):
		return
	_expect(bite.weight >= 1 and not bite.ranged,
			"The authored bite should carry a positive melee weight.")
	_expect(sweep.weight >= 1 and not sweep.ranged
			and sweep.transient_effects.size() == 1
			and sweep.transient_effects[0].properties.size() == 1
			and sweep.transient_effects[0].properties[0].id == &"stunned"
			and sweep.transient_effects[0].probability > 0.0
			and sweep.transient_effects[0].min_turns >= 1
			and sweep.transient_effects[0].max_turns
					>= sweep.transient_effects[0].min_turns,
			"The authored tail sweep should grant stunned for a "
			+ "positive authored duration.")
	_expect(spit.ranged and spit.weight >= 1,
			"The authored spit should be a ranged attack.")

	var cobra: Entity = Entity.new()
	cobra.data = cobra_data
	_expect(Combat.natural_attacks_for(cobra, false).size() == 2
			and Combat.natural_attacks_for(cobra, true).size() == 1
			and Combat.natural_attacks_for(cobra, true)[0] == spit,
			"Pools should split two melee attacks from the ranged spit.")
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 1234567
	var bite_count: int = 0
	var sweep_count: int = 0
	var spit_melee_count: int = 0
	var trials: int = 4000
	for _trial: int in trials:
		var picked: NaturalAttackData = Combat.pick_natural_attack(
				cobra, false, rng)
		if picked == bite:
			bite_count += 1
		elif picked == sweep:
			sweep_count += 1
		elif picked == spit:
			spit_melee_count += 1
	_expect(spit_melee_count == 0,
			"A ranged attack should never enter the melee pool.")
	var bite_share: float = float(bite_count) / float(trials)
	var expected_share: float = (
			float(bite.weight) / float(bite.weight + sweep.weight))
	_expect(absf(bite_share - expected_share) < 0.06
			and sweep_count > 0,
			"The melee pool should pick bite at its authored weight "
			+ "share %.3f (got %.3f)." % [expected_share, bite_share])
	var ranged_rng: RandomNumberGenerator = RandomNumberGenerator.new()
	ranged_rng.seed = 99
	var spit_count: int = 0
	for _trial: int in 100:
		if Combat.pick_natural_attack(cobra, true, ranged_rng) == spit:
			spit_count += 1
	_expect(spit_count == 100,
			"The ranged pool should always pick the spit.")
	cobra.free()


func _test_ranged_only_unarmed() -> void:
	var spit: NaturalAttackData = _make_natural(
			"Spit", 4, 6, 0, 0, "DEX", null, null, 1, true)
	var entity: Entity = Entity.new()
	entity.data = _make_kind([], [spit], 12, 14)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 7
	_expect(Combat.pick_natural_attack(entity, false, rng) == null,
			"A ranged-only entity should have an empty melee pool.")
	_expect(Combat.pick_natural_attack(entity, true, rng) == spit,
			"A ranged-only entity should pick its ranged attack.")
	var profile: AttackProfile = Combat.attack_profile(entity)
	_expect(profile.weapon == null and profile.natural_attack == null
			and profile.damage_dice == 1 and profile.damage_sides == 1,
			"An entity with only ranged attacks should attack unarmed "
			+ "in melee.")
	entity.free()


func _test_pools_respect_replacement() -> void:
	var race_melee: NaturalAttackData = _make_natural(
			"Race Melee", 9, 6, 0, 0, "STR", null, null)
	var race_ranged: NaturalAttackData = _make_natural(
			"Race Ranged", 9, 6, 0, 0, "STR", null, null, 1, true)
	var entity_melee: NaturalAttackData = _make_natural(
			"Entity Melee", 4, 6, 0, 0, "STR", null, null)
	var entity: Entity = Entity.new()
	entity.data = _make_kind([race_melee, race_ranged], [entity_melee],
			12, 10)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 31
	_expect(Combat.pick_natural_attack(entity, false, rng) == entity_melee
			and Combat.pick_natural_attack(entity, true, rng) == null,
			"The entity list should replace the race list in both pools.")
	entity.free()


func _make_natural(display_name: String, dice: int, sides: int, bonus: int,
		attack_bonus_value: int, ability_code: String,
		damage_type_data: DamageData,
		damage_element_data: ResistanceData,
		weight_value: int = 1, ranged_value: bool = false
		) -> NaturalAttackData:
	var natural: NaturalAttackData = NaturalAttackData.new()
	natural.name = display_name
	natural.damage_dice = dice
	natural.damage_sides = sides
	natural.damage_bonus = bonus
	natural.attack_bonus = attack_bonus_value
	natural.ability = ability_code
	natural.damage_type = damage_type_data
	natural.damage_element = damage_element_data
	natural.weight = weight_value
	natural.ranged = ranged_value
	return natural


func _make_kind(race_attacks: Array[NaturalAttackData],
		entity_attacks: Array[NaturalAttackData],
		str_score: int, dex_score: int) -> EntityData:
	var entity_data: EntityData = EntityData.new()
	var race: RaceData = RaceData.new()
	var body: BodyData = BodyData.new()
	body.anatomy = [_main_hand]
	race.body = body
	race.natural_attacks = race_attacks
	entity_data.race = race
	entity_data.natural_attacks = entity_attacks
	var abilities: AbilityScores = AbilityScores.new()
	abilities.set_score(&"STR", str_score)
	abilities.set_score(&"DEX", dex_score)
	entity_data.base_abilities = abilities
	return entity_data


func _place_entity(display_name: String, entity_data: EntityData,
		origin: Vector2i) -> Entity:
	var entity: Entity = Entity.new()
	entity.data = entity_data
	entity.display_name = display_name
	_level.add_child(entity)
	_board.place(entity, origin)
	entity.max_hit_points = 50
	entity.hit_points = 50
	_created_entities.append(entity)
	return entity


func _begin_action(actor: Entity) -> void:
	_actions.begin_turn(actor)
	_actions.board = _board


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
