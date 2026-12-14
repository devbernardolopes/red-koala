extends Node

var failures: PackedStringArray = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_cap_clamp()
	_test_floor_and_hard_max()
	_test_independent_adjustments()
	_test_shared_data_unchanged()
	_test_authored_resources()
	_test_level_player_adjust()
	_report_and_finish()


func _test_cap_clamp() -> void:
	var race: RaceData = _make_race(_make_scores({
		&"STR": 20, &"DEX": 20, &"CON": 20, &"INT": 20, &"WIS": 20, &"CHA": 20,
	}))
	var entity_data: EntityData = _make_entity_data(race, _make_scores({
		&"STR": 18, &"DEX": 10, &"CON": 10, &"INT": 10, &"WIS": 10, &"CHA": 10,
	}))
	var entity: Entity = _make_entity(entity_data, _make_scores({&"STR": 5}))
	entity._update_abilities()
	_expect(entity.get_ability_score(&"STR") == 20,
			"Base 18 + adjust 5 should clamp to the race cap of 20.")
	_expect(entity.get_ability_modifier(&"STR") == Combat.ability_modifier(20),
			"Modifier should come from the clamped score.")
	entity.free()


func _test_floor_and_hard_max() -> void:
	var race: RaceData = _make_race(_make_scores({&"STR": 20}))
	var entity_data: EntityData = _make_entity_data(race, _make_scores({&"STR": 5}))
	var floored: Entity = _make_entity(entity_data, _make_scores({&"STR": -9}))
	floored._update_abilities()
	_expect(floored.get_ability_score(&"STR") == 1,
			"Base 5 + adjust -9 should floor at 1.")
	floored.free()

	var uncapped_data: EntityData = _make_entity_data(
			_make_race(AbilityScores.new()), _make_scores({&"STR": 25}))
	var uncapped: Entity = _make_entity(uncapped_data, _make_scores({&"STR": 10}))
	uncapped._update_abilities()
	_expect(uncapped.get_ability_score(&"STR") == AbilityScores.HARD_MAX,
			"A cap of 0 should fall back to HARD_MAX (30), not the raw total.")
	_expect(uncapped.get_ability_score(&"XXX") == 0,
			"Unknown ability codes should score 0.")
	_expect(uncapped.get_ability_modifier(&"XXX") == 0,
			"Unknown ability codes should have modifier 0.")
	uncapped.free()

	var raceless_data: EntityData = _make_entity_data(
			null, _make_scores({&"STR": 25}))
	var raceless: Entity = _make_entity(raceless_data, _make_scores({&"STR": 10}))
	raceless._update_abilities()
	_expect(raceless.get_ability_score(&"STR") == AbilityScores.HARD_MAX,
			"An entity without a race should cap at HARD_MAX.")
	raceless.free()


func _test_independent_adjustments() -> void:
	var entity_data: EntityData = _make_entity_data(
			_make_race(null), _make_scores({
				&"STR": 10, &"DEX": 10, &"CON": 10,
				&"INT": 10, &"WIS": 10, &"CHA": 10,
			}))
	var strong: Entity = _make_entity(entity_data, _make_scores({&"STR": 3}))
	var weak: Entity = _make_entity(entity_data, _make_scores({&"STR": -2}))
	for _repeat: int in range(2):
		strong._update_abilities()
		weak._update_abilities()
	_expect(strong.get_ability_score(&"STR") == 13,
			"First entity should keep its own adjustment.")
	_expect(weak.get_ability_score(&"STR") == 8,
			"Second entity should keep its own adjustment.")
	strong.free()
	weak.free()


func _test_shared_data_unchanged() -> void:
	var caps: AbilityScores = _make_scores({
		&"STR": 20, &"DEX": 20, &"CON": 20, &"INT": 20, &"WIS": 20, &"CHA": 20,
	})
	var base: AbilityScores = _make_scores({
		&"STR": 18, &"DEX": 10, &"CON": 10, &"INT": 10, &"WIS": 10, &"CHA": 10,
	})
	var adjust: AbilityScores = _make_scores({&"STR": 5, &"CHA": -3})
	var entity_data: EntityData = _make_entity_data(_make_race(caps), base)
	var entity: Entity = _make_entity(entity_data, adjust)
	var base_before: Dictionary = _snapshot(base)
	var caps_before: Dictionary = _snapshot(caps)
	var adjust_before: Dictionary = _snapshot(adjust)
	for _repeat: int in range(3):
		entity._update_abilities()
	_expect(_snapshot(entity_data.base_abilities) == base_before,
			"Base scores should be unchanged after updating abilities.")
	_expect(_snapshot(entity_data.race.ability_caps) == caps_before,
			"Race caps should be unchanged after updating abilities.")
	_expect(_snapshot(adjust) == adjust_before,
			"Adjustment should be unchanged after updating abilities.")
	entity.free()


