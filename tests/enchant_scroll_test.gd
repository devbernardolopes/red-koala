extends Node

## Scroll of Enchantment: candidate collection (equipped stacks incl. a
## 100-arrow quiver, inventory stacks, reachable uncovered ground),
## dismiss/empty refusals, delta by mystic modifier, whole-stack commits,
## batch failure damage, and the universe panel flow updating boots.

class PanelTurnManager:
	extends TurnManager

	var acted_count: int = 0

	func on_player_action() -> void:
		acted_count += 1


var failures: PackedStringArray = []
var _signal_count: int = 0
var _signal_candidates: Array[Dictionary] = []

var _literacy_skill: SkillData = null
var _human_race: RaceData = null
var _boots_data: ArmorData = null
var _sword_data: WeaponData = null
var _arrow_data: WeaponData = null
var _potion_data: ItemData = null
var _levitation: PropertyData = null
var _enchantment_scroll_data: ScrollData = null
var _level: Level = null
var _board: Board = null
var _actions: EntityActions = null
var _created_entities: Array[Entity] = []
var _created_items: Array[Item] = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_literacy_skill = load(
			"res://resources/skills/literacy.tres") as SkillData
	_human_race = load("res://resources/races/human.tres") as RaceData
	_boots_data = load(
			"res://resources/items/armors/speed_boots.tres") as ArmorData
	_sword_data = load(
			"res://resources/items/weapons/long_sword.tres") as WeaponData
	_arrow_data = load(
			"res://resources/items/weapons/arrow.tres") as WeaponData
	_potion_data = load(
			"res://resources/items/potions/potion_of_recovery.tres") as ItemData
	_levitation = load(
			"res://resources/properties/levitation.tres") as PropertyData
	_enchantment_scroll_data = load(
			"res://resources/items/scrolls/scroll_of_enchantment.tres") as ScrollData
	_expect(_literacy_skill != null and _human_race != null
			and _boots_data != null and _sword_data != null
			and _arrow_data != null and _potion_data != null
			and _levitation != null and _enchantment_scroll_data != null,
			"Race, items, property and scroll data should load.")
	if not (_literacy_skill and _human_race and _boots_data and _sword_data
			and _arrow_data and _potion_data and _levitation
			and _enchantment_scroll_data):
		_report_and_finish()
		return
	_expect(_enchantment_scroll_data.behavior
			== ScrollData.Behavior.ENCHANTMENT
			and _sword_data.can_be_enchanted
			and _arrow_data.can_be_enchanted
			and _boots_data.can_be_enchanted
			and not _potion_data.can_be_enchanted
			and not _enchantment_scroll_data.can_be_enchanted,
			"Authored enchantment eligibility should match the categories.")
	Journal.speaker = null

	_level = Level.new()
	add_child(_level)
	_board = Board.new()
	_board.name = "Board"
	_level.add_child(_board)
	_level.board = _board
	_actions = EntityActions.new()
	add_child(_actions)
	_actions.scroll_target_requested.connect(_record_enchant_request)

	_test_candidates()
	_test_ground_absent_when_levitating_or_blocked()
	_test_scroll_outcomes_authored()
	_test_outcome_pick_and_get_outcome()
	_test_item_candidates_custom_filter()
	_test_pick_random_seeded()
	_test_dismiss_keeps_everything()
	_test_empty_candidates_refused()
	_test_uncursed_commit()
	_test_whole_stack_commit()
	_test_blessed_delta_seeded()
	_test_cursed_disenchant_clamps()
	_test_batch_failure_through_commit()
	await _test_panel_flow_boots()

	for item: Item in _created_items:
		if is_instance_valid(item):
			item.free()
	for entity: Entity in _created_entities:
		if is_instance_valid(entity):
			entity.free()
	_actions.free()
	_level.free()
	_report_and_finish()


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _report_and_finish() -> void:
	if failures.is_empty():
		print("Enchant scroll tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _record_enchant_request(_entity: Entity, _scroll_item: Item,
		candidates: Array[Dictionary]) -> void:
	_signal_count += 1
	_signal_candidates = candidates.duplicate()


