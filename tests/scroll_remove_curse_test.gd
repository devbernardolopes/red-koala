extends Node

## Scroll of Remove Curse: authored outcomes, per-outcome candidate filters,
## the confused surprise curse, calm panel results (curse/uncurse/bless with
## reveal), whole-stack application, the equipped cursed lock, dismissal and
## empty refusals. Expectations derive from the authored .tres.

var failures: PackedStringArray = []

var _literacy_skill: SkillData = null
var _human_race: RaceData = null
var _sword_data: WeaponData = null
var _short_sword_data: WeaponData = null
var _boots_data: ArmorData = null
var _gold_data: ItemData = null
var _confusion: PropertyData = null
var _remove_curse_data: ScrollData = null
var _level: Level = null
var _board: Board = null
var _actions: EntityActions = null
var _created_entities: Array[Entity] = []
var _created_items: Array[Item] = []
var _signal_count: int = 0
var _signal_candidates: Array[Dictionary] = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_literacy_skill = load(
			"res://resources/skills/literacy.tres") as SkillData
	_human_race = load("res://resources/races/human.tres") as RaceData
	_sword_data = load(
			"res://resources/items/weapons/long_sword.tres") as WeaponData
	_short_sword_data = load(
			"res://resources/items/weapons/short_sword.tres") as WeaponData
	_boots_data = load(
			"res://resources/items/armors/speed_boots.tres") as ArmorData
	_gold_data = load(
			"res://resources/items/currencies/gold_piece.tres") as ItemData
	_confusion = load(
			"res://resources/properties/confusion.tres") as PropertyData
	_remove_curse_data = load(
			"res://resources/items/scrolls/scroll_of_remove_curse.tres"
			) as ScrollData
	_expect(_literacy_skill != null and _human_race != null
			and _sword_data != null and _short_sword_data != null
			and _boots_data != null and _gold_data != null
			and _confusion != null and _remove_curse_data != null,
			"Skills, race, items, property and scroll should load.")
	if not (_literacy_skill and _human_race and _sword_data
			and _short_sword_data and _boots_data and _gold_data
			and _confusion and _remove_curse_data):
		_report_and_finish()
		return
	_expect(_remove_curse_data.behavior
			== ScrollData.Behavior.REMOVE_CURSE,
			"The authored scroll should carry the REMOVE_CURSE behaviour.")
	_expect(not _gold_data.can_have_mystic_modifier,
			"Gold pieces should never carry a mystic modifier.")
	Journal.speaker = null

	_level = Level.new()
	add_child(_level)
	_board = Board.new()
	_board.name = "Board"
	_level.add_child(_board)
	_level.board = _board
	_actions = EntityActions.new()
	add_child(_actions)
	_actions.scroll_target_requested.connect(_record_target_request)

	_test_authored_outcomes()
	_test_candidate_filters()
	_test_confused_curse_seeded()
	_test_confused_no_candidates()
	_test_calm_cursed_and_blessed_results()
	_test_calm_uncursed_stack()
	_test_dismissal_and_empty_refusal()
	await _test_equipped_lock_and_unlock()
	_test_nonplayable_paths()

	for item: Item in _created_items:
		if is_instance_valid(item):
			item.free()
	for entity: Entity in _created_entities:
		if is_instance_valid(entity):
			entity.free()
	_actions.free()
	_level.free()
	Journal.speaker = null
	_report_and_finish()


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _report_and_finish() -> void:
	if failures.is_empty():
		print("Scroll remove curse tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _record_target_request(_entity: Entity, _scroll_item: Item,
		candidates: Array[Dictionary]) -> void:
	_signal_count += 1
	_signal_candidates = candidates.duplicate()


func _test_authored_outcomes() -> void:
	var calm_cases: Array = [
		[Helper.MysticModifier.CURSED, Helper.MysticModifier.CURSED],
		[Helper.MysticModifier.NONE, Helper.MysticModifier.NONE],
		[Helper.MysticModifier.BLESSED, Helper.MysticModifier.BLESSED],
	]
	for case_values: Array in calm_cases:
		var outcome: ScrollOutcomeData = _remove_curse_data.get_outcome(
				case_values[0], false)
		_expect(
				outcome != null
				and outcome.target_mode == ScrollOutcomeData.TargetMode.PANEL
				and outcome.result_modifier == case_values[1],
				"Calm outcome for %s should PANEL-apply %s."
				% [case_values[0], case_values[1]])
	for modifier: Helper.MysticModifier in [
			Helper.MysticModifier.CURSED,
			Helper.MysticModifier.NONE,
			Helper.MysticModifier.BLESSED]:
		var outcome: ScrollOutcomeData = _remove_curse_data.get_outcome(
				modifier, true)
		_expect(
				outcome != null
				and outcome.target_mode == ScrollOutcomeData.TargetMode.RANDOM
				and outcome.result_modifier == Helper.MysticModifier.CURSED,
				"Confused outcome for %s should RANDOM-apply CURSED."
				% modifier)


