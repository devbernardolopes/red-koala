extends Node

## Scroll of Charging: authored outcomes, the wand charge API, confused mana
## restoration, cursed random charging, the uncursed/blessed panel flow,
## refusals and ground reach. Amounts derive from the authored .tres.

var failures: PackedStringArray = []

var _literacy_skill: SkillData = null
var _human_race: RaceData = null
var _healing_wand_data: WandData = null
var _teleport_wand_data: WandData = null
var _confusion: PropertyData = null
var _levitation: PropertyData = null
var _charging_data: ScrollData = null
var _level: Level = null
var _board: Board = null
var _actions: EntityActions = null
var _created_entities: Array[Entity] = []
var _created_items: Array[Item] = []
var _signal_count: int = 0
var _signal_candidates: Array[Dictionary] = []
var _charges_changed_count: int = 0


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_literacy_skill = load(
			"res://resources/skills/literacy.tres") as SkillData
	_human_race = load("res://resources/races/human.tres") as RaceData
	_healing_wand_data = load(
			"res://resources/items/wands/wand_of_healing.tres") as WandData
	_teleport_wand_data = load(
			"res://resources/items/wands/wand_of_teleportation.tres"
			) as WandData
	_confusion = load(
			"res://resources/properties/confusion.tres") as PropertyData
	_levitation = load(
			"res://resources/properties/levitation.tres") as PropertyData
	_charging_data = load(
			"res://resources/items/scrolls/scroll_of_charging.tres"
			) as ScrollData
	_expect(_literacy_skill != null and _human_race != null
			and _healing_wand_data != null and _teleport_wand_data != null
			and _confusion != null and _levitation != null
			and _charging_data != null,
			"Skills, race, wands, properties and scroll should load.")
	if not (_literacy_skill and _human_race and _healing_wand_data
			and _teleport_wand_data and _confusion and _levitation
			and _charging_data):
		_report_and_finish()
		return
	_expect(_charging_data.behavior == ScrollData.Behavior.CHARGING,
			"The authored scroll should carry the CHARGING behaviour.")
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
	_test_wand_charge_api()
	_test_confused_mana_per_modifier()
	_test_confused_mana_at_full()
	_test_cursed_random_target_seeded()
	_test_uncursed_panel_flow()
	_test_blessed_fills_to_max()
	_test_no_candidates_refusal()
	_test_ground_reachable_vs_levitating()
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
		print("Scroll charging tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _record_target_request(_entity: Entity, _scroll_item: Item,
		candidates: Array[Dictionary]) -> void:
	_signal_count += 1
	_signal_candidates = candidates.duplicate()


func _record_charges_changed() -> void:
	_charges_changed_count += 1


func _test_authored_outcomes() -> void:
	var cases: Array = [
		[Helper.MysticModifier.CURSED, false,
				ScrollOutcomeData.TargetMode.RANDOM, 1, 2, false],
		[Helper.MysticModifier.NONE, false,
				ScrollOutcomeData.TargetMode.PANEL, 1, 3, false],
		[Helper.MysticModifier.BLESSED, false,
				ScrollOutcomeData.TargetMode.PANEL, 1, 1, true],
		[Helper.MysticModifier.CURSED, true,
				ScrollOutcomeData.TargetMode.NONE, 1, 4, false],
		[Helper.MysticModifier.NONE, true,
				ScrollOutcomeData.TargetMode.NONE, 2, 6, false],
		[Helper.MysticModifier.BLESSED, true,
				ScrollOutcomeData.TargetMode.NONE, 4, 8, false],
	]
	for case_values: Array in cases:
		var modifier: Helper.MysticModifier = case_values[0]
		var confused: bool = case_values[1]
		var outcome: ScrollOutcomeData = _charging_data.get_outcome(
				modifier, confused)
		_expect(
				outcome != null
				and outcome.target_mode == case_values[2]
				and outcome.min_amount == case_values[3]
				and outcome.max_amount == case_values[4]
				and outcome.fill_to_max == case_values[5],
				("Authored outcome for %s (confused=%s) should match the "
				+ "Charging table.") % [modifier, confused])