func _test_candidates() -> void:
	var actor: Entity = _make_actor("Aria", Vector2i(0, 0))
	var sword: Item = _make_item(_sword_data)
	actor.inventory.append(sword)
	_equip(actor, sword)
	var quiver: AnatomyData = _find_part(&"quiver")
	var arrows: Array[Item] = []
	for _index: int in 100:
		var arrow: Item = _make_item(_arrow_data)
		arrows.append(arrow)
		actor.inventory.append(arrow)
	_equip(actor, arrows[0])
	if quiver:
		var slot_items: Array = actor.equipment.get(quiver, [])
		for arrow: Item in arrows:
			if arrow != arrows[0] and not slot_items.has(arrow):
				slot_items.append(arrow)
			arrow.is_equipped = true
		actor.equipment[quiver] = slot_items
	var inventory_swords: Array[Item] = []
	for _index: int in 3:
		var stack_sword: Item = _make_item(_sword_data)
		inventory_swords.append(stack_sword)
		actor.inventory.append(stack_sword)
	var potion: Item = _make_item(_potion_data)
	actor.inventory.append(potion)
	var scroll: Item = _make_item(_enchantment_scroll_data)
	actor.inventory.append(scroll)
	var ground_sword: Item = _make_item(_sword_data)
	_level.add_child(ground_sword)
	_board.place(ground_sword, Vector2i(0, 0))
	actor._update_properties()

	var candidates: Array[Dictionary] = Enchanting.collect_candidates(
			actor, _board)
	var equipped: Array[Dictionary] = _candidates_with_source(
			candidates, ItemCandidates.CandidateSource.EQUIPPED)
	var inventory: Array[Dictionary] = _candidates_with_source(
			candidates, ItemCandidates.CandidateSource.INVENTORY)
	var ground: Array[Dictionary] = _candidates_with_source(
			candidates, ItemCandidates.CandidateSource.GROUND)
	_expect(equipped.size() == 2,
			"Equipped sword and quiver stack should each be one candidate.")
	var quiver_entry: Dictionary = {}
	var sword_entry: Dictionary = {}
	for entry: Dictionary in equipped:
		var entry_items: Array = entry.get("items", [])
		if entry.get("slot") == quiver:
			quiver_entry = entry
		elif entry_items.has(sword):
			sword_entry = entry
	_expect(
			not sword_entry.is_empty()
			and (sword_entry.get("items", []) as Array).size() == 1,
			"The equipped sword should be its own candidate.")
	_expect(
			not quiver_entry.is_empty()
			and (quiver_entry.get("items", []) as Array).size() == 100,
			"100 quiver arrows should consolidate into one candidate.")
	_expect(
			inventory.size() == 1
			and (inventory[0].get("items", []) as Array).size() == 3,
			"Unequipped swords should consolidate into one candidate.")
	_expect(
			ground.size() == 1
			and (ground[0].get("items", []) as Array).has(ground_sword),
			"The ground sword should be a ground candidate.")
	var all_items: Array[Item] = []
	for entry: Dictionary in candidates:
		for entry_item: Variant in entry.get("items", []):
			all_items.append(entry_item)
	_expect(
			not all_items.has(potion) and not all_items.has(scroll),
			"Non-enchantable items and the scroll itself should be absent.")
	_expect(
			not candidates.is_empty()
			and int(candidates[0].get("source", -1))
					== ItemCandidates.CandidateSource.EQUIPPED
			and int(candidates[candidates.size() - 1].get("source", -1))
					== ItemCandidates.CandidateSource.GROUND,
			"Candidates should be ordered equipped, inventory, ground.")


func _test_ground_absent_when_levitating_or_blocked() -> void:
	var levitator: Entity = _make_actor("Aria", Vector2i(10, 0))
	levitator.add_property(_levitation)
	var levitating_sword: Item = _make_item(_sword_data)
	_level.add_child(levitating_sword)
	_board.place(levitating_sword, Vector2i(10, 0))
	_expect(
			_candidates_with_source(
					Enchanting.collect_candidates(levitator, _board),
					ItemCandidates.CandidateSource.GROUND).is_empty(),
			"A levitating reader should get no ground candidates.")

	var blocked: Entity = _make_actor("Aria", Vector2i(20, 0))
	var covered_sword: Item = _make_item(_sword_data)
	_level.add_child(covered_sword)
	_board.place(covered_sword, Vector2i(20, 0))
	var crate: Crate = Crate.new()
	crate.pushable = true
	crate.walkable = false
	_level.add_child(crate)
	_board.place(crate, Vector2i(20, 0))
	_expect(
			_candidates_with_source(
					Enchanting.collect_candidates(blocked, _board),
					ItemCandidates.CandidateSource.GROUND).is_empty(),
			"An item hidden under a block should not be a candidate.")