func _test_authored_resources() -> void:
	var race_paths: Array[String] = []
	_collect_tres("res://resources/races", race_paths)
	_expect(not race_paths.is_empty(), "Should find race resources to check.")
	for path: String in race_paths:
		var race: RaceData = load(path) as RaceData
		_expect(race != null, "Race should load: %s" % path)
		if not race:
			continue
		_expect(race.ability_caps != null,
				"%s should have ability_caps." % path)
		if race.ability_caps:
			for code: StringName in AbilityScores.CODES:
				var cap: int = race.ability_caps.get_score(code)
				# Authored race caps may exceed HARD_MAX, which is only the
				# no-cap fallback: the human caps are authored at 40.
				_expect(cap >= 1 and cap <= 40,
						"%s cap %s=%d outside 1..40." % [path, code, cap])

	var entity_paths: Array[String] = []
	_collect_tres("res://resources/entities", entity_paths)
	_expect(not entity_paths.is_empty(),
			"Should find entity resources to check.")
	for path: String in entity_paths:
		var entity_data: EntityData = load(path) as EntityData
		_expect(entity_data != null, "EntityData should load: %s" % path)
		if not entity_data:
			continue
		_expect(entity_data.base_abilities != null,
				"%s should have base_abilities." % path)
		if not entity_data.base_abilities:
			continue
		for code: StringName in AbilityScores.CODES:
			var base_score: int = entity_data.base_abilities.get_score(code)
			_expect(base_score >= 1 and base_score <= AbilityScores.HARD_MAX,
					"%s base %s=%d outside 1..30." % [path, code, base_score])
			if entity_data.race and entity_data.race.ability_caps:
				var cap: int = entity_data.race.ability_caps.get_score(code)
				if cap <= 0:
					cap = AbilityScores.HARD_MAX
				_expect(base_score <= cap,
						"%s base %s=%d exceeds cap %d."
						% [path, code, base_score, cap])


func _test_level_player_adjust() -> void:
	var scene: PackedScene = load(
			"res://scenes/levels/level_01.tscn") as PackedScene
	_expect(scene != null, "Level 01 should load.")
	if not scene:
		return
	var level: Node = scene.instantiate()
	var player: Entity = level.get_node_or_null(
			"Entities/HumanFemaleLight") as Entity
	_expect(player != null,
			"Level 01 should have the HumanFemaleLight player.")
	if player:
		_expect(player.ability_adjust != null,
				"Player should have an ability_adjust.")
		var entity_data: EntityData = player.data as EntityData
		var base: AbilityScores = null
		if entity_data:
			base = entity_data.base_abilities
		_expect(base != null, "Player entity data should have base abilities.")
		if player.ability_adjust and base:
			# Expected values come from the authored data so retuning the
			# level does not break the test; what is verified is that the
			# adjustment is authored and actually applied.
			var adjust: Dictionary = _snapshot(player.ability_adjust)
			var authored_any: bool = false
			for code: StringName in AbilityScores.CODES:
				authored_any = authored_any or adjust[code] != 0
			_expect(authored_any,
					"Level 01 should author a player ability adjustment.")
			player._update_abilities()
			for code: StringName in AbilityScores.CODES:
				var cap: int = AbilityScores.HARD_MAX
				if entity_data.race and entity_data.race.ability_caps:
					var race_cap: int = entity_data.race.ability_caps.get_score(code)
					if race_cap > 0:
						cap = race_cap
				var expected: int = clampi(
						base.get_score(code) + int(adjust[code]), 1, cap)
				_expect(player.get_ability_score(code) == expected,
						"Player %s should be base %d + adjust %d clamped to %d "
						% [code, base.get_score(code), adjust[code], expected]
						+ "but was %d." % player.get_ability_score(code))
	level.free()


func _report_and_finish() -> void:
	if failures.is_empty():
		print("Ability scores tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _make_scores(values: Dictionary) -> AbilityScores:
	var scores: AbilityScores = AbilityScores.new()
	for code: Variant in values.keys():
		scores.set_score(code, int(values[code]))
	return scores


func _make_race(caps: AbilityScores) -> RaceData:
	var race: RaceData = RaceData.new()
	race.ability_caps = caps
	return race


func _make_entity_data(race: RaceData, base: AbilityScores) -> EntityData:
	var entity_data: EntityData = EntityData.new()
	entity_data.race = race
	entity_data.base_abilities = base
	return entity_data


func _make_entity(entity_data: EntityData, adjust: AbilityScores) -> Entity:
	var entity: Entity = Entity.new()
	entity.data = entity_data
	entity.ability_adjust = adjust
	return entity


func _snapshot(scores: AbilityScores) -> Dictionary:
	var result: Dictionary = {}
	for code: StringName in AbilityScores.CODES:
		result[code] = scores.get_score(code) if scores else 0
	return result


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