func _test_wand_charge_api() -> void:
	var plain: Item = Item.new()
	_created_items.append(plain)
	_expect(
			not plain.is_chargeable() and plain.get_charges() == 0
			and plain.get_max_charges() == 0 and plain.add_charges(3) == 0,
			"A plain item should not be chargeable.")
	var max_charges: int = _healing_wand_data.max_charges
	var wand: Wand = _make_wand(_healing_wand_data, max_charges - 1, null)
	_charges_changed_count = 0
	wand.charges_changed.connect(_record_charges_changed)
	_expect(
			wand.is_chargeable()
			and wand.get_max_charges() == max_charges,
			"A wand should be chargeable up to its WandData maximum.")
	_expect(
			wand.add_charges(5) == 1 and wand.get_charges() == max_charges
			and _charges_changed_count == 1,
			"Adding past the maximum should clamp and report the actual add.")
	_expect(
			not wand.has_been_used
			and wand.get_panel_name() == wand.get_display_name(),
			"Charging should not mark the wand used or show its count.")
	_expect(
			wand.add_charges(1) == 0 and _charges_changed_count == 1,
			"Adding to a full wand should add nothing and emit nothing.")
	wand.charges_changed.disconnect(_record_charges_changed)


func _test_confused_mana_per_modifier() -> void:
	var modifiers: Array[Helper.MysticModifier] = [
		Helper.MysticModifier.CURSED,
		Helper.MysticModifier.NONE,
		Helper.MysticModifier.BLESSED,
	]
	for index: int in modifiers.size():
		var modifier: Helper.MysticModifier = modifiers[index]
		var outcome: ScrollOutcomeData = _charging_data.get_outcome(
				modifier, true)
		_expect(outcome != null,
				"A confused outcome should exist for modifier %s." % modifier)
		if not outcome:
			continue
		var actor: Entity = _make_actor(
				"Aria", Vector2i(10 + index * 10, 0), true)
		actor.add_property(_confusion)
		actor.max_mana_points = 20
		actor.mana_points = 5
		var scroll: Item = _make_scroll(modifier, actor)
		var reference: RandomNumberGenerator = RandomNumberGenerator.new()
		reference.seed = 500 + index
		var expected_roll: int = reference.randi_range(
				outcome.min_amount, outcome.max_amount)
		_actions._rng.seed = 500 + index
		_begin_action(actor)
		Journal.clear()
		_expect(_actions.read(actor, scroll),
				"A confused %s Charging read should resolve." % modifier)
		_expect(
				_actions.has_acted() and not actor.inventory.has(scroll)
				and actor.mana_points == 5 + expected_roll,
				"It should consume, spend one action and restore the "
				+ "rolled %d mana." % expected_roll)
		_expect(
				Journal.entries.size() == 2
				and Journal.entries[0].contains("read the")
				and Journal.entries[1]
						== "Aria restored %d mana points." % expected_roll
				and actor.get_skill_level(_literacy_skill)
						== SkillProgression.min_value() + 1,
				"The read line should precede the restored-mana line "
				+ "(got %s)." % str(Journal.entries))


func _test_confused_mana_at_full() -> void:
	var actor: Entity = _make_actor("Aria", Vector2i(40, 0), true)
	actor.add_property(_confusion)
	actor.max_mana_points = 20
	actor.mana_points = 20
	var scroll: Item = _make_scroll(Helper.MysticModifier.NONE, actor)
	_actions._rng.seed = 1234
	_begin_action(actor)
	Journal.clear()
	_expect(_actions.read(actor, scroll),
			"A confused Charging read at full mana should still resolve.")
	_expect(
			_actions.has_acted() and not actor.inventory.has(scroll)
			and actor.mana_points == 20
			and Journal.entries.size() == 2
			and Journal.entries[1].contains("restored no mana"),
			"Restoring zero should still consume, spend the turn and say "
			+ "so (got %s)." % str(Journal.entries))