func _test_scroll_outcomes_authored() -> void:
	for modifier: Helper.MysticModifier in [
			Helper.MysticModifier.CURSED,
			Helper.MysticModifier.NONE,
			Helper.MysticModifier.BLESSED]:
		var outcome: ScrollOutcomeData = _enchantment_scroll_data.get_outcome(
				modifier, false)
		_expect(
				outcome != null
				and outcome.target_mode == ScrollOutcomeData.TargetMode.PANEL,
				"The authored %s Enchantment outcome should be PANEL."
				% modifier)
	var cursed: ScrollOutcomeData = _enchantment_scroll_data.get_outcome(
			Helper.MysticModifier.CURSED, false)
	var plain: ScrollOutcomeData = _enchantment_scroll_data.get_outcome(
			Helper.MysticModifier.NONE, false)
	var blessed: ScrollOutcomeData = _enchantment_scroll_data.get_outcome(
			Helper.MysticModifier.BLESSED, false)
	_expect(
			cursed != null and cursed.min_amount == -1
			and cursed.max_amount == -1
			and plain != null and plain.min_amount == 1
			and plain.max_amount == 1
			and blessed != null and blessed.min_amount == 1
			and blessed.max_amount == 3,
			"The authored amounts should be cursed -1, plain +1 and "
			+ "blessed 1..3.")
	_expect(
			_enchantment_scroll_data.confused_outcomes.is_empty()
			and _enchantment_scroll_data.get_outcome(
					Helper.MysticModifier.NONE, true) == null
			and ScrollOutcomeData.pick(
					_enchantment_scroll_data.outcomes,
					Helper.MysticModifier.CURSED) == cursed,
			"Confused outcomes stay empty, and pick matches get_outcome.")


func _test_outcome_pick_and_get_outcome() -> void:
	var cursed_outcome: ScrollOutcomeData = ScrollOutcomeData.new()
	cursed_outcome.mystic_modifier = Helper.MysticModifier.CURSED
	cursed_outcome.min_amount = -2
	cursed_outcome.max_amount = -2
	var duplicate_cursed: ScrollOutcomeData = ScrollOutcomeData.new()
	duplicate_cursed.mystic_modifier = Helper.MysticModifier.CURSED
	duplicate_cursed.min_amount = -9
	duplicate_cursed.max_amount = -9
	var plain_outcome: ScrollOutcomeData = ScrollOutcomeData.new()
	var outcomes: Array[ScrollOutcomeData] = []
	outcomes.append(null)
	outcomes.append(cursed_outcome)
	outcomes.append(plain_outcome)
	outcomes.append(duplicate_cursed)
	_expect(
			ScrollOutcomeData.pick(
					outcomes, Helper.MysticModifier.CURSED) == cursed_outcome,
			"pick should return the first exact match, skipping nulls.")
	_expect(
			ScrollOutcomeData.pick(
					outcomes, Helper.MysticModifier.BLESSED) == null,
			"pick should return null without an exact match (no NONE "
			+ "fallback).")
	_expect(
			ScrollOutcomeData.pick([], Helper.MysticModifier.NONE) == null,
			"pick over no outcomes should return null.")
	var scroll_data: ScrollData = ScrollData.new()
	scroll_data.outcomes = [plain_outcome]
	scroll_data.confused_outcomes = [cursed_outcome]
	_expect(
			scroll_data.get_outcome(Helper.MysticModifier.NONE, false)
					== plain_outcome
			and scroll_data.get_outcome(
					Helper.MysticModifier.CURSED, false) == null
			and scroll_data.get_outcome(
					Helper.MysticModifier.CURSED, true) == cursed_outcome,
			"get_outcome should select by modifier and confused flag.")