func _test_candidate_filters() -> void:
	var actor: Entity = _make_actor("Aria", Vector2i(0, 0), true)
	var plain_sword: Item = _make_item(
			_sword_data, Helper.MysticModifier.NONE, false, actor)
	var blessed_sword: Item = _make_item(
			_sword_data, Helper.MysticModifier.BLESSED, false, actor)
	var known_cursed: Item = _make_item(
			_sword_data, Helper.MysticModifier.CURSED, true, actor)
	var unknown_cursed: Item = _make_item(
			_short_sword_data, Helper.MysticModifier.CURSED, false, actor)
	var gold: Item = _make_item(
			_gold_data, Helper.MysticModifier.CURSED, true, actor)
	var scroll: Item = _make_scroll(Helper.MysticModifier.CURSED, actor)

	var curse_items: Array[Item] = _collect_items(actor, ScrollReading
			.modifier_candidate_filter(Helper.MysticModifier.CURSED, scroll))
	_expect(
			curse_items.has(plain_sword) and curse_items.has(blessed_sword)
			and not curse_items.has(known_cursed)
			and not curse_items.has(unknown_cursed)
			and not curse_items.has(gold)
			and not curse_items.has(scroll),
			"CURSED targets should offer non-cursed modifiable items only, "
			+ "never the scroll or gold.")
	var bless_items: Array[Item] = _collect_items(actor, ScrollReading
			.modifier_candidate_filter(Helper.MysticModifier.BLESSED, scroll))
	_expect(
			bless_items.has(plain_sword) and bless_items.has(known_cursed)
			and bless_items.has(unknown_cursed)
			and not bless_items.has(blessed_sword)
			and not bless_items.has(gold)
			and not bless_items.has(scroll),
			"BLESSED targets should offer non-blessed modifiable items.")
	var uncurse_items: Array[Item] = _collect_items(actor, ScrollReading
			.modifier_candidate_filter(Helper.MysticModifier.NONE, scroll))
	_expect(
			uncurse_items.has(known_cursed)
			and not uncurse_items.has(unknown_cursed)
			and not uncurse_items.has(plain_sword)
			and not uncurse_items.has(gold),
			"NONE targets should offer known cursed items only: unknown "
			+ "cursed and even known-cursed gold stay hidden.")
	_expect(
			not ScrollReading.is_uncurse_candidate(gold, scroll)
			and not ScrollReading.is_curse_candidate(scroll, scroll)
			and ScrollReading.is_curse_candidate(plain_sword, scroll),
			"Predicates should exclude gold and the scroll itself.")


func _test_confused_curse_seeded() -> void:
	var actor: Entity = _make_actor("Aria", Vector2i(20, 0), true)
	actor.add_property(_confusion)
	var gold: Item = _make_item(
			_gold_data, Helper.MysticModifier.NONE, false, actor)
	var sword: Item = _make_item(
			_sword_data, Helper.MysticModifier.NONE, false, actor)
	var boots: Item = _make_item(
			_boots_data, Helper.MysticModifier.NONE, false, actor)
	var outcome: ScrollOutcomeData = _remove_curse_data.get_outcome(
			Helper.MysticModifier.NONE, true)
	_expect(
			outcome != null
			and outcome.result_modifier == Helper.MysticModifier.CURSED,
			"The confused outcome should curse its target.")
	var eligible: Array[Item] = [sword, boots]
	var reference: RandomNumberGenerator = RandomNumberGenerator.new()
	reference.seed = 4242
	var expected_index: int = reference.randi_range(0, eligible.size() - 1)
	var expected_item: Item = eligible[expected_index]
	var other_item: Item = eligible[1 - expected_index]
	var scroll: Item = _make_scroll(Helper.MysticModifier.NONE, actor)
	_actions._rng.seed = 4242
	_begin_action(actor)
	Journal.clear()
	_expect(_actions.read(actor, scroll),
			"A confused Remove Curse read should resolve.")
	_expect(
			expected_item.mystic_modifier == Helper.MysticModifier.CURSED
			and not expected_item.mystic_known,
			("The seeded pick (entry %d) should become cursed and stay "
			+ "unknown.") % expected_index)
	_expect(
			other_item.mystic_modifier == Helper.MysticModifier.NONE
			and gold.mystic_modifier == Helper.MysticModifier.NONE
			and _actions.has_acted() and not actor.inventory.has(scroll)
			and actor.get_skill_level(_literacy_skill)
					== SkillProgression.min_value() + 1,
			"Only the pick should change; the scroll is consumed for one "
			+ "action with Literacy XP.")
	_expect(
			Journal.entries.size() == 2
			and Journal.entries[0].contains(
					"read the Scroll of Remove Curse")
			and Journal.entries[1]
					== "A malevolent aura washes over the area.",
			"The generic aura line should follow the read line (got %s)."
			% str(Journal.entries))
	var names_item: bool = false
	for item: Item in [sword, boots, gold]:
		if Journal.entries[1].contains(item.get_display_name()):
			names_item = true
	_expect(not names_item,
			"The aura line must not name any affected item.")


