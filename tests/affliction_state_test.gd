extends Node

## Affliction state tests: adding, duplicates, missing anatomy, immunity,
## signals, journal lines and clearing.

var failures: PackedStringArray = []
var _afflictions_changed_count: int = 0

var _blood: AnatomyData = null
var _head: AnatomyData = null
var _poison: ResistanceData = null
var _nits: AfflictionData = null
var _poisoning: AfflictionData = null


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_blood = load("res://resources/bodyparts/shared/blood.tres") as AnatomyData
	_head = load("res://resources/bodyparts/flesh/head.tres") as AnatomyData
	_poison = load("res://resources/resistances/poison.tres") as ResistanceData
	_nits = load("res://resources/afflictions/nits.tres") as AfflictionData
	_poisoning = load(
			"res://resources/afflictions/poisoning.tres") as AfflictionData
	_expect(_blood != null and _head != null and _poison != null
			and _nits != null and _poisoning != null,
			"Blood, head, poison and the authored afflictions should load.")
	if _blood and _head and _poison and _nits and _poisoning:
		_expect(_blood.id == &"blood" and _nits.id == &"nits"
				and _poisoning.id == &"poisoning",
				"Authored resources should carry the ids the tests rely on.")
		_test_add_and_remove()
		_test_missing_anatomy()
		_test_immunity()
		_test_identity_by_id()
		_test_journal_and_clear()
	_report_and_finish()


func _test_add_and_remove() -> void:
	var entity: Entity = _make_entity("Hero", false, [_blood], [])
	_afflictions_changed_count = 0
	_expect(entity.add_affliction(_nits) == Entity.AfflictResult.ADDED,
			"Adding nits to an entity with blood should succeed.")
	_expect(entity.has_affliction(_nits),
			"The entity should carry nits after adding it.")
	_expect(entity.get_afflictions().size() == 1
			and entity.get_afflictions()[0] == _nits,
			"get_afflictions should list the added affliction.")
	_expect(_afflictions_changed_count == 1,
			"Adding should emit afflictions_changed exactly once.")
	_expect(entity.add_affliction(_nits)
			== Entity.AfflictResult.ALREADY_AFFLICTED,
			"Adding nits twice should report ALREADY_AFFLICTED.")
	_expect(entity.afflictions.size() == 1,
			"A duplicate add should not carry the affliction twice.")
	_expect(_afflictions_changed_count == 1,
			"A duplicate add should not emit afflictions_changed.")

	var returned_afflictions: Array[AfflictionData] = entity.get_afflictions()
	returned_afflictions.clear()
	_expect(entity.afflictions.size() == 1,
			"get_afflictions should return a duplicate the caller may mutate.")

	_expect(entity.remove_affliction(_nits),
			"Removing a carried affliction should report success.")
	_expect(not entity.has_affliction(_nits),
			"The entity should no longer carry nits after removal.")
	_expect(_afflictions_changed_count == 2,
			"Removing should emit afflictions_changed exactly once more.")
	_expect(not entity.remove_affliction(_nits),
			"Removing an absent affliction should report failure.")
	_expect(_afflictions_changed_count == 2,
			"A failed removal should not emit afflictions_changed.")
	entity.free()