func _test_item_candidates_custom_filter() -> void:
	var actor: Entity = _make_actor("Aria", Vector2i(110, 0))
	var equipped_sword: Item = _make_item(_sword_data)
	actor.inventory.append(equipped_sword)
	_equip(actor, equipped_sword)
	var boots: Item = _make_item(_boots_data)
	actor.inventory.append(boots)
	var inventory_sword: Item = _make_item(_sword_data)
	actor.inventory.append(inventory_sword)
	var ground_sword: Item = _make_item(_sword_data)
	_level.add_child(ground_sword)
	_board.place(ground_sword, Vector2i(110, 0))
	actor._update_properties()
	var only_swords: Callable = func(item: Item) -> bool:
		return is_instance_valid(item) and item.data == _sword_data
	var candidates: Array[Dictionary] = ItemCandidates.collect(
			actor, _board, only_swords)
	var all_items: Array[Item] = []
	for entry: Dictionary in candidates:
		for entry_item: Variant in entry.get("items", []):
			all_items.append(entry_item)
	_expect(
			_candidates_with_source(
					candidates, ItemCandidates.CandidateSource.EQUIPPED).size()
					== 1
			and _candidates_with_source(
					candidates, ItemCandidates.CandidateSource.INVENTORY).size()
					== 1
			and _candidates_with_source(
					candidates, ItemCandidates.CandidateSource.GROUND).size()
					== 1
			and all_items.has(equipped_sword)
			and all_items.has(inventory_sword)
			and all_items.has(ground_sword)
			and not all_items.has(boots),
			"A sword-only filter should keep equipped, inventory and ground "
			+ "swords and drop the boots.")
	var no_ground: Array[Dictionary] = ItemCandidates.collect(
			actor, _board, only_swords, false)
	_expect(
			_candidates_with_source(
					no_ground, ItemCandidates.CandidateSource.GROUND).is_empty()
			and not no_ground.is_empty(),
			"include_ground false should drop ground candidates only.")


func _test_pick_random_seeded() -> void:
	var entries: Array[Dictionary] = [
		{"tag": 0},
		{"tag": 1},
		{"tag": 2},
	]
	var reference: RandomNumberGenerator = RandomNumberGenerator.new()
	reference.seed = 42
	var expected_index: int = reference.randi_range(0, entries.size() - 1)
	var roller: RandomNumberGenerator = RandomNumberGenerator.new()
	roller.seed = 42
	var picked: Dictionary = ItemCandidates.pick_random(entries, roller)
	_expect(
			int(picked.get("tag", -1)) == expected_index,
			"pick_random should draw the seeded entry index %d (got %s)."
			% [expected_index, str(picked)])
	_expect(
			ItemCandidates.pick_random([], roller).is_empty(),
			"pick_random over no candidates should return an empty entry.")


func _test_dismiss_keeps_everything() -> void:
	var actor: Entity = _make_actor("Aria", Vector2i(30, 0))
	var sword: Item = _make_item(_sword_data)
	actor.inventory.append(sword)
	var scroll: Item = _make_item(_enchantment_scroll_data)
	actor.inventory.append(scroll)
	_signal_count = 0
	_signal_candidates.clear()
	_begin_action(actor)
	Journal.clear()
	_expect(not _actions.read(actor, scroll),
			"A calm Enchantment read should pause for selection.")
	_expect(
			_signal_count == 1 and not _signal_candidates.is_empty(),
			"The selection request should carry the candidates.")
	# Dismissing means simply never committing: no scroll use after this.
	_expect(
			not _actions.has_acted() and actor.inventory.has(scroll)
			and sword.enchantment_level == 0
			and actor.get_skill_level(_literacy_skill)
					== SkillProgression.min_value()
			and Journal.entries.is_empty()
			and not scroll.mystic_known,
			"A dismissed selection should keep scroll, turn, XP and levels, "
			+ "and neither announce nor reveal.")


func _test_empty_candidates_refused() -> void:
	var actor: Entity = _make_actor("Aria", Vector2i(40, 0))
	var potion: Item = _make_item(_potion_data)
	actor.inventory.append(potion)
	var scroll: Item = _make_item(_enchantment_scroll_data)
	actor.inventory.append(scroll)
	_signal_count = 0
	_begin_action(actor)
	Journal.clear()
	_expect(not _actions.read(actor, scroll),
			"An Enchantment read with no candidates should refuse.")
	_expect(
			_signal_count == 0 and actor.inventory.has(scroll)
			and not _actions.has_acted()
			and Journal.entries.has("Aria has nothing to enchant."),
			"It should journal, keep the scroll and spend no turn.")


