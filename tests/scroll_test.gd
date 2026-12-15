extends Node

var failures: PackedStringArray = []

var _literacy_skill: SkillData = null
var _blindness: PropertyData = null
var _board: Board = null
var _actions: EntityActions = null
var _actor: Entity = null


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_literacy_skill = load("res://resources/skills/literacy.tres") as SkillData
	_blindness = load("res://resources/properties/blindness.tres") as PropertyData
	var human_body: BodyData = load(
			"res://resources/bodies/human_flesh.tres") as BodyData
	_expect(_literacy_skill != null and _blindness != null
			and human_body != null,
			"Literacy skill, blindness property and human body should load.")
	if not _literacy_skill or not _blindness or not human_body:
		_report_and_finish()
		return

	_board = Board.new()
	_actions = EntityActions.new()
	add_child(_board)
	add_child(_actions)

	_actor = Entity.new()
	_actor.display_name = "Aria"
	# Reading needs a seeing body part; the authored human body has eyes.
	var actor_data: EntityData = EntityData.new()
	actor_data.body = human_body
	_actor.data = actor_data
	_actor.max_hit_points = 50
	_actor.hit_points = 30
	_actor.skills[_literacy_skill] = SkillProgression.min_value()
	_board.register(_actor)

	_test_healing_scroll()
	_test_modifier_selection()
	_test_no_fallback_scroll()
	_test_blind_reader()
	_test_illiterate_reader()
	_test_effectless_scroll()
	_test_direction_scroll_stub()
	_test_authored_scroll()

	_actor.free()
	_actions.free()
	_board.free()
	_report_and_finish()


func _test_healing_scroll() -> void:
	var scroll_item: Item = _make_scroll_item(
			[_make_effect(MagicEffectData.Kind.HEALING,
					Helper.MysticModifier.NONE, 2, 1)],
			Helper.MysticModifier.NONE)
	_actor.inventory.append(scroll_item)
	var literacy_before: int = _actor.get_skill_level(_literacy_skill)
	_begin_action()
	Journal.clear()
	_expect(_actions.read(_actor, scroll_item),
			"A literate reader should read a healing scroll.")
	_expect(_actions.has_acted(),
			"Reading a healing scroll should spend the turn.")
	_expect(_actor.hit_points == 32,
			"A healing scroll should heal for its roll (30 + 2).")
	_expect(not _actor.inventory.has(scroll_item),
			"A read healing scroll should be consumed.")
	_expect(_actor.get_skill_level(_literacy_skill) == literacy_before + 1,
			"Reading a scroll should exercise Literacy.")
	_expect(Journal.entries.has("Aria read Scroll of Healing."),
			"Reading should journal the scroll by name.")
	_expect(Journal.entries.has("Aria healed 2 hit points with Scroll of Healing."),
			"Healing should journal the amount and scroll.")
	_expect(
			Journal.entries.find("Aria read the Scroll of Healing.") >= 0
			and Journal.entries.find("Aria read the Scroll of Healing.")
					< Journal.entries.find(
							"Aria healed 2 hit points with Scroll of Healing."),
			"The read announcement should precede the healing result.")


func _test_modifier_selection() -> void:
	var effects: Array[MysticEffectData] = [
		_make_effect(MagicEffectData.Kind.HEALING,
				Helper.MysticModifier.CURSED, 1, 1),
		_make_effect(MagicEffectData.Kind.HEALING,
				Helper.MysticModifier.NONE, 2, 1),
		_make_effect(MagicEffectData.Kind.HEALING,
				Helper.MysticModifier.BLESSED, 3, 1),
	]
	var cases: Array = [
		[Helper.MysticModifier.CURSED, 31],
		[Helper.MysticModifier.NONE, 32],
		[Helper.MysticModifier.BLESSED, 33],
	]
	for case_values: Array in cases:
		var modifier: Helper.MysticModifier = case_values[0]
		var expected_hp: int = case_values[1]
		_actor.hit_points = 30
		var scroll_item: Item = _make_scroll_item(effects, modifier)
		_actor.inventory.append(scroll_item)
		_begin_action()
		Journal.clear()
		_expect(_actions.read(_actor, scroll_item),
				"A %s scroll should read." % modifier)
		_expect(_actor.hit_points == expected_hp,
				"Modifier %s should pick its matching effect (HP %d)."
				% [modifier, expected_hp])
		_expect(not _actor.inventory.has(scroll_item),
				"A %s scroll should be consumed." % modifier)