func _test_cursed_random_target_seeded() -> void:
	var actor: Entity = _make_actor("Aria", Vector2i(50, 0), true)
	var full_wand: Wand = _make_wand(
			_healing_wand_data, _healing_wand_data.max_charges, actor)
	var wand_a: Wand = _make_wand(_healing_wand_data, 1, actor)
	var wand_b: Wand = _make_wand(_teleport_wand_data, 1, actor)
	var wand_c: Wand = _make_wand(_healing_wand_data, 2, actor)
	var outcome: ScrollOutcomeData = _charging_data.get_outcome(
			Helper.MysticModifier.CURSED, false)
	_expect(
			outcome != null
			and outcome.target_mode == ScrollOutcomeData.TargetMode.RANDOM,
			"The cursed calm outcome should be RANDOM.")
	if not outcome:
		return
	var eligible: Array[Wand] = [wand_a, wand_b, wand_c]
	var reference: RandomNumberGenerator = RandomNumberGenerator.new()
	reference.seed = 777
	var expected_index: int = reference.randi_range(0, eligible.size() - 1)
	var expected_amount: int = reference.randi_range(
			outcome.min_amount, outcome.max_amount)
	var expected_wand: Wand = eligible[expected_index]
	var expected_before: int = expected_wand.get_charges()
	var scroll: Item = _make_scroll(Helper.MysticModifier.CURSED, actor)
	reference.seed = 777
	_actions._rng.seed = 777
	_begin_action(actor)
	Journal.clear()
	_expect(_actions.read(actor, scroll),
			"A cursed calm Charging read should charge a random wand.")
	_expect(
			expected_wand.get_charges() == expected_before + expected_amount
			and not expected_wand.has_been_used,
			("The seeded pick (entry %d) should gain the rolled %d charges "
			+ "without being marked used.")
			% [expected_index, expected_amount])
	_expect(
			full_wand.get_charges() == _healing_wand_data.max_charges
			and wand_a.get_charges()
					== (1 if expected_wand != wand_a
							else expected_wand.get_charges())
			and wand_b.get_charges()
					== (1 if expected_wand != wand_b
							else expected_wand.get_charges())
			and wand_c.get_charges()
					== (2 if expected_wand != wand_c
							else expected_wand.get_charges()),
			"Only the picked wand should change; the full wand is excluded.")
	_expect(
			Journal.entries.size() == 2
			and Journal.entries[0].contains("read the cursed")
			and Journal.entries[1].contains(expected_wand.get_display_name())
			and Journal.entries[1].contains("by %d" % expected_amount)
			and _actions.has_acted() and not actor.inventory.has(scroll),
			"The read line should precede exactly one charged line "
			+ "(got %s)." % str(Journal.entries))


func _test_uncursed_panel_flow() -> void:
	var actor: Entity = _make_actor("Aria", Vector2i(60, 0), true)
	var wand: Wand = _make_wand(_healing_wand_data, 2, actor)
	var scroll: Item = _make_scroll(Helper.MysticModifier.NONE, actor)
	_signal_count = 0
	_signal_candidates.clear()
	_begin_action(actor)
	Journal.clear()
	_expect(not _actions.read(actor, scroll),
			"A calm uncursed Charging read should pause for selection.")
	_expect(
			_signal_count == 1 and _candidates_include_wand(wand),
			"The request should carry the wand as a candidate.")
	_expect(
			not _actions.has_acted() and actor.inventory.has(scroll)
			and Journal.entries.is_empty()
			and not scroll.mystic_known
			and actor.get_skill_level(_literacy_skill)
					== SkillProgression.min_value()
			and wand.get_charges() == 2,
			"Dismissing should keep scroll, turn, XP, knowledge and "
			+ "charges.")
	var outcome: ScrollOutcomeData = _charging_data.get_outcome(
			Helper.MysticModifier.NONE, false)
	_expect(outcome != null, "The uncursed calm outcome should exist.")
	if not outcome:
		return
	var reference: RandomNumberGenerator = RandomNumberGenerator.new()
	reference.seed = 999
	var expected_amount: int = reference.randi_range(
			outcome.min_amount, outcome.max_amount)
	reference.seed = 999
	_actions._rng.seed = 999
	_begin_action(actor)
	Journal.clear()
	_expect(_actions.apply_scroll_to_items(actor, scroll, [wand]),
			"Selecting the wand should commit the read.")
	_expect(
			wand.get_charges() == 2 + expected_amount
			and not wand.has_been_used
			and not actor.inventory.has(scroll)
			and _actions.has_acted()
			and actor.get_skill_level(_literacy_skill)
					== SkillProgression.min_value() + 1,
			("The wand should gain the rolled %d charges, unused, as the "
			+ "scroll is consumed for one action.") % expected_amount)
	_expect(
			Journal.entries.size() == 2
			and Journal.entries[0].contains("read the Scroll of Charging")
			and Journal.entries[1].contains("charged")
			and Journal.entries[1].contains("by %d" % expected_amount),
			"The read line should precede exactly one charged line "
			+ "(got %s)." % str(Journal.entries))