func _test_uncursed_commit() -> void:
	var actor: Entity = _make_actor("Aria", Vector2i(50, 0))
	var sword: Item = _make_item(_sword_data)
	actor.inventory.append(sword)
	var scroll: Item = _make_item(_enchantment_scroll_data)
	actor.inventory.append(scroll)
	_begin_action(actor)
	Journal.clear()
	_expect(_actions.apply_scroll_to_items(actor, scroll, [sword]),
			"An uncursed commit should succeed.")
	_expect(
			sword.enchantment_level == 1 and not actor.inventory.has(scroll)
			and _actions.has_acted()
			and actor.get_skill_level(_literacy_skill)
					== SkillProgression.min_value() + 1,
			"Uncursed should give exactly +1, consume the scroll, spend "
			+ "one action and exercise Literacy.")
	_expect(
			Journal.entries.size() == 2
			and Journal.entries[0].contains("read the Scroll of Enchantment")
			and Journal.entries[1].contains("enchants"),
			"The commit should journal the read line, then exactly one "
			+ "enchantment entry.")


func _test_whole_stack_commit() -> void:
	var actor: Entity = _make_actor("Aria", Vector2i(60, 0))
	var swords: Array[Item] = []
	for _index: int in 3:
		var sword: Item = _make_item(_sword_data)
		swords.append(sword)
		actor.inventory.append(sword)
	var scroll: Item = _make_item(_enchantment_scroll_data)
	actor.inventory.append(scroll)
	_begin_action(actor)
	Journal.clear()
	_expect(_actions.apply_scroll_to_items(actor, scroll, swords),
			"A whole-stack commit should succeed.")
	var all_one: bool = true
	for sword: Item in swords:
		all_one = all_one and sword.enchantment_level == 1
	_expect(
			all_one and Journal.entries.size() == 2
			and Journal.entries[1].contains("x 3"),
			"Every stack member should change under one Journal entry "
			+ "after the read line.")


func _test_blessed_delta_seeded() -> void:
	var actor: Entity = _make_actor("Aria", Vector2i(70, 0))
	var sword: Item = _make_item(
			_sword_data, 0, Helper.MysticModifier.BLESSED)
	actor.inventory.append(sword)
	var scroll: Item = _make_item(
			_enchantment_scroll_data, 0, Helper.MysticModifier.BLESSED)
	actor.inventory.append(scroll)
	var outcome: ScrollOutcomeData = _enchantment_scroll_data.get_outcome(
			Helper.MysticModifier.BLESSED, false)
	_expect(
			outcome != null
			and outcome.target_mode == ScrollOutcomeData.TargetMode.PANEL,
			"The authored blessed outcome should be a PANEL outcome.")
	var reference: RandomNumberGenerator = RandomNumberGenerator.new()
	reference.seed = 777
	var expected_delta: int = outcome.min_amount if outcome else 1
	if outcome and outcome.max_amount > outcome.min_amount:
		expected_delta = reference.randi_range(
				outcome.min_amount, outcome.max_amount)
	_actions._rng.seed = 777
	_begin_action(actor)
	Journal.clear()
	_expect(_actions.apply_scroll_to_items(actor, scroll, [sword]),
			"A blessed commit should succeed.")
	_expect(
			sword.enchantment_level == expected_delta,
			"Blessed should apply the seeded 1..3 delta (%d, got %d)."
			% [expected_delta, sword.enchantment_level])
	_expect(
			Journal.entries.size() == 2
			and Journal.entries[0].contains(
					"read the blessed Scroll of Enchantment")
			and Journal.entries[1].contains("enchants")
			and scroll.mystic_known,
			"The blessed read line should reveal its modifier before the "
			+ "enchantment result.")


func _test_cursed_disenchant_clamps() -> void:
	var actor: Entity = _make_actor("Aria", Vector2i(80, 0))
	var sword: Item = _make_item(
			_sword_data, 0, Helper.MysticModifier.CURSED)
	actor.inventory.append(sword)
	var scroll: Item = _make_item(
			_enchantment_scroll_data, 0, Helper.MysticModifier.CURSED)
	actor.inventory.append(scroll)
	_begin_action(actor)
	Journal.clear()
	_expect(_actions.apply_scroll_to_items(actor, scroll, [sword]),
			"A cursed commit should still resolve as a read.")
	_expect(
			sword.enchantment_level == 0 and not actor.inventory.has(scroll)
			and _actions.has_acted()
			and Journal.entries.size() == 2
			and Journal.entries[0].contains(
					"read the cursed Scroll of Enchantment")
			and Journal.entries[1].contains("Nothing happens")
			and scroll.mystic_known,
			"Cursed disenchant at 0 should clamp, consume, reveal the "
			+ "cursed modifier on the read line and journal nothing "
			+ "changing after it.")


