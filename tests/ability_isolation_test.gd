extends Node

var failures: PackedStringArray = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	var entity_data: EntityData = load(
			"res://resources/entities/humans/human.tres") as EntityData
	_expect(entity_data != null, "Human EntityData should load.")
	if not entity_data:
		_report_and_finish()
		return
	_expect(entity_data.base_abilities != null,
			"Human EntityData should have base abilities.")
	var base_scores: Dictionary = _snapshot(entity_data.base_abilities)
	var caps_scores: Dictionary = _snapshot(entity_data.race.ability_caps)

	var strong_adjust: AbilityScores = AbilityScores.new()
	strong_adjust.set_score(&"STR", 4)
	strong_adjust.set_score(&"DEX", -2)
	var wise_adjust: AbilityScores = AbilityScores.new()
	wise_adjust.set_score(&"STR", -1)
	wise_adjust.set_score(&"WIS", 3)
	var strong_adjust_scores: Dictionary = _snapshot(strong_adjust)
	var wise_adjust_scores: Dictionary = _snapshot(wise_adjust)
	var strong_entity: Entity = _make_entity(entity_data, strong_adjust)
	var wise_entity: Entity = _make_entity(entity_data, wise_adjust)

	var expected_strong: Dictionary = _expected_scores(
			base_scores, strong_adjust_scores, caps_scores)
	var expected_wise: Dictionary = _expected_scores(
			base_scores, wise_adjust_scores, caps_scores)

	strong_entity._update_abilities()
	_expect(strong_entity.abilities == expected_strong,
			"First entity should get base scores plus its own adjustment.")
	wise_entity._update_abilities()
	_expect(wise_entity.abilities == expected_wise,
			"Second entity should not see the first entity's adjustment.")
	_expect(strong_entity.get_ability_score(&"STR")
			!= wise_entity.get_ability_score(&"STR"),
			"Entities sharing one EntityData should keep independent scores.")

	for _repeat: int in range(3):
		strong_entity._update_abilities()
		wise_entity._update_abilities()
	_expect(strong_entity.abilities == expected_strong,
			"Repeated updates should give the first entity identical scores.")
	_expect(wise_entity.abilities == expected_wise,
			"Repeated updates should give the second entity identical scores.")
	_expect(_snapshot(entity_data.base_abilities) == base_scores,
			"EntityData base scores should be unchanged after repeated updates.")
	_expect(_snapshot(entity_data.race.ability_caps) == caps_scores,
			"Race caps should be unchanged after repeated updates.")
	_expect(_snapshot(strong_adjust) == strong_adjust_scores
			and _snapshot(wise_adjust) == wise_adjust_scores,
			"Adjustments should be unchanged by updating abilities.")

	strong_entity.free()
	wise_entity.free()
	_report_and_finish()


func _report_and_finish() -> void:
	if failures.is_empty():
		print("Ability isolation tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _make_entity(entity_data: EntityData,
		adjust: AbilityScores) -> Entity:
	var entity: Entity = Entity.new()
	entity.data = entity_data
	entity.ability_adjust = adjust
	return entity


func _snapshot(scores: AbilityScores) -> Dictionary:
	var result: Dictionary = {}
	for code: StringName in AbilityScores.CODES:
		result[code] = scores.get_score(code) if scores else 0
	return result


func _expected_scores(base_scores: Dictionary, adjust_scores: Dictionary,
		caps_scores: Dictionary) -> Dictionary:
	var expected: Dictionary = {}
	for code: StringName in AbilityScores.CODES:
		var cap: int = int(caps_scores.get(code, 0))
		if cap <= 0:
			cap = AbilityScores.HARD_MAX
		expected[code] = clampi(
				int(base_scores.get(code, 0)) + int(adjust_scores.get(code, 0)),
				1, cap)
	return expected


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