func _test_blessed_fills_to_max() -> void:
	var actor: Entity = _make_actor("Aria", Vector2i(70, 0), true)
	var wand: Wand = _make_wand(_teleport_wand_data, 1, actor)
	var scroll: Item = _make_scroll(Helper.MysticModifier.BLESSED, actor)
	_begin_action(actor)
	Journal.clear()
	_expect(_actions.apply_scroll_to_items(actor, scroll, [wand]),
			"A blessed commit should succeed.")
	var added: int = _teleport_wand_data.max_charges - 1
	_expect(
			wand.get_charges() == _teleport_wand_data.max_charges
			and not wand.has_been_used
			and Journal.entries.size() == 2
			and Journal.entries[0].contains(
					"read the blessed Scroll of Charging")
			and Journal.entries[1].contains("by %d" % added),
			"Blessed should fill the wand to its maximum (got %s)."
			% str(Journal.entries))


func _test_no_candidates_refusal() -> void:
	var actor: Entity = _make_actor("Aria", Vector2i(80, 0), true)
	_make_wand(_healing_wand_data, _healing_wand_data.max_charges, actor)
	var scroll: Item = _make_scroll(Helper.MysticModifier.NONE, actor)
	_signal_count = 0
	_begin_action(actor)
	Journal.clear()
	_expect(not _actions.read(actor, scroll),
			"A calm Charging read with only a full wand should refuse.")
	_expect(
			_signal_count == 0 and actor.inventory.has(scroll)
			and not _actions.has_acted()
			and not scroll.mystic_known
			and actor.get_skill_level(_literacy_skill)
					== SkillProgression.min_value()
			and Journal.entries.size() == 1
			and Journal.entries[0].contains("has nothing to charge"),
			"It should journal nothing-to-charge and keep scroll, turn, "
			+ "XP and knowledge.")

	var cursed_actor: Entity = _make_actor("Bryn", Vector2i(90, 0), true)
	var cursed_scroll: Item = _make_scroll(
			Helper.MysticModifier.CURSED, cursed_actor)
	_begin_action(cursed_actor)
	Journal.clear()
	_expect(
			not _actions.read(cursed_actor, cursed_scroll)
			and cursed_actor.inventory.has(cursed_scroll)
			and not _actions.has_acted()
			and Journal.entries.size() == 1
			and Journal.entries[0].contains("has nothing to charge"),
			"A cursed RANDOM read with no wands should refuse the same way.")