func _test_batch_failure_through_commit() -> void:
	var actor: Entity = _make_actor("Aria", Vector2i(90, 0))
	var arrow: Item = _make_item(_arrow_data, _arrow_data.max_enchantment)
	actor.inventory.append(arrow)
	var scroll: Item = _make_item(_enchantment_scroll_data)
	actor.inventory.append(scroll)
	var chosen_seed: int = 0
	var expected_damage: int = 0
	for seed_value: int in range(1, 1000):
		var reference: RandomNumberGenerator = RandomNumberGenerator.new()
		reference.seed = seed_value
		if reference.randf() >= Enchanting.failure_chance(
				arrow, _arrow_data.max_enchantment + 1):
			continue
		var sim_damage: int = 0
		for _die: int in _arrow_data.max_enchantment:
			sim_damage += reference.randi_range(1, Enchanting.EXPLOSION_SIDES)
		chosen_seed = seed_value
		expected_damage = sim_damage
		break
	_expect(chosen_seed != 0, "A failing seed for the batch should exist.")
	_actions._rng.seed = chosen_seed
	_begin_action(actor)
	Journal.clear()
	_expect(_actions.apply_scroll_to_items(actor, scroll, [arrow]),
			"A failing commit should still resolve as a read.")
	_expect(
			not actor.inventory.has(arrow)
			and not actor.inventory.has(scroll)
			and actor.hit_points == 500 - expected_damage
			and _actions.has_acted()
			and Journal.entries.size() == 2
			and Journal.entries[0].contains("read the Scroll of Enchantment"),
			"The failed arrow and scroll should be consumed, damage "
			+ "summed once, and exactly one enchantment entry written "
			+ "after the read line.")


