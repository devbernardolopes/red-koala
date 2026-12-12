extends Node

var failures: PackedStringArray = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	var literacy_skill: SkillData = load(
			"res://resources/skills/literacy.tres")
	var blindness: PropertyData = load(
			"res://resources/properties/blindness.tres")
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


func _begin_action(actions: EntityActions, actor: Entity, board: Board) -> void:
	actions.begin_turn(actor)
	actions.board = board


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