func _test_confused_no_candidates() -> void:
	var actor: Entity = _make_actor("Aria", Vector2i(30, 0), true)
	actor.add_property(_confusion)
	var gold: Item = _make_item(
			_gold_data, Helper.MysticModifier.NONE, false, actor)
	var scroll: Item = _make_scroll(Helper.MysticModifier.NONE, actor)
	_begin_action(actor)
	Journal.clear()
	_expect(_actions.read(actor, scroll),
			"A confused read with no candidates should still resolve.")
	_expect(
			_actions.has_acted() and not actor.inventory.has(scroll)
			and gold.mystic_modifier == Helper.MysticModifier.NONE
			and Journal.entries.size() == 2
			and Journal.entries[0].contains(
					"read the Scroll of Remove Curse")
			and Journal.entries[1] == "Nothing happened.",
			"It should consume the scroll, spend the turn and journal "
			+ "nothing happening (got %s)." % str(Journal.entries))


func _test_calm_cursed_and_blessed_results() -> void:
	var cursed_actor: Entity = _make_actor("Aria", Vector2i(40, 0), true)
	var cursed_sword: Item = _make_item(
			_sword_data, Helper.MysticModifier.NONE, false, cursed_actor)
	var cursed_name: String = cursed_sword.get_display_name()
	var cursed_scroll: Item = _make_scroll(
			Helper.MysticModifier.CURSED, cursed_actor)
	_begin_action(cursed_actor)
	Journal.clear()
	_expect(_actions.apply_scroll_to_items(
			cursed_actor, cursed_scroll, [cursed_sword]),
			"A calm cursed commit should succeed.")
	_expect(
			cursed_sword.mystic_modifier == Helper.MysticModifier.CURSED
			and cursed_sword.mystic_known
			and Journal.entries.size() == 2
			and Journal.entries[0].contains(
					"read the cursed Scroll of Remove Curse")
			and Journal.entries[1] == "Aria cursed the %s." % cursed_name
			and _actions.has_acted()
			and cursed_actor.get_skill_level(_literacy_skill)
					== SkillProgression.min_value() + 1,
			"The sword should end known-cursed after the read line "
			+ "(got %s)." % str(Journal.entries))

	var blessed_actor: Entity = _make_actor("Aria", Vector2i(50, 0), true)
	var blessed_sword: Item = _make_item(
			_sword_data, Helper.MysticModifier.NONE, false, blessed_actor)
	var blessed_name: String = blessed_sword.get_display_name()
	var blessed_scroll: Item = _make_scroll(
			Helper.MysticModifier.BLESSED, blessed_actor)
	_begin_action(blessed_actor)
	Journal.clear()
	_expect(_actions.apply_scroll_to_items(
			blessed_actor, blessed_scroll, [blessed_sword]),
			"A calm blessed commit should succeed.")
	_expect(
			blessed_sword.mystic_modifier == Helper.MysticModifier.BLESSED
			and blessed_sword.mystic_known
			and Journal.entries.size() == 2
			and Journal.entries[0].contains(
					"read the blessed Scroll of Remove Curse")
			and Journal.entries[1] == "Aria blessed the %s." % blessed_name,
			"The sword should end known-blessed after the read line "
			+ "(got %s)." % str(Journal.entries))