func _test_ground_reachable_vs_levitating() -> void:
	var actor: Entity = _make_actor("Aria", Vector2i(100, 0), true)
	var ground_wand: Wand = _make_ground_wand(
			_healing_wand_data, 1, Vector2i(100, 0))
	var scroll: Item = _make_scroll(Helper.MysticModifier.NONE, actor)
	_signal_count = 0
	_signal_candidates.clear()
	_begin_action(actor)
	Journal.clear()
	_expect(not _actions.read(actor, scroll),
			"A reachable ground wand should open the panel.")
	_expect(
			_signal_count == 1 and _candidates_include_wand(ground_wand),
			"The ground wand should be a candidate when reachable.")

	var levitator: Entity = _make_actor("Bryn", Vector2i(110, 0), true)
	levitator.add_property(_levitation)
	_expect(levitator.is_levitating and not levitator.can_reach_ground(),
			"The levitating fixture should hover without ground reach.")
	var covered_wand: Wand = _make_ground_wand(
			_healing_wand_data, 1, Vector2i(110, 0))
	var lev_scroll: Item = _make_scroll(
			Helper.MysticModifier.NONE, levitator)
	_signal_count = 0
	_begin_action(levitator)
	Journal.clear()
	_expect(not _actions.read(levitator, lev_scroll),
			"A levitating reader should get no ground candidates.")
	_expect(
			_signal_count == 0 and levitator.inventory.has(lev_scroll)
			and not _actions.has_acted()
			and Journal.entries.size() == 1
			and Journal.entries[0].contains("has nothing to charge"),
			"The levitating refusal should journal and keep everything.")
	_expect(not covered_wand.has_been_used,
			"The covered wand should be untouched.")


func _test_nonplayable_paths() -> void:
	var actor: Entity = _make_actor("Bryn", Vector2i(120, 0), false)
	var wand: Wand = _make_wand(_healing_wand_data, 1, actor)
	var outcome: ScrollOutcomeData = _charging_data.get_outcome(
			Helper.MysticModifier.CURSED, false)
	_expect(outcome != null, "The cursed calm outcome should exist.")
	var scroll: Item = _make_scroll(Helper.MysticModifier.CURSED, actor)
	_begin_action(actor)
	Journal.clear()
	_expect(_actions.read(actor, scroll),
			"A non-playable cursed RANDOM read should work.")
	_expect(
			outcome != null
			and wand.get_charges() >= 1 + outcome.min_amount
			and wand.get_charges() <= 1 + outcome.max_amount
			and not scroll.mystic_known
			and Journal.entries.size() == 2
			and Journal.entries[0].contains("read the Scroll of Charging")
			and not Journal.entries[0].contains("cursed"),
			"It should charge within the authored range, journal without "
			+ "the modifier word and reveal nothing (got %s)."
			% str(Journal.entries))

	var panel_actor: Entity = _make_actor("Bryn", Vector2i(130, 0), false)
	var panel_wand: Wand = _make_wand(_healing_wand_data, 1, panel_actor)
	var panel_scroll: Item = _make_scroll(
			Helper.MysticModifier.NONE, panel_actor)
	_signal_count = 0
	_begin_action(panel_actor)
	Journal.clear()
	_expect(not _actions.read(panel_actor, panel_scroll),
			"A non-playable calm PANEL read should be refused.")
	_expect(
			_signal_count == 0 and panel_actor.inventory.has(panel_scroll)
			and panel_wand.get_charges() == 1
			and not _actions.has_acted(),
			"The PANEL refusal should keep scroll, charges and turn.")


func _candidates_include_wand(wand: Wand) -> bool:
	for entry: Dictionary in _signal_candidates:
		for entry_item: Variant in entry.get("items", []):
			if entry_item == wand:
				return true
	return false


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


func _make_wand(wand_data: WandData, charges: int,
		owner: Entity) -> Wand:
	var wand: Wand = Wand.new()
	wand.data = wand_data
	wand.charges = charges
	if owner:
		owner.inventory.append(wand)
	_created_items.append(wand)
	return wand


func _make_ground_wand(wand_data: WandData, charges: int,
		origin: Vector2i) -> Wand:
	var wand: Wand = Wand.new()
	wand.data = wand_data
	wand.charges = charges
	_level.add_child(wand)
	_board.place(wand, origin)
	_created_items.append(wand)
	return wand


func _make_scroll(modifier: Helper.MysticModifier, owner: Entity) -> Item:
	var item: Item = Item.new()
	item.data = _charging_data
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
