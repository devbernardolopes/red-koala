extends Node

var failures: PackedStringArray = []
var _stats_change_count: int = 0

const REMOVED_ENTITY_FIELDS: Array[StringName] = [
	&"playable", &"level", &"attack", &"defense", &"hit_points", &"mana_points",
]


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_speed_override()
	_test_transient_slowness_speed()
	_test_petrifying_speed()
	_test_natural_armor_and_ac()
	_test_removed_properties()
	_report_and_finish()


func _test_speed_override() -> void:
	var inheriting: Entity = _make_entity(_make_kind(5.0, 0.0, 0, 0, 10, []))
	_expect(inheriting.total_speed == 5.0,
			"Speed 0 on the kind should inherit the race base speed.")
	inheriting.free()

	var overriding: Entity = _make_entity(_make_kind(5.0, 3.5, 0, 0, 10, []))
	_expect(overriding.total_speed == 3.5,
			"A positive kind speed should override the race base speed.")
	overriding.free()

	var modified: Entity = Entity.new()
	modified.data = _make_kind(5.0, 0.0, 0, 0, 10, [])
	modified.speed_modifier = 1.5
	modified._init_values()
	_expect(modified.total_speed == 6.5,
			"Speed modifier should add to the inherited race speed.")
	modified.free()

	var quickened: Entity = _make_entity(_make_kind(
			5.0, 3.5, 0, 0, 10, [_make_property(&"quickness")]))
	_expect(quickened.total_speed == 6.0,
			"Quickness should add 2.5 on top of the kind override.")
	quickened.free()

	var recomputed: Entity = _make_entity(_make_kind(5.0, 0.0, 0, 0, 10, []))
	recomputed.added_properties = [_make_property(&"quickness")]
	_expect(recomputed.total_speed == 7.5,
			"Recomputation after property changes should keep quickness.")
	recomputed.free()

	var slowed: Entity = _make_entity(_make_kind(
			5.0, 0.0, 0, 0, 10, [_make_property(&"slowness")]))
	_expect(slowed.total_speed == 2.5
			and slowed.get_effective_speed() == 2.5,
			"Slowness should subtract 2.5 from the base speed.")
	slowed.free()

	var both: Entity = _make_entity(_make_kind(
			5.0, 0.0, 0, 0, 10,
			[_make_property(&"quickness"), _make_property(&"slowness")]))
	_expect(both.total_speed == 5.0,
			"Quickness and slowness should cancel out.")
	both.free()

	var floored: Entity = _make_entity(_make_kind(
			1.5, 0.0, 0, 0, 10, [_make_property(&"slowness")]))
	_expect(floored.total_speed == -1.0
			and floored.get_effective_speed() == 1.0,
			"Effective speed should never drop below 1.0.")
	floored.encumbrance_level = Encumbrance.EncumbranceLevel.STRAINED
	_expect(floored.get_effective_speed() == 1.0,
			"The speed floor should also hold when encumbered.")
	floored.free()

	var burdened: Entity = _make_entity(_make_kind(
			5.0, 0.0, 0, 0, 10, [_make_property(&"slowness")]))
	burdened.encumbrance_level = Encumbrance.EncumbranceLevel.BURDENED
	_expect(is_equal_approx(burdened.get_effective_speed(), 1.875),
			"Above the floor the encumbrance multiplier should still apply.")
	burdened.free()

	var slow_and_strained: Entity = _make_entity(
			_make_kind(1.5, 0.0, 0, 0, 10, []))
	slow_and_strained.encumbrance_level = (
			Encumbrance.EncumbranceLevel.STRAINED)
	_expect(slow_and_strained.get_effective_speed() == 1.0,
			"The floor should apply after the encumbrance multiplier, "
			+ "not before it.")
	slow_and_strained.free()


func _test_transient_slowness_speed() -> void:
	var actor: Entity = _make_entity(_make_kind(5.0, 0.0, 0, 0, 10, []))
	var fast: Entity = _make_entity(_make_kind(5.0, 0.0, 0, 0, 10, []))
	_stats_change_count = 0
	actor.stats_changed.connect(_record_stats_changed)

	var effect: TransientEffectData = _make_transient_property_effect(
			&"slowness", 1)
	_expect(actor.apply_transient_effects([effect]),
			"Applying transient slowness should succeed.")
	_expect(actor.has_property_id(&"slowness")
			and actor.total_speed == 2.5
			and actor.get_effective_speed() == 2.5,
			"Transient slowness should slow the entity immediately.")
	_expect(_stats_change_count > 0,
			"Gaining transient slowness should emit stats_changed at once, "
			+ "so speed UI refreshes immediately.")

	var turn_manager: TurnManager = TurnManager.new()
	turn_manager._order = [actor, fast]
	actor.energy = 0
	fast.energy = 0
	turn_manager._start_round()
	_expect(turn_manager._order.front() == fast,
			"Turn order should refresh from the slowed speed at round start.")
	_expect(actor.energy == 3 and fast.energy == 5,
			"Energy grants should use current speeds (2.5 rounds to 3).")

	var stats_at_slowest: int = _stats_change_count
	for _tick: int in 5:
		if not actor.has_property_id(&"slowness"):
			break
		actor.tick_transient_effects()
	_expect(not actor.has_property_id(&"slowness")
			and actor.total_speed == 5.0
			and actor.get_effective_speed() == 5.0,
			"When transient slowness expires, speed should return to normal.")
	_expect(_stats_change_count > stats_at_slowest,
			"Expiring slowness should emit stats_changed at once.")
	actor.energy = 0
	turn_manager._start_round()
	_expect(actor.energy == 5,
			"Energy grants after expiry should use the restored speed.")
	turn_manager.free()
	actor.free()
	fast.free()


