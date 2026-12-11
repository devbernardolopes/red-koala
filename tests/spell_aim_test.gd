extends Node

var failures: PackedStringArray = []
var _healing_spell: SpellData = null
var _acid_spell: SpellData = null
var _activated_spells: Array[SpellData] = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_healing_spell = load(
			"res://resources/spells/healing.tres") as SpellData
	_acid_spell = load(
			"res://resources/spells/acid_stream.tres") as SpellData
	_expect(_healing_spell != null, "Healing data should load.")
	_expect(_acid_spell != null, "Acid Stream data should load.")
	if _healing_spell and _acid_spell:
		_test_aim_classification()
		await _test_grimoire_selection()

	if failures.is_empty():
		print("Spell aim tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


## The aim decision _activate_spell makes: non-DIRECTION effects confirm on
## the caster's tile, DIRECTION effects aim at a neighbour.
func _test_aim_classification() -> void:
	var caster: Entity = Entity.new()
	var healing_effect: SpellSkillLevel = Spells.get_effect(
			_healing_spell, caster)
	_expect(healing_effect != null,
			"Healing should have an effect for an unskilled caster.")
	if healing_effect:
		_expect(healing_effect.get_target_kind()
				!= Helper.SpellTarget.DIRECTION,
				"Healing should aim with confirmation, not a direction.")
		var healing_source: MagicSource = MagicSource.from_spell(
				_healing_spell, healing_effect)
		_expect(healing_source.kind == MagicSource.Kind.SPELL
				and healing_source.get_kind() == MagicEffectData.Kind.HEALING,
				"Healing should build a SPELL source of kind HEALING.")

	var acid_effect: SpellSkillLevel = Spells.get_effect(_acid_spell, caster)
	_expect(acid_effect != null,
			"Acid Stream should have an effect for an unskilled caster.")
	if acid_effect:
		_expect(acid_effect.get_target_kind()
				== Helper.SpellTarget.DIRECTION,
				"Acid Stream should aim at a direction.")
		var acid_source: MagicSource = MagicSource.from_spell(
				_acid_spell, acid_effect)
		_expect(acid_source.kind == MagicSource.Kind.SPELL
				and acid_source.get_kind() == MagicEffectData.Kind.DAMAGE,
				"Acid Stream should build a SPELL source of kind DAMAGE.")
	caster.free()

	# A caster who cannot act and does not know the spell resolves nothing
	# and spends nothing. (Real casting is covered by spell_cast_test.)
	var actions: EntityActions = EntityActions.new()
	add_child(actions)
	var refused_caster: Entity = Entity.new()
	refused_caster.mana_points = 10
	_expect(not actions.cast_spell(
			refused_caster, _healing_spell, Vector2i.RIGHT),
			"A refused cast should return false.")
	_expect(not actions.has_acted(),
			"A refused cast should not spend the turn.")
	_expect(refused_caster.mana_points == 10,
			"A refused cast should not spend mana.")
	actions.free()
	refused_caster.free()


func _test_grimoire_selection() -> void:
	var hud_scene: PackedScene = load("res://scenes/hud/hud.tscn")
	var hud: Hud = hud_scene.instantiate() as Hud
	_expect(hud != null, "HUD scene should instantiate for grimoire tests.")
	if not hud:
		return
	add_child(hud)
	await get_tree().process_frame
	await get_tree().process_frame
	_expect(hud.grimoire_panel.selectable,
			"The Grimoire panel should be selectable.")

	var actor: Entity = Entity.new()
	actor.display_name = "Aria"
	actor.known_spells = [_healing_spell, _acid_spell]
	actor.mana_points = 100
	hud.grimoire_panel.set_collapsed(false)
	hud.set_grimoire(actor)
	await get_tree().process_frame
	await get_tree().process_frame
	_expect(hud.get_selected_spell() == _healing_spell,
			"The first Grimoire row should be selected by default.")
	_expect(not hud.is_grimoire_focused(),
			"The Grimoire should not start focused.")

	hud._set_focus(hud.grimoire_panel)
	_expect(hud.is_grimoire_focused(),
			"Focusing the Grimoire panel should report it as focused.")
	hud.grimoire_panel.select(1)
	_expect(hud.get_selected_spell() == _acid_spell,
			"Selecting the second row should select Acid Stream.")
	hud.set_grimoire(actor)
	_expect(hud.get_selected_spell() == _acid_spell,
			"The selected spell should survive a Grimoire rebuild.")

	hud._scroll_or_select(&"down")
	_expect(hud.get_selected_spell() == _healing_spell,
			"Down in the focused Grimoire should wrap to the first spell.")
	hud._scroll_or_select(&"up")
	_expect(hud.get_selected_spell() == _acid_spell,
			"Up in the focused Grimoire should wrap back to the last spell.")

	_activated_spells.clear()
	hud.spell_activated.connect(_on_spell_activated)
	await get_tree().process_frame
	await get_tree().process_frame
	var rows_container: VBoxContainer = hud.grimoire_panel._rows_container
	_expect(rows_container.get_child_count() == 2,
			"The Grimoire should build one row per known spell.")
	if rows_container.get_child_count() == 2:
		var first_row: Control = rows_container.get_child(0) as Control
		var second_row: Control = rows_container.get_child(1) as Control
		var double_clicked: bool = hud._handle_mouse_click(
				second_row.get_global_rect().get_center(),
				MOUSE_BUTTON_LEFT, true)
		_expect(double_clicked,
				"A double-click on a Grimoire row should be handled.")
		_expect(_activated_spells.size() == 1
				and _activated_spells[0] == _acid_spell,
				"Double-clicking a Grimoire row should activate its spell.")
		_expect(hud.get_selected_spell() == _acid_spell,
				"Double-clicking a Grimoire row should select it.")
		_expect(hud.is_grimoire_focused(),
				"Clicking a Grimoire row should focus the panel.")

		var single_clicked: bool = hud._handle_mouse_click(
				first_row.get_global_rect().get_center(),
				MOUSE_BUTTON_LEFT, false)
		_expect(single_clicked,
				"A click on a Grimoire row should be handled.")
		_expect(_activated_spells.size() == 1,
				"A single click should only select, not activate.")
		_expect(hud.get_selected_spell() == _healing_spell,
				"A single click should select the clicked spell.")

		hud._handle_mouse_click(
				first_row.get_global_rect().get_center(),
				MOUSE_BUTTON_RIGHT, false)
		_expect(_activated_spells.size() == 1,
				"A right click should not activate a Grimoire spell.")

	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	hud.free()
	actor.free()


func _on_spell_activated(spell: SpellData) -> void:
	_activated_spells.append(spell)


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