func _test_calm_uncursed_stack() -> void:
	var actor: Entity = _make_actor("Aria", Vector2i(60, 0), true)
	var swords: Array[Item] = []
	for _index: int in 3:
		swords.append(_make_item(
				_sword_data, Helper.MysticModifier.CURSED, true, actor))
	var sword_name: String = swords[0].get_display_name()
	var scroll: Item = _make_scroll(Helper.MysticModifier.NONE, actor)
	_signal_count = 0
	_signal_candidates.clear()
	_begin_action(actor)
	Journal.clear()
	_expect(not _actions.read(actor, scroll),
			"A calm uncursed read should pause for selection.")
	var stack_items: Array[Item] = []
	for entry: Dictionary in _signal_candidates:
		for entry_item: Variant in entry.get("items", []):
			if entry_item is Item:
				stack_items.append(entry_item)
	_expect(
			_signal_count == 1 and stack_items.size() == 3
			and Journal.entries.is_empty(),
			"The known cursed stack should be one whole-stack candidate.")
	_begin_action(actor)
	Journal.clear()
	_expect(_actions.apply_scroll_to_items(actor, scroll, stack_items),
			"Selecting the stack should commit the read.")
	var all_uncursed: bool = true
	for sword: Item in swords:
		all_uncursed = (all_uncursed
				and sword.mystic_modifier == Helper.MysticModifier.NONE
				and sword.mystic_known)
	_expect(
			all_uncursed
			and Journal.entries.size() == 2
			and Journal.entries[1] == "Aria uncursed the %s." % sword_name,
			"Every stack member should become known-uncursed under one "
			+ "result line (got %s)." % str(Journal.entries))


func _test_dismissal_and_empty_refusal() -> void:
	var actor: Entity = _make_actor("Aria", Vector2i(70, 0), true)
	var known_cursed: Item = _make_item(
			_sword_data, Helper.MysticModifier.CURSED, true, actor)
	var unknown_cursed: Item = _make_item(
			_short_sword_data, Helper.MysticModifier.CURSED, false, actor)
	var scroll: Item = _make_scroll(Helper.MysticModifier.NONE, actor)
	_signal_count = 0
	_signal_candidates.clear()
	_begin_action(actor)
	Journal.clear()
	_expect(not _actions.read(actor, scroll),
			"A calm uncursed read should pause for selection.")
	_expect(
			_signal_count == 1
			and _signal_items().has(known_cursed)
			and not _signal_items().has(unknown_cursed),
			"Only the known cursed sword should be offered.")
	_expect(
			not _actions.has_acted() and actor.inventory.has(scroll)
			and Journal.entries.is_empty()
			and not scroll.mystic_known
			and known_cursed.mystic_modifier
					== Helper.MysticModifier.CURSED
			and actor.get_skill_level(_literacy_skill)
					== SkillProgression.min_value(),
			"Dismissing should keep scroll, turn, XP, knowledge and the "
			+ "sword cursed.")

	var empty_actor: Entity = _make_actor("Aria", Vector2i(80, 0), true)
	var hidden_cursed: Item = _make_item(
			_sword_data, Helper.MysticModifier.CURSED, false, empty_actor)
	var empty_scroll: Item = _make_scroll(
			Helper.MysticModifier.NONE, empty_actor)
	_signal_count = 0
	_begin_action(empty_actor)
	Journal.clear()
	_expect(not _actions.read(empty_actor, empty_scroll),
			"An uncursed read with only an unknown cursed sword should "
			+ "refuse.")
	_expect(
			_signal_count == 0 and empty_actor.inventory.has(empty_scroll)
			and not _actions.has_acted()
			and not empty_scroll.mystic_known
			and hidden_cursed.mystic_modifier
					== Helper.MysticModifier.CURSED
			and Journal.entries.size() == 1
			and Journal.entries[0].contains("has nothing to target"),
			"The empty refusal should journal and keep everything.")


