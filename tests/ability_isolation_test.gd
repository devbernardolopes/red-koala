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
	_expect(not entity_data.abilities.is_empty(),
			"Human EntityData should have base abilities.")
	var base_scores: Dictionary = _scores_of(entity_data.abilities)

	var strong_modifiers: Array[AbilityScoreData] = [
		_make_modifier(entity_data, &"STR", 4),
		_make_modifier(entity_data, &"DEX", -2),
	]
	var wise_modifiers: Array[AbilityScoreData] = [
		_make_modifier(entity_data, &"STR", -1),
		_make_modifier(entity_data, &"WIS", 3),
	]
	var strong_modifier_scores: Dictionary = _scores_of(strong_modifiers)
	var wise_modifier_scores: Dictionary = _scores_of(wise_modifiers)
	var strong_entity: Entity = _make_entity(entity_data, strong_modifiers)
	var wise_entity: Entity = _make_entity(entity_data, wise_modifiers)

	var expected_strong: Dictionary = base_scores.duplicate()
	expected_strong[&"STR"] = int(base_scores.get(&"STR", 0)) + 4
	expected_strong[&"DEX"] = int(base_scores.get(&"DEX", 0)) - 2
	var expected_wise: Dictionary = base_scores.duplicate()
	expected_wise[&"STR"] = int(base_scores.get(&"STR", 0)) - 1
	expected_wise[&"WIS"] = int(base_scores.get(&"WIS", 0)) + 3

	strong_entity._update_abilities()
	_expect(_scores_of(strong_entity.abilities) == expected_strong,
			"First entity should get base scores plus its own modifiers.")
	wise_entity._update_abilities()
	_expect(_scores_of(wise_entity.abilities) == expected_wise,
			"Second entity should not see the first entity's modifiers.")
	_expect(strong_entity.get_ability_score(&"STR")
			!= wise_entity.get_ability_score(&"STR"),
			"Entities sharing one EntityData should keep independent scores.")

	var copies_are_fresh: bool = (
			strong_entity.abilities.size() == entity_data.abilities.size()
			and wise_entity.abilities.size() == entity_data.abilities.size())
	var abilities_still_shared: bool = copies_are_fresh
	for index: int in range(mini(
			strong_entity.abilities.size(), entity_data.abilities.size())):
		copies_are_fresh = copies_are_fresh and (
				strong_entity.abilities[index] != entity_data.abilities[index]
				and wise_entity.abilities[index]
				!= entity_data.abilities[index]
				and wise_entity.abilities[index]
				!= strong_entity.abilities[index])
		abilities_still_shared = abilities_still_shared and (
				strong_entity.abilities[index].ability
				== entity_data.abilities[index].ability)
	_expect(copies_are_fresh,
			"Entity abilities should be fresh copies, not shared resources.")
	_expect(abilities_still_shared,
			"Copies should keep the same AbilityData as the base scores.")

	for _repeat: int in range(3):
		strong_entity._update_abilities()
		wise_entity._update_abilities()
	_expect(_scores_of(strong_entity.abilities) == expected_strong,
			"Repeated updates should give the first entity identical scores.")
	_expect(_scores_of(wise_entity.abilities) == expected_wise,
			"Repeated updates should give the second entity identical scores.")
	_expect(_scores_of(entity_data.abilities) == base_scores,
			"EntityData base scores should be unchanged after repeated updates.")
	_expect(_scores_of(strong_modifiers) == strong_modifier_scores
			and _scores_of(wise_modifiers) == wise_modifier_scores,
			"Modifier scores should be unchanged by updating abilities.")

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
		modifiers: Array[AbilityScoreData]) -> Entity:
	var entity: Entity = Entity.new()
	entity.data = entity_data
	entity.abilities_modifier = modifiers
	return entity


func _make_modifier(entity_data: EntityData, code: StringName,
		amount: int) -> AbilityScoreData:
	var modifier: AbilityScoreData = AbilityScoreData.new()
	modifier.ability = _ability_for(entity_data, code)
	modifier.score = amount
	return modifier


func _ability_for(entity_data: EntityData, code: StringName) -> AbilityData:
	for entry: AbilityScoreData in entity_data.abilities:
		if entry and entry.ability and entry.ability.code == code:
			return entry.ability
	var ability: AbilityData = AbilityData.new()
	ability.code = code
	return ability


func _scores_of(abilities: Array[AbilityScoreData]) -> Dictionary:
	var scores: Dictionary = {}
	for entry: AbilityScoreData in abilities:
		if entry and entry.ability:
			scores[entry.ability.code] = entry.score
	return scores


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