func _test_missing_anatomy() -> void:
	var demanding: AfflictionData = AfflictionData.new()
	demanding.id = &"demanding"
	demanding.requires = [_head, _blood]

	var bloodless: Entity = _make_entity("Statue", false, [], [])
	_expect(bloodless.get_missing_anatomy(_nits) == _blood,
			"A bloodless entity should miss blood for nits.")
	_expect(bloodless.get_missing_anatomy(demanding) == _head,
			"The first missing anatomy should follow requires order.")
	_afflictions_changed_count = 0
	_expect(bloodless.add_affliction(_nits)
			== Entity.AfflictResult.MISSING_ANATOMY,
			"Adding nits without blood should report MISSING_ANATOMY.")
	_expect(bloodless.afflictions.is_empty(),
			"A refused affliction should not be carried.")
	_expect(_afflictions_changed_count == 0,
			"A refused affliction should not emit afflictions_changed.")
	bloodless.free()

	var headless: Entity = _make_entity("Headless", false, [_blood], [])
	_expect(headless.get_missing_anatomy(demanding) == _head,
			"An entity with blood but no head should miss the head first.")
	_expect(headless.get_missing_anatomy(_nits) == null,
			"An entity with every requirement should miss nothing.")
	headless.free()

	var bodiless: Entity = Entity.new()
	_expect(bodiless.get_missing_anatomy(_nits) == _blood,
			"An entity with no body should miss every required anatomy.")
	bodiless.free()

	var undemanding: AfflictionData = AfflictionData.new()
	undemanding.id = &"undemanding"
	var plain: Entity = _make_entity("Plain", false, [], [])
	_expect(plain.get_missing_anatomy(undemanding) == null,
			"An affliction that requires nothing should miss nothing.")
	_expect(plain.add_affliction(undemanding) == Entity.AfflictResult.ADDED,
			"An affliction that requires nothing should be addable bodiless.")
	plain.free()


func _test_immunity() -> void:
	var poison_immunity: ResistanceEntry = _make_resistance_entry(_poison, 100)
	var immune: Entity = _make_entity("Golem", false, [_blood], [poison_immunity])
	_expect(immune.is_immune_to_affliction(_poisoning),
			"100% poison resistance should be immune to poisoning.")
	_expect(not immune.is_immune_to_affliction(_nits),
			"Poison immunity should not grant immunity to nits.")
	_afflictions_changed_count = 0
	_expect(immune.add_affliction(_poisoning) == Entity.AfflictResult.IMMUNE,
			"Adding poisoning to a poison-immune entity should report IMMUNE.")
	_expect(immune.afflictions.is_empty(),
			"An immune refusal should not be carried.")
	_expect(_afflictions_changed_count == 0,
			"An immune refusal should not emit afflictions_changed.")
	immune.free()

	var bloodless_immune: Entity = _make_entity(
			"Dry Golem", false, [], [poison_immunity])
	_expect(bloodless_immune.add_affliction(_poisoning)
			== Entity.AfflictResult.MISSING_ANATOMY,
			"Missing anatomy should be reported before immunity.")
	bloodless_immune.free()


func _test_identity_by_id() -> void:
	var nits_clone: AfflictionData = AfflictionData.new()
	nits_clone.id = &"nits"
	var entity: Entity = _make_entity("Hero", false, [_blood], [])
	_expect(entity.add_affliction(_nits) == Entity.AfflictResult.ADDED,
			"Adding nits should succeed before the identity checks.")
	_expect(entity.has_affliction(nits_clone),
			"has_affliction should match a different resource with the same id.")
	_afflictions_changed_count = 0
	_expect(entity.add_affliction(nits_clone)
			== Entity.AfflictResult.ALREADY_AFFLICTED,
			"A different resource with the same id should still be a duplicate.")
	_expect(_afflictions_changed_count == 0 and entity.afflictions.size() == 1,
			"A duplicate by id should change nothing and emit nothing.")
	_expect(entity.remove_affliction(nits_clone),
			"remove_affliction should match by id, not by reference.")
	_expect(entity.afflictions.is_empty(),
			"Removal by id should clear the carried affliction.")

	_expect(not entity.has_affliction(null),
			"A null affliction is never carried.")
	_expect(entity.get_missing_anatomy(null) == null,
			"A null affliction misses no anatomy.")
	_expect(not entity.is_immune_to_affliction(null),
			"A null affliction grants no immunity check.")
	_afflictions_changed_count = 0
	_expect(entity.add_affliction(null)
			== Entity.AfflictResult.ALREADY_AFFLICTED,
			"Adding null should change nothing.")
	_expect(not entity.remove_affliction(null),
			"Removing null should report failure.")
	_expect(_afflictions_changed_count == 0,
			"Null affliction calls should not emit afflictions_changed.")
	entity.free()