func _test_petrifying_speed() -> void:
	# Innate petrifying quarters the speed; total speed itself is untouched.
	var petrified: Entity = _make_entity(_make_kind(
			8.0, 0.0, 0, 0, 10, [_make_property(&"petrifying")]))
	_expect(petrified.total_speed == 8.0
			and petrified.get_effective_speed() == 2.0,
			"Petrifying should multiply speed 8 by 0.25 to 2.0.")
	_expect(petrified.get_challenge_speed() == 2.0,
			"Innate petrifying should count toward challenge speed.")
	petrified.free()

	# The 1.0 floor applies once, after the multiplier.
	var floored: Entity = _make_entity(_make_kind(
			2.0, 0.0, 0, 0, 10, [_make_property(&"petrifying")]))
	_expect(floored.get_effective_speed() == 1.0
			and floored.get_challenge_speed() == 1.0,
			"Petrified speed 2 should floor at 1.0, not 0.5.")
	floored.free()

	# Slowness is subtracted inside total speed before the multiplier, so
	# (10 - 2.5) * 0.25 = 1.875; multiplying first would floor at 1.0.
	var slowed: Entity = _make_entity(_make_kind(
			10.0, 0.0, 0, 0, 10,
			[_make_property(&"petrifying"), _make_property(&"slowness")]))
	_expect(is_equal_approx(slowed.get_effective_speed(), 1.875),
			"Slowness should apply before the petrifying multiplier.")
	# Encumbrance stacks multiplicatively with petrifying, floor last:
	# 7.5 * 0.75 (burdened) * 0.25 = 1.40625.
	slowed.encumbrance_level = Encumbrance.EncumbranceLevel.BURDENED
	_expect(is_equal_approx(slowed.get_effective_speed(), 1.40625),
			"Encumbrance should stack with petrifying before the floor.")
	slowed.free()

	# Transient petrifying slows the entity but must not change its
	# challenge speed or XP reward.
	var temporary: Entity = _make_entity(_make_kind(8.0, 0.0, 0, 0, 10, []))
	_expect(temporary.apply_transient_effects(
			[_make_transient_property_effect(&"petrifying", 1)]),
			"Applying transient petrifying should succeed.")
	_expect(temporary.get_effective_speed() == 2.0,
			"Transient petrifying should slow speed 8 to 2.0 at once.")
	_expect(temporary.get_challenge_speed() == 8.0,
			"Transient petrifying should not count toward challenge speed.")
	temporary.free()

	# A transient duplicate of innate petrifying does not stack: the
	# multiplier applies once, in both effective and challenge speed.
	var duplicated: Entity = _make_entity(_make_kind(
			8.0, 0.0, 0, 0, 10, [_make_property(&"petrifying")]))
	duplicated.apply_transient_effects(
			[_make_transient_property_effect(&"petrifying", 1)])
	_expect(duplicated.get_effective_speed() == 2.0
			and duplicated.get_challenge_speed() == 2.0,
			"A transient petrifying duplicate should not multiply twice.")
	duplicated.free()

	# Sources compose independently: innate petrifying keeps counting
	# toward challenge speed while a transient slowness is backed out.
	# Effective (8 - 2.5) * 0.25 = 1.375; challenge 8 * 0.25 = 2.0.
	var mixed: Entity = _make_entity(_make_kind(
			8.0, 0.0, 0, 0, 10, [_make_property(&"petrifying")]))
	mixed.apply_transient_effects(
			[_make_transient_property_effect(&"slowness", 1)])
	_expect(is_equal_approx(mixed.get_effective_speed(), 1.375)
			and mixed.get_challenge_speed() == 2.0,
			"Innate petrifying should keep counting under transient "
			+ "slowness.")
	mixed.free()


func _record_stats_changed() -> void:
	_stats_change_count += 1


func _make_transient_property_effect(property_id: StringName,
		turns: int) -> TransientEffectData:
	var effect: TransientEffectData = TransientEffectData.new()
	effect.properties = [_make_property(property_id)]
	effect.min_turns = turns
	effect.max_turns = turns
	return effect


