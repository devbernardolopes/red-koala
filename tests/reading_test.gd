extends Node

var failures: PackedStringArray = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	var literacy_skill: SkillData = load(
			"res://resources/skills/literacy.tres")
	var blindness: PropertyData = load(
			"res://resources/properties/blindness.tres")
	var human_body: BodyData = load(
			"res://resources/bodies/human_flesh.tres") as BodyData
	var tyrant_body: BodyData = load(
			"res://resources/bodies/tyrant_flesh.tres") as BodyData
	var confusion_property: PropertyData = load(
			"res://resources/properties/confusion.tres") as PropertyData
	var clarity_property: PropertyData = load(
			"res://resources/properties/clarity.tres") as PropertyData
	_expect(human_body != null and tyrant_body != null
			and confusion_property != null and clarity_property != null,
			"Human and tyrant bodies and confusion/clarity should load.")
	var school: SkillData = SkillData.new()
	school.id = &"clerical"
	school.name = "Clerical"
	school.accent_color = Color.CYAN
	var spell: SpellData = SpellData.new()
	spell.id = &"healing"
	spell.name = "Healing"
	spell.school = school
	spell.mana_cost = 5
	spell.visual = load("res://assets/spells/health-normal.svg")

	var actor: Entity = Entity.new()
	actor.display_name = "Aria"
	# Reading needs a seeing body part; the authored human body has eyes.
	var actor_data: EntityData = EntityData.new()
	actor_data.body = human_body
	actor.data = actor_data
	_expect(actor.can_see_with_body(),
			"The human body fixture should have a seeing part.")
	actor.max_mana_points = 5
	actor.mana_points = 1
	actor.skills[literacy_skill] = SkillProgression.min_value()
	actor.added_properties = [blindness]
	var board: Board = Board.new()
	var actions: EntityActions = EntityActions.new()
	add_child(board)
	add_child(actions)
	board.register(actor)
	var book: Item = _make_item(_make_book(spell, 2, 2, 3, 3))
	board.register(book)
	_begin_action(actions, actor, board)
	Journal.clear()
	_expect(
			not actions.read(actor, book),
			"Blindness should prevent reading even when the entity has literacy.")
	_expect(
			not actions.has_acted(),
			"A blindness refusal should not spend the turn.")
	_expect(
			Journal.entries.has("Aria can't see."),
			"Blindness refusal should be reported to the Journal.")
	_expect(
			actor.get_skill_level(literacy_skill) == SkillProgression.min_value(),
			"A blindness refusal should not exercise Literacy.")
	_expect(
			board.get_elements_at(board.get_origin(actor)).has(book),
			"A refused read should leave the book on the floor.")

	actor.added_properties = []
	actor.skills.erase(literacy_skill)
	_begin_action(actions, actor, board)
	Journal.clear()
	_expect(not actions.read(actor, book), "Literacy should be required to read.")
	_expect(not actions.has_acted(), "A literacy refusal should not spend the turn.")
	_expect(
			Journal.entries.has("Aria can't read."),
			"Literacy refusal should be reported to the Journal.")
	_expect(
			not actor.skills.has(literacy_skill),
			"A literacy refusal should not create or exercise the missing skill.")

	actor.skills[literacy_skill] = SkillProgression.min_value()
	_begin_action(actions, actor, board)
	Journal.clear()
	_expect(actions.read(actor, book), "A literate entity should read the book.")
	_expect(actions.has_acted(), "A successful read should spend the turn.")
	_expect(
			not board.get_elements_at(board.get_origin(actor)).has(book),
			"A read book should be removed from the board.")
	_expect(actor.known_spells.has(spell), "Reading should grant the book's spell.")
	_expect(
			actor.get_skill_level(school) == SkillProgression.min_value(),
			"A newly learned school should start at the unskilled level.")
	_expect(
			actor.get_skill_level(literacy_skill)
			== SkillProgression.min_value() + 1,
			"Reading should exercise the Literacy skill.")
	_expect(
			actor.max_mana_points == 8 and actor.mana_points == 3,
			"Reading should increase maximum mana and restore the configured amount.")
	_expect(
			Journal.entries.has("Aria learned Healing."),
			"Learning a spell should be reported to the Journal.")
	_expect(
			Journal.entries.has("Aria gained +3 mana points."),
			"An increase to maximum mana should be reported to the Journal.")
	_expect(
			_index_of_containing(" read the ") >= 0
			and _index_of_containing(" read the ")
					< _index_of_containing("learned Healing")
			and _index_of_containing("learned Healing")
					< _index_of_containing("gained +3 mana"),
			"The read line should precede the spell and mana results (got %s)."
			% str(Journal.entries))

	var duplicate_book_data: BookData = _make_book(spell, 0, 0, 0, 0)
	var inventory_book: Item = _make_item(duplicate_book_data)
	actor.inventory.append(inventory_book)
	_begin_action(actions, actor, board)
	Journal.clear()
	_expect(
			actions.read(actor, inventory_book),
			"An entity should read a book from its inventory.")
	_expect(
			not actor.inventory.has(inventory_book),
			"Reading from inventory should remove the book.")
	_expect(
			actor.get_skill_level(school) == SkillProgression.min_value() + 200,
			"Reading a duplicate spell should improve its school by 200.")
	_expect(
			actor.get_skill_level(literacy_skill)
			== SkillProgression.min_value() + 2,
			"Each successful read should exercise Literacy.")
	_expect(
			not Journal.entries.has("Aria learned Healing."),
			"Re-reading a known spell should not report it as newly learned.")
	_expect(
			not Journal.entries.has("Aria gained +0 mana points."),
			"A zero mana increase should not be reported to the Journal.")

	var scroll: Item = _make_item(ScrollData.new())
	board.register(scroll)
	_begin_action(actions, actor, board)
	Journal.clear()
	_expect(not actions.read(actor, scroll),
			"A scroll without effects should not read successfully.")
	_expect(
			not actions.has_acted(),
			"Reading an effectless scroll should not spend the turn.")
	_expect(
			board.get_elements_at(board.get_origin(actor)).has(scroll),
			"An effectless scroll should not be consumed.")
	_expect(
			actor.get_skill_level(literacy_skill)
			== SkillProgression.min_value() + 2,
			"An effectless scroll should not exercise Literacy.")

	# A seeing, literate actor's check_read is NONE and stays pure.
	var eyeless_book: Item = _make_item(_make_book(spell, 0, 0, 0, 0))
	board.register(eyeless_book)
	_begin_action(actions, actor, board)
	Journal.clear()
	_expect(
			actor.check_read(eyeless_book) == Entity.ReadBlock.NONE,
			"A literate actor with eyes should pass the read check.")
	_expect(
			Journal.entries.is_empty()
			and actor.get_skill_level(literacy_skill)
					== SkillProgression.min_value() + 2,
			"check_read should have no side effects when it passes.")

	# No seeing part (the authored tyrant body): NO EYES, no XP, no turn.
	actor.data.body = tyrant_body
	_expect(not actor.can_see_with_body(),
			"The tyrant body fixture should have no seeing part.")
	_begin_action(actions, actor, board)
	Journal.clear()
	_expect(
			actor.check_read(eyeless_book) == Entity.ReadBlock.NO_EYES,
			"A literate actor without a seeing part should report NO EYES.")
	_expect(
			Journal.entries.is_empty()
			and actor.get_skill_level(literacy_skill)
					== SkillProgression.min_value() + 2,
			"check_read should have no side effects when it blocks.")
	actor.is_playable = true
	_expect(not actions.read(actor, eyeless_book),
			"An eyeless actor should not read even when literate.")
	_expect(not actions.has_acted(),
			"A NO EYES refusal should not spend the turn.")
	_expect(
			actor.get_skill_level(literacy_skill)
					== SkillProgression.min_value() + 2,
			"A NO EYES refusal should not exercise Literacy.")
	_expect(
			Journal.entries.has("Aria can't read without eyes."),
			"A NO EYES refusal should be reported to the Journal.")
	_expect(
			not eyeless_book.mystic_known
			and _index_of_containing(" read the ") == -1,
			"A NO EYES refusal should neither announce nor reveal.")
	_expect(
			board.get_elements_at(board.get_origin(actor)).has(eyeless_book),
			"A NO EYES refusal should leave the book on the floor.")

	# Eyeless beats blind: blindness requires the can_see anatomy
	# flag, so an eyeless actor's blindness is suppressed and the
	# NO EYES refusal wins.
	actor.added_properties = [blindness]
	_begin_action(actions, actor, board)
	Journal.clear()
	_expect(
			actor.check_read(eyeless_book) == Entity.ReadBlock.NO_EYES,
			"A blind eyeless actor should report NO EYES first.")
	_expect(not actions.read(actor, eyeless_book),
			"A blind eyeless actor should not read.")
	_expect(
			Journal.entries.has("Aria can't read without eyes.")
			and not Journal.entries.has("Aria can't see."),
			"NO EYES should win over suppressed blindness in the Journal.")
	actor.added_properties = []

	# Illiterate beats eyeless: the literacy message wins.
	actor.skills.erase(literacy_skill)
	_begin_action(actions, actor, board)
	Journal.clear()
	_expect(
			actor.check_read(eyeless_book) == Entity.ReadBlock.ILLITERATE,
			"An illiterate eyeless actor should report ILLITERATE first.")
	_expect(not actions.read(actor, eyeless_book),
			"An illiterate eyeless actor should not read.")
	_expect(
			Journal.entries.has("Aria can't read.")
			and not Journal.entries.has("Aria can't read without eyes."),
			"Missing Literacy should win over NO EYES in the Journal.")
	_expect(not actor.skills.has(literacy_skill),
			"An illiterate refusal should not create the skill.")
	actor.skills[literacy_skill] = SkillProgression.min_value() + 2
	actor.data.body = human_body

	# The NO EYES refusal also shows its floating label.
	var label_level: Level = Level.new()
	add_child(label_level)
	var eyeless_actor: Entity = Entity.new()
	eyeless_actor.is_playable = true
	eyeless_actor.display_name = "Tyrant"
	var eyeless_data: EntityData = EntityData.new()
	eyeless_data.body = tyrant_body
	eyeless_actor.data = eyeless_data
	eyeless_actor.skills[literacy_skill] = SkillProgression.min_value()
	label_level.add_child(eyeless_actor)
	var label_book: Item = _make_item(_make_book(spell, 0, 0, 0, 0))
	Journal.speaker = null
	Journal.clear()
	_expect(not eyeless_actor.read(label_book),
			"An eyeless actor's direct read should be refused.")
	_expect(
			_floating_label_texts(label_level) == ["NO EYES"],
			"A NO EYES refusal should label the actor.")
	_expect(
			Journal.entries.has("Tyrant can't read without eyes."),
			"A playable eyeless actor's refusal should reach the Journal.")
	Journal.speaker = null
	label_level.free()
	label_book.free()

	# Confusion blocks books (label and journal in the level case below);
	# the main actor has no level, so this case asserts the pure check,
	# the journal line, and that no XP or turn is spent.
	var confused_book: Item = _make_item(_make_book(spell, 0, 0, 0, 0))
	board.register(confused_book)
	actor.add_property(confusion_property)
	_expect(actor.has_property_id(&"confusion"),
			"The human-bodied actor should be able to be confused.")
	_begin_action(actions, actor, board)
	Journal.clear()
	_expect(
			actor.check_read(confused_book) == Entity.ReadBlock.CONFUSED,
			"A confused actor should report CONFUSED for a book.")
	_expect(
			Journal.entries.is_empty()
			and actor.get_skill_level(literacy_skill)
					== SkillProgression.min_value() + 2,
			"check_read should stay pure for a confused book.")
	_expect(not actions.read(actor, confused_book),
			"A confused actor should not read a book.")
	_expect(not actions.has_acted(),
			"A CONFUSED refusal should not spend the turn.")
	_expect(
			actor.get_skill_level(literacy_skill)
					== SkillProgression.min_value() + 2,
			"A CONFUSED refusal should not exercise Literacy.")
	_expect(
			Journal.entries.has("Aria is too confused to concentrate."),
			"A CONFUSED refusal should be reported to the Journal.")
	_expect(
			not confused_book.mystic_known
			and _index_of_containing(" read the ") == -1,
			"A CONFUSED refusal should neither announce nor reveal.")
	_expect(
			board.get_elements_at(board.get_origin(actor)).has(confused_book),
			"A CONFUSED refusal should leave the book on the floor.")

	# Blind beats confused for books.
	actor.add_property(blindness)
	_begin_action(actions, actor, board)
	Journal.clear()
	_expect(
			actor.check_read(confused_book) == Entity.ReadBlock.BLIND,
			"A blind confused actor should report BLIND first.")
	_expect(not actions.read(actor, confused_book),
			"A blind confused actor should not read a book.")
	_expect(
			Journal.entries.has("Aria can't see.")
			and not Journal.entries.has(
					"Aria is too confused to concentrate."),
			"Blindness should win over CONFUSED in the Journal.")
	actor.remove_property(blindness)

	# Confused beats illiterate for books.
	actor.skills.erase(literacy_skill)
	_begin_action(actions, actor, board)
	Journal.clear()
	_expect(
			actor.check_read(confused_book) == Entity.ReadBlock.CONFUSED,
			"A confused illiterate actor should report CONFUSED first.")
	_expect(not actions.read(actor, confused_book),
			"A confused illiterate actor should not read a book.")
	_expect(
			Journal.entries.has("Aria is too confused to concentrate.")
			and not Journal.entries.has("Aria can't read."),
			"Confusion should win over missing Literacy in the Journal.")
	actor.skills[literacy_skill] = SkillProgression.min_value() + 2

	# But a confused actor can still read a scroll. With no confused
	# effects authored (phase 7), it fizzles: consumed, turn spent, XP
	# granted, and nothing happens.
	actor.max_hit_points = 50
	actor.hit_points = 30
	var scroll_effect: MysticEffectData = MysticEffectData.new()
	scroll_effect.kind = MagicEffectData.Kind.HEALING
	scroll_effect.mystic_modifier = Helper.MysticModifier.NONE
	scroll_effect.dice = 2
	scroll_effect.sides = 1
	var healing_scroll_data: ScrollData = ScrollData.new()
	healing_scroll_data.name = "Scroll of Healing"
	healing_scroll_data.effects = [scroll_effect]
	var confused_scroll: Item = _make_item(healing_scroll_data)
	actor.inventory.append(confused_scroll)
	_begin_action(actions, actor, board)
	Journal.clear()
	_expect(
			actor.check_read(confused_scroll) == Entity.ReadBlock.NONE,
			"Confusion should not block a scroll at the pure check.")
	_expect(actions.read(actor, confused_scroll),
			"A confused actor should still read a scroll.")
	_expect(actions.has_acted(),
			"A confused scroll read should spend the turn.")
	_expect(
			actor.hit_points == 30
			and not actor.inventory.has(confused_scroll)
			and Journal.entries.has("Nothing happened."),
			"A confused read with no confused effects should consume the "
			+ "scroll and do nothing.")
	_expect(
			actor.get_skill_level(literacy_skill)
					== SkillProgression.min_value() + 3,
			"A confused scroll read should exercise Literacy.")
	_expect(
			_index_of_containing(" read the ") >= 0
			and _index_of_containing(" read the ")
					< _index_of_containing("Nothing happened"),
			"A confused scroll read should announce before its fizzle.")
	_expect(actor.has_property_id(&"confusion"),
			"Reading a scroll should not clear confusion in this phase.")

	# A clarity holder is never confused, so reads normally.
	actor.remove_property(confusion_property)
	actor.add_property(clarity_property)
	actor.add_property(confusion_property)
	_expect(
			actor.has_property_id(&"clarity")
			and not actor.has_property_id(&"confusion"),
			"Clarity should keep the actor from becoming confused.")
	var clarity_book: Item = _make_item(_make_book(spell, 0, 0, 0, 0))
	board.register(clarity_book)
	_begin_action(actions, actor, board)
	Journal.clear()
	_expect(actions.read(actor, clarity_book),
			"A clarity holder should read a book normally.")
	_expect(actions.has_acted(),
			"A clarity holder's read should spend the turn.")

	# The CONFUSED refusal also shows its floating label.
	var confused_level: Level = Level.new()
	add_child(confused_level)
	var confused_actor: Entity = Entity.new()
	confused_actor.is_playable = true
	confused_actor.display_name = "Bryn"
	var confused_data: EntityData = EntityData.new()
	confused_data.body = human_body
	confused_actor.data = confused_data
	confused_actor.skills[literacy_skill] = SkillProgression.min_value()
	confused_actor.add_property(confusion_property)
	confused_level.add_child(confused_actor)
	var confused_label_book: Item = _make_item(_make_book(spell, 0, 0, 0, 0))
	Journal.speaker = null
	Journal.clear()
	_expect(not confused_actor.read(confused_label_book),
			"A confused actor's direct book read should be refused.")
	_expect(
			_floating_label_texts(confused_level) == ["CONFUSED"],
			"A CONFUSED refusal should label the actor.")
	_expect(
			Journal.entries.has("Bryn is too confused to concentrate."),
			"A playable confused actor's refusal should reach the Journal.")
	Journal.speaker = null
	confused_level.free()
	confused_label_book.free()

	var hud_scene: PackedScene = load("res://scenes/hud/hud.tscn")
	var hud: Hud = hud_scene.instantiate() as Hud
	add_child(hud)
	await get_tree().process_frame
	var selected_item: Item = _make_item(_make_book(spell, 0, 0, 0, 0))
	_expect(InputMap.has_action(&"read"), "The dedicated read input action should exist.")
	hud.set_ground([selected_item])
	hud._set_focus(hud.ground_panel)
	_expect(
			hud.get_focused_item() == selected_item,
			"Read should target the selected item on the ground.")
	hud.set_inventory([selected_item])
	hud._set_focus(hud.inventory_panel)
	_expect(
			hud.get_focused_item() == selected_item,
			"Read should target the selected inventory item.")

	actor.known_spells = [spell]
	actor.mana_points = 0
	hud.set_grimoire(actor)
	var rows: Array[Dictionary] = hud.grimoire_panel.get_rows()
	_expect(rows.size() == 1, "The Grimoire should list the entity's learned spells.")
	if not rows.is_empty():
		_expect(rows[0].get("text") == "Healing", "The spell name should be shown.")
		_expect(rows[0].get("suffix") == "5 MP", "The spell mana cost should be shown.")
		_expect(rows[0].get("dim") == true, "Insufficient mana should dim a spell row.")
		_expect(
				rows[0].get("icon_color") == school.accent_color,
				"The spell icon should use its school's accent color.")
	var row_container: VBoxContainer = hud.grimoire_panel._rows_container
	_expect(
			row_container.get_child_count() == 1,
			"The Grimoire should create a row for each learned spell.")
	if row_container.get_child_count() == 1:
		var row: HudItemRow = row_container.get_child(0) as HudItemRow
		var icon: TextureRect = row._visual.get_child(0) as TextureRect
		_expect(icon != null, "The spell visual should be rendered in the Grimoire.")
		if icon:
			var icon_material: ShaderMaterial = icon.material as ShaderMaterial
			_expect(icon_material != null, "The spell icon should use its color shader.")
			if icon_material:
				_expect(
						icon_material.get_shader_parameter("accent_color")
						== school.accent_color,
						"The spell icon shader should receive the school accent color.")
	actor.mana_points = spell.mana_cost
	hud.set_grimoire(actor)
	rows = hud.grimoire_panel.get_rows()
	if not rows.is_empty():
		_expect(
				rows[0].get("dim") == false,
				"Enough mana should restore the normal row.")

	hud.free()
	selected_item.free()
	actions.free()
	board.free()
	actor.free()
	if failures.is_empty():
		print("Reading tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _make_book(
		spell: SpellData,
		min_recovery: int,
		max_recovery: int,
		min_increase: int,
		max_increase: int) -> BookData:
	var book: BookData = BookData.new()
	book.name = "Book of Healing"
	book.grants = spell
	book.min_mana_points_recovery = min_recovery
	book.max_mana_points_recovery = max_recovery
	book.min_mana_points_increase = min_increase
	book.max_mana_points_increase = max_increase
	return book


func _make_item(item_data: ItemData) -> Item:
	var item: Item = Item.new()
	item.data = item_data
	return item


func _floating_label_texts(the_level: Level) -> Array[String]:
	var texts: Array[String] = []
	for child: Node in the_level.get_children():
		if child is FloatingLabel:
			texts.append((child.get_node("%Label") as Label).text)
	return texts


func _begin_action(actions: EntityActions, actor: Entity, board: Board) -> void:
	actions.begin_turn(actor)
	actions.board = board


func _index_of_containing(text: String) -> int:
	for index: int in Journal.entries.size():
		if Journal.entries[index].contains(text):
			return index
	return -1


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