func _test_panel_flow_boots() -> void:
	var hud_scene: PackedScene = load("res://scenes/hud/hud.tscn")
	var hud: Hud = hud_scene.instantiate() as Hud
	add_child(hud)
	await get_tree().process_frame
	var universe: Universe = Universe.new()
	var turn_manager: PanelTurnManager = PanelTurnManager.new()
	var actor: Entity = _make_actor("Aria", Vector2i(100, 0))
	var boots: Item = _make_item(_boots_data, 0)
	actor.inventory.append(boots)
	_equip(actor, boots)
	var scroll: Item = _make_item(_enchantment_scroll_data)
	actor.inventory.append(scroll)
	universe.hud = hud
	universe.active_level = _level
	universe.current_player_entity = actor
	universe.turn_manager = turn_manager
	turn_manager.actions = _actions
	turn_manager.state = TurnManager.State.PLAYER
	turn_manager.current_actor = actor
	_actions.universe = universe
	_actions.scroll_target_requested.disconnect(_record_enchant_request)
	_actions.scroll_target_requested.connect(
			universe._on_scroll_target_requested)
	hud.choice_activated.connect(universe._on_choice_activated)

	var speed_before: float = actor.total_speed
	var ac_before: int = Combat.armor_class(actor)
	_begin_action(actor)
	Journal.clear()
	_expect(not _actions.read(actor, scroll),
			"A calm Enchantment read should open the panel, not spend yet.")
	_expect(
			hud.has_confirmation()
			and universe._confirmation_kind
					== Universe.ConfirmationKind.SCROLL_TARGET
			and universe._confirmation_payload.get("scroll") == scroll,
			"The panel should open with a pending {entity, scroll} record.")
	var boots_meta: Variant = null
	var saw_cancel: bool = false
	var pending_candidates: Array = universe._confirmation_payload.get(
			"candidates", [])
	for row: Dictionary in hud.action_panel.get_rows():
		if row.get("meta") == &"cancel":
			saw_cancel = true
			continue
		var meta: Variant = row.get("meta")
		if meta is StringName and String(meta).begins_with("scroll_target_"):
			var meta_index: int = String(meta).trim_prefix("scroll_target_").to_int()
			if meta_index >= pending_candidates.size():
				continue
			var candidate_items: Array = (
					(pending_candidates[meta_index] as Dictionary).get(
							"items", []))
			if candidate_items.has(boots):
				boots_meta = meta
				_expect(
						String(row.get("text", "")).contains("Foot")
						and row.get("subtitle") == boots.get_panel_name()
						and bool(row.get("swap_label_styles", false)),
						"The boots row should be an equipped slot row with "
						+ "the swapped styles.")
	_expect(boots_meta != null and saw_cancel,
			"The panel should list the boots candidate and a Cancel row.")
	_expect(universe._confirmation_payload.get("entity") == actor,
			"The pending record should name the reader.")

	# Dismissing clears the pending record and changes nothing.
	universe._dismiss_confirmation()
	_expect(
			not hud.has_confirmation()
			and universe._confirmation_payload.is_empty()
			and actor.inventory.has(scroll)
			and boots.enchantment_level == 0
			and not _actions.has_acted()
			and actor.get_skill_level(_literacy_skill)
					== SkillProgression.min_value(),
			"Dismissing the panel should clear the record and keep all.")

	# Reopen and pick the boots through the choice signal.
	_begin_action(actor)
	Journal.clear()
	turn_manager.acted_count = 0
	_expect(not _actions.read(actor, scroll),
			"Re-reading should reopen the panel in the same turn setup.")
	_expect(hud.has_confirmation(),
			"The panel should reopen with pending state.")
	hud.choice_activated.emit(boots_meta)
	_expect(
			boots.enchantment_level == 1
			and not actor.inventory.has(scroll)
			and turn_manager.acted_count == 1
			and not hud.has_confirmation()
			and universe._confirmation_payload.is_empty(),
			"Picking the boots should enchant +1, consume once, resolve "
			+ "one player action and clear the panel.")
	_expect(
			is_equal_approx(
					actor.total_speed,
					speed_before + _boots_data.speed_per_enchantment),
			"Speed should rise by one boots step right after the pick.")
	_expect(
			Combat.armor_class(actor) == ac_before + 1,
			"Armor class should rise by one right after the pick.")
	_expect(
			Journal.entries.size() == 2
			and Journal.entries[0].contains("read the Scroll of Enchantment")
			and Journal.entries[1].contains("enchants"),
			"The picked commit should journal the read line, then exactly "
			+ "one enchantment line.")
	universe.free()
	turn_manager.free()
	hud.free()


func _candidates_with_source(
		candidates: Array[Dictionary],
		source: ItemCandidates.CandidateSource) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for entry: Dictionary in candidates:
		if int(entry.get("source", -1)) == source:
			result.append(entry)
	return result


func _make_actor(actor_display_name: String, origin: Vector2i) -> Entity:
	var entity_data: EntityData = EntityData.new()
	entity_data.race = _human_race
	var actor: Entity = Entity.new()
	actor.data = entity_data
	actor.display_name = actor_display_name
	actor.is_playable = true
	actor.walkable = false
	_level.add_child(actor)
	# _ready recomputes pools from abilities, so set the test pool after it.
	actor.max_hit_points = 500
	actor.hit_points = 500
	actor.skills[_literacy_skill] = SkillProgression.min_value()
	_board.place(actor, origin)
	_created_entities.append(actor)
	return actor


func _make_item(item_data: ItemData, level: int = 0,
		modifier: Helper.MysticModifier = Helper.MysticModifier.NONE) -> Item:
	var item: Item = Item.new()
	item.data = item_data
	item.mystic_modifier = modifier
	item.enchantment_level = level
	_created_items.append(item)
	return item


func _equip(entity: Entity, item: Item) -> void:
	for part: AnatomyData in item.get_item_data().equipped_on:
		var slot_items: Array = entity.equipment.get(part, [])
		if not slot_items.has(item):
			slot_items.append(item)
		entity.equipment[part] = slot_items
	item.is_equipped = true
	entity._update_properties()


func _find_part(part_id: StringName) -> AnatomyData:
	var body: BodyData = _human_race.body
	if not body:
		return null
	for part: AnatomyData in body.anatomy:
		if part and part.id == part_id:
			return part
	return null


func _begin_action(actor: Entity) -> void:
	_actions.begin_turn(actor)
	_actions.board = _board


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