func _test_journal_and_clear() -> void:
	var hero: Entity = _make_entity("Hero", true, [_blood], [])
	Journal.clear()
	_expect(hero.add_affliction(_nits) == Entity.AfflictResult.ADDED,
			"Adding nits to the playable hero should succeed.")
	_expect(Journal.entries.has("Hero is afflicted with Nits."),
			"Adding an affliction to a playable entity should be journaled: %s"
			% str(Journal.entries))
	_expect(Journal.rich_entries.has(
			"Hero is afflicted with [color=#%s]Nits[/color]."
			% _nits.accent_color.to_html()),
			"The rich journal line should tint the affliction name.")

	Journal.clear()
	_expect(hero.remove_affliction(_nits),
			"Removing nits from the playable hero should succeed.")
	_expect(Journal.entries.has("Hero is no longer afflicted with Nits."),
			"Removing an affliction from a playable entity should be journaled: %s"
			% str(Journal.entries))

	var monster: Entity = _make_entity("Louse", false, [_blood], [])
	Journal.clear()
	_expect(monster.add_affliction(_nits) == Entity.AfflictResult.ADDED,
			"Adding nits to a non-playable entity should still succeed.")
	_expect(Journal.entries.is_empty(),
			"Adding an affliction to a non-playable entity should not journal.")
	Journal.affliction_added(monster, _nits)
	Journal.affliction_removed(monster, _nits)
	_expect(Journal.entries.is_empty(),
			"The journal helpers themselves should no-op for non-playable actors.")
	_expect(monster.remove_affliction(_nits),
			"Removing nits from a non-playable entity should still succeed.")
	_expect(Journal.entries.is_empty(),
			"Removing an affliction from a non-playable entity should not journal.")
	monster.free()

	hero.add_affliction(_nits)
	hero.add_affliction(_poisoning)
	Journal.clear()
	_afflictions_changed_count = 0
	hero.clear_afflictions()
	_expect(hero.afflictions.is_empty(),
			"Clearing should remove every carried affliction.")
	_expect(_afflictions_changed_count == 1,
			"Clearing should emit afflictions_changed exactly once.")
	_expect(Journal.entries.has("Hero is no longer afflicted with Nits.")
			and Journal.entries.has("Hero is no longer afflicted with Poisoning."),
			"Clearing should journal each removal: %s" % str(Journal.entries))

	_afflictions_changed_count = 0
	Journal.clear()
	hero.clear_afflictions()
	_expect(_afflictions_changed_count == 0 and Journal.entries.is_empty(),
			"Clearing an entity with no afflictions should do nothing.")
	hero.free()
	Journal.clear()


func _record_afflictions_changed() -> void:
	_afflictions_changed_count += 1


func _report_and_finish() -> void:
	if failures.is_empty():
		print("Affliction state tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _make_entity(entity_display_name: String, playable: bool,
		anatomy: Array[AnatomyData],
		resistance_entries: Array[ResistanceEntry]) -> Entity:
	var race: RaceData = RaceData.new()
	var body: BodyData = BodyData.new()
	body.anatomy = anatomy
	race.body = body
	var entity_data: EntityData = EntityData.new()
	entity_data.race = race
	entity_data.resistances = resistance_entries
	var entity: Entity = Entity.new()
	entity.data = entity_data
	entity.display_name = entity_display_name
	entity.is_playable = playable
	# Recompute resistances the way _ready would, without entering the tree.
	entity._update_properties()
	entity.afflictions_changed.connect(_record_afflictions_changed)
	return entity


func _make_resistance_entry(
		resistance_type: ResistanceData, percent: int) -> ResistanceEntry:
	var entry: ResistanceEntry = ResistanceEntry.new()
	entry.type = resistance_type
	entry.percent = percent
	return entry


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