func _test_no_fallback_scroll() -> void:
	var effects: Array[MysticEffectData] = [
		_make_effect(MagicEffectData.Kind.HEALING,
				Helper.MysticModifier.BLESSED, 3, 1),
	]
	_actor.hit_points = 30
	var scroll_item: Item = _make_scroll_item(
			effects, Helper.MysticModifier.CURSED)
	_actor.inventory.append(scroll_item)
	var literacy_before: int = _actor.get_skill_level(_literacy_skill)
	_begin_action()
	Journal.clear()
	_expect(not _actions.read(_actor, scroll_item),
			"A scroll with no pickable effect should not read.")
	_expect(not _actions.has_acted(),
			"A refused scroll read should not spend the turn.")
	_expect(_actor.hit_points == 30,
			"A refused scroll read should not heal.")
	_expect(_actor.inventory.has(scroll_item),
			"A scroll with no pickable effect should not be consumed.")
	_expect(_actor.get_skill_level(_literacy_skill) == literacy_before,
			"A refused scroll read should not exercise Literacy.")
	_expect(
			not scroll_item.mystic_known
			and _index_of_containing(" read the ") == -1,
			"A refused scroll read should neither announce nor reveal.")
	_actor.inventory.erase(scroll_item)
	scroll_item.free()


func _test_blind_reader() -> void:
	_actor.hit_points = 30
	var scroll_item: Item = _make_scroll_item(
			[_make_effect(MagicEffectData.Kind.HEALING,
					Helper.MysticModifier.NONE, 2, 1)],
			Helper.MysticModifier.NONE)
	_actor.inventory.append(scroll_item)
	_actor.added_properties = [_blindness]
	_begin_action()
	Journal.clear()
	_expect(not _actions.read(_actor, scroll_item),
			"A blind reader should not read a scroll.")
	_expect(not _actions.has_acted(),
			"A blind refusal should not spend the turn.")
	_expect(_actor.hit_points == 30 and _actor.inventory.has(scroll_item),
			"A blind refusal should neither heal nor consume.")
	_expect(Journal.entries.has("Aria can't see."),
			"Blindness refusal should be reported to the Journal.")
	_expect(
			not scroll_item.mystic_known
			and _index_of_containing(" read the ") == -1,
			"A blind refusal should neither announce nor reveal.")
	_actor.added_properties = []
	_actor.inventory.erase(scroll_item)
	scroll_item.free()


func _test_illiterate_reader() -> void:
	_actor.hit_points = 30
	var scroll_item: Item = _make_scroll_item(
			[_make_effect(MagicEffectData.Kind.HEALING,
					Helper.MysticModifier.NONE, 2, 1)],
			Helper.MysticModifier.NONE)
	_actor.inventory.append(scroll_item)
	_actor.skills.erase(_literacy_skill)
	_begin_action()
	Journal.clear()
	_expect(not _actions.read(_actor, scroll_item),
			"An illiterate reader should not read a scroll.")
	_expect(not _actions.has_acted(),
			"A literacy refusal should not spend the turn.")
	_expect(_actor.hit_points == 30 and _actor.inventory.has(scroll_item),
			"A literacy refusal should neither heal nor consume.")
	_expect(Journal.entries.has("Aria can't read."),
			"Literacy refusal should be reported to the Journal.")
	_expect(not _actor.skills.has(_literacy_skill),
			"A literacy refusal should not create the skill.")
	_actor.skills[_literacy_skill] = SkillProgression.min_value()
	_actor.inventory.erase(scroll_item)
	scroll_item.free()