func _test_equipped_lock_and_unlock() -> void:
	var actor: Entity = _make_actor("Aria", Vector2i(90, 0), true)
	var sword: Item = _make_item(
			_sword_data, Helper.MysticModifier.NONE, false, actor)
	await get_tree().process_frame
	_expect(actor.equip(sword) == Entity.EquipResult.EQUIPPED,
			"The fixture sword should equip normally.")
	var curse_scroll: Item = _make_scroll(
			Helper.MysticModifier.CURSED, actor)
	_begin_action(actor)
	Journal.clear()
	_expect(_actions.apply_scroll_to_items(actor, curse_scroll, [sword]),
			"Cursing the equipped sword should commit.")
	_expect(
			sword.mystic_modifier == Helper.MysticModifier.CURSED
			and sword.is_equipped,
			"The equipped sword should now be cursed.")
	_expect(
			actor.equip(sword) == Entity.EquipResult.REFUSED_CURSED
			and sword.is_equipped,
			"A newly cursed equipped item should lock immediately.")
	var cleanse_scroll: Item = _make_scroll(
			Helper.MysticModifier.NONE, actor)
	_begin_action(actor)
	Journal.clear()
	_expect(_actions.apply_scroll_to_items(actor, cleanse_scroll, [sword]),
			"Uncursing the equipped sword should commit.")
	_expect(
			sword.mystic_modifier == Helper.MysticModifier.NONE
			and actor.equip(sword) == Entity.EquipResult.UNEQUIPPED
			and not sword.is_equipped,
			"An uncursed equipped item should be removable again.")


func _test_nonplayable_paths() -> void:
	var actor: Entity = _make_actor("Bryn", Vector2i(100, 0), false)
	actor.add_property(_confusion)
	var sword: Item = _make_item(
			_sword_data, Helper.MysticModifier.NONE, false, actor)
	var scroll: Item = _make_scroll(Helper.MysticModifier.NONE, actor)
	_begin_action(actor)
	Journal.clear()
	_expect(_actions.read(actor, scroll),
			"A non-playable confused read should work.")
	_expect(
			sword.mystic_modifier == Helper.MysticModifier.CURSED
			and not sword.mystic_known
			and Journal.entries.size() == 2
			and Journal.entries[1]
					== "A malevolent aura washes over the area.",
			"It should curse unknown, with only the generic aura line.")

	var panel_actor: Entity = _make_actor("Bryn", Vector2i(110, 0), false)
	var cursed_sword: Item = _make_item(
			_sword_data, Helper.MysticModifier.CURSED, true, panel_actor)
	var panel_scroll: Item = _make_scroll(
			Helper.MysticModifier.NONE, panel_actor)
	_signal_count = 0
	_begin_action(panel_actor)
	Journal.clear()
	_expect(not _actions.read(panel_actor, panel_scroll),
			"A non-playable calm PANEL read should be refused.")
	_expect(
			_signal_count == 0 and panel_actor.inventory.has(panel_scroll)
			and cursed_sword.mystic_modifier
					== Helper.MysticModifier.CURSED
			and not _actions.has_acted(),
			"The PANEL refusal should keep scroll, sword and turn.")


func _signal_items() -> Array[Item]:
	var items: Array[Item] = []
	for entry: Dictionary in _signal_candidates:
		for entry_item: Variant in entry.get("items", []):
			if entry_item is Item:
				items.append(entry_item)
	return items


func _collect_items(actor: Entity, filter: Callable) -> Array[Item]:
	var items: Array[Item] = []
	for entry: Dictionary in ItemCandidates.collect(actor, _board, filter):
		for entry_item: Variant in entry.get("items", []):
			if entry_item is Item:
				items.append(entry_item)
	return items


func _make_actor(actor_display_name: String, origin: Vector2i,
		playable: bool) -> Entity:
	var entity_data: EntityData = EntityData.new()
	entity_data.race = _human_race
	var actor: Entity = Entity.new()
	actor.data = entity_data
	actor.display_name = actor_display_name
	actor.is_playable = playable
	actor.walkable = false
	_level.add_child(actor)
	# _ready recomputes pools from abilities, so set the test pool after it.
	actor.max_hit_points = 50
	actor.hit_points = 30
	actor.skills[_literacy_skill] = SkillProgression.min_value()
	_board.place(actor, origin)
	_created_entities.append(actor)
	return actor


func _make_item(item_data: ItemData, modifier: Helper.MysticModifier,
		known: bool, owner: Entity) -> Item:
	var item: Item = Item.new()
	item.data = item_data
	item.mystic_modifier = modifier
	item.mystic_known = known
	if owner:
		owner.inventory.append(item)
	_created_items.append(item)
	return item


func _make_scroll(modifier: Helper.MysticModifier, owner: Entity) -> Item:
	var item: Item = Item.new()
	item.data = _remove_curse_data
	item.mystic_modifier = modifier
	owner.inventory.append(item)
	_created_items.append(item)
	return item


func _begin_action(actor: Entity) -> void:
	_actions.begin_turn(actor)
	_actions.board = _board


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