func _test_natural_armor_and_ac() -> void:
	var bare: Entity = _make_entity(_make_kind(5.0, 0.0, 3, 2, 10, []))
	_expect(bare.get_natural_armor() == 5,
			"Natural armor should be race natural armor plus kind bonus.")
	_expect(Combat.armor_class(bare) == 15,
			"AC without worn armor should be 10 + natural armor + DEX mod.")
	bare.free()

	var armored: Entity = _make_entity(_make_kind(5.0, 0.0, 3, 2, 14, []))
	_expect(Combat.armor_class(armored) == 17,
			"AC should add worn armor and the full DEX modifier.")
	var slot: AnatomyData = AnatomyData.new()
	var armor_item: Item = Item.new()
	var armor_data: ArmorData = ArmorData.new()
	armor_data.defense = 4
	armor_item.data = armor_data
	armored.equipment[slot] = [armor_item]
	_expect(Combat.armor_class(armored) == 21,
			"Natural armor should stack flat with worn armor.")
	armored.free()
	armor_item.free()

	var hero_data: EntityData = load(
			"res://resources/entities/humans/human.tres") as EntityData
	var wizard: ClassData = load(
			"res://resources/classes/wizard.tres") as ClassData
	_expect(hero_data != null and wizard != null,
			"Human data and Wizard class should load for the hero check.")
	if hero_data and wizard:
		var hero: Entity = Entity.new()
		hero.data = hero_data
		hero.entity_class = wizard
		hero._update_abilities()
		hero._init_values()
		_expect(hero.get_natural_armor() == 0,
				"Heroes should have no natural armor.")
		_expect(Combat.armor_class(hero)
				== 10 + Combat.ability_modifier(hero.get_ability_score(&"DEX")),
				"Hero AC should be unchanged: 10 + DEX modifier.")
		hero.free()

	var empty: Entity = Entity.new()
	_expect(empty.get_natural_armor() == 0,
			"Natural armor without entity data should be 0.")
	empty.free()


func _test_removed_properties() -> void:
	var entity_paths: Array[String] = []
	_collect_tres("res://resources/entities", entity_paths)
	_expect(not entity_paths.is_empty(),
			"Should find entity resources to check.")
	for path: String in entity_paths:
		var entity_data: EntityData = load(path) as EntityData
		_expect(entity_data != null, "EntityData should load: %s" % path)
		if not entity_data:
			continue
		var names: Dictionary = _property_names(entity_data)
		for field_name: StringName in REMOVED_ENTITY_FIELDS:
			_expect(not names.has(field_name),
					"%s should no longer have %s." % [path, field_name])
		_expect(names.has(&"speed") and names.has(&"natural_armor_bonus"),
				"%s should keep speed and natural_armor_bonus." % path)

	var race_paths: Array[String] = []
	_collect_tres("res://resources/races", race_paths)
	for path: String in race_paths:
		var race: RaceData = load(path) as RaceData
		_expect(race != null, "RaceData should load: %s" % path)
		if not race:
			continue
		var names: Dictionary = _property_names(race)
		_expect(not names.has(&"body_old") and not names.has(&"base_defense"),
				"%s should no longer have body_old/base_defense." % path)
		_expect(names.has(&"natural_armor"),
				"%s should have natural_armor." % path)

	var echo: RaceData = load("res://resources/races/echo.tres") as RaceData
	_expect(echo != null and echo.natural_armor == 8,
			"Echo natural armor should carry over its explicit defense 8.")
	var human_race: RaceData = load(
			"res://resources/races/human.tres") as RaceData
	_expect(human_race != null and human_race.natural_armor == 0,
			"Human natural armor should default to 0.")


func _report_and_finish() -> void:
	if failures.is_empty():
		print("Stat ownership tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _make_kind(race_speed: float, kind_speed: float, race_natural: int,
		kind_bonus: int, dex_score: int,
		properties: Array[PropertyData]) -> EntityData:
	var entity_data: EntityData = EntityData.new()
	var race: RaceData = RaceData.new()
	race.base_speed = race_speed
	race.natural_armor = race_natural
	var body: BodyData = BodyData.new()
	body.anatomy = [AnatomyData.new()]
	race.body = body
	entity_data.race = race
	entity_data.speed = kind_speed
	entity_data.natural_armor_bonus = kind_bonus
	entity_data.properties = properties
	var abilities: AbilityScores = AbilityScores.new()
	abilities.set_score(&"DEX", dex_score)
	entity_data.base_abilities = abilities
	return entity_data


func _make_entity(entity_data: EntityData) -> Entity:
	var entity: Entity = Entity.new()
	entity.data = entity_data
	entity._update_abilities()
	entity._init_values()
	return entity


func _make_property(property_id: StringName) -> PropertyData:
	var property: PropertyData = PropertyData.new()
	property.id = property_id
	return property


func _property_names(resource: Resource) -> Dictionary:
	var names: Dictionary = {}
	for prop: Dictionary in resource.get_property_list():
		names[StringName(prop["name"])] = true
	return names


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