func _test_effectless_scroll() -> void:
	_actor.hit_points = 30
	var scroll_item: Item = _make_scroll_item(
			[], Helper.MysticModifier.NONE)
	_actor.inventory.append(scroll_item)
	var literacy_before: int = _actor.get_skill_level(_literacy_skill)
	_begin_action()
	Journal.clear()
	_expect(not _actions.read(_actor, scroll_item),
			"An effectless scroll should not read successfully.")
	_expect(not _actions.has_acted(),
			"Reading an effectless scroll should not spend the turn.")
	_expect(_actor.inventory.has(scroll_item),
			"An effectless scroll should not be consumed.")
	_expect(_actor.get_skill_level(_literacy_skill) == literacy_before,
			"An effectless scroll should not exercise Literacy.")
	_actor.inventory.erase(scroll_item)
	scroll_item.free()


func _test_direction_scroll_stub() -> void:
	_actor.hit_points = 30
	var effect: MysticEffectData = _make_effect(
			MagicEffectData.Kind.DAMAGE, Helper.MysticModifier.NONE, 1, 1)
	effect.target_kind = Helper.SpellTarget.DIRECTION
	effect.damage_type = DamageData.new()
	var scroll_item: Item = _make_scroll_item(
			[effect], Helper.MysticModifier.NONE)
	_actor.inventory.append(scroll_item)
	var literacy_before: int = _actor.get_skill_level(_literacy_skill)
	_begin_action()
	Journal.clear()
	_expect(not _actions.read(_actor, scroll_item),
			"A targeted scroll should not resolve yet.")
	_expect(not _actions.has_acted(),
			"The targeted-scroll stub should not spend the turn.")
	_expect(_actor.inventory.has(scroll_item),
			"The targeted-scroll stub should not consume the scroll.")
	_expect(_actor.get_skill_level(_literacy_skill) == literacy_before,
			"The targeted-scroll stub should not exercise Literacy.")
	_expect(Journal.entries.has(
			"The scroll's magic needs a target and nothing happens yet."),
			"The stub should journal that a target is needed.")
	_actor.inventory.erase(scroll_item)
	scroll_item.free()


func _test_authored_scroll() -> void:
	var scroll_data: ScrollData = load(
			"res://resources/items/scrolls/scroll_of_healing.tres") as ScrollData
	_expect(scroll_data != null and scroll_data.effects.size() == 3,
			"The authored healing scroll should load with three effects.")
	if scroll_data:
		var picked: MysticEffectData = MysticEffectData.pick(
				scroll_data.effects, Helper.MysticModifier.NONE)
		_expect(picked != null
				and picked.get_kind() == MagicEffectData.Kind.HEALING
				and picked.dice == 2 and picked.sides == 4,
				"The authored NONE effect should be a 2d4 healing effect.")
	var scene: PackedScene = load(
			"res://scenes/items/scrolls/scroll_of_healing.tscn") as PackedScene
	_expect(scene != null, "The authored healing scroll scene should load.")
	if scene:
		var instance: Item = scene.instantiate() as Item
		_expect(instance != null and instance.data is ScrollData
				and (instance.data as ScrollData).id == &"scroll_of_healing",
				"The scroll scene should carry the healing scroll data.")
		instance.free()


func _report_and_finish() -> void:
	if failures.is_empty():
		print("Scroll tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _make_effect(effect_kind: MagicEffectData.Kind,
		modifier: Helper.MysticModifier, dice_count: int,
		sides_count: int) -> MysticEffectData:
	var effect: MysticEffectData = MysticEffectData.new()
	effect.kind = effect_kind
	effect.mystic_modifier = modifier
	effect.dice = dice_count
	effect.sides = sides_count
	return effect


func _make_scroll_item(effects: Array[MysticEffectData],
		modifier: Helper.MysticModifier) -> Item:
	var scroll_data: ScrollData = ScrollData.new()
	scroll_data.name = "Scroll of Healing"
	scroll_data.effects = effects
	var item: Item = Item.new()
	item.data = scroll_data
	item.mystic_modifier = modifier
	return item


func _begin_action() -> void:
	_actions.begin_turn(_actor)
	_actions.board = _board


func _index_of_containing(text: String) -> int:
	for index: int in Journal.entries.size():
		if Journal.entries[index].contains(text):
			return index
	return -1


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
