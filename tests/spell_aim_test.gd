extends Node


class AimTestUniverse:
	extends Universe

	func _ready() -> void:
		# The test wires every member by hand; the scene _ready would need
		# a full game scene around it.
		pass

var failures: PackedStringArray = []
var _healing_spell: SpellData = null
var _acid_spell: SpellData = null
var _activated_spells: Array[SpellData] = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_healing_spell = load(
			"res://resources/spells/clerical/healing.tres") as SpellData
	_acid_spell = load(
			"res://resources/spells/acid_stream.tres") as SpellData
	_expect(_healing_spell != null, "Healing data should load.")
	_expect(_acid_spell != null, "Acid Stream data should load.")
	if _healing_spell and _acid_spell:
		_test_aim_classification()
		await _test_direction_self_aim()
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
## the caster's tile, DIRECTION effects aim at a neighbour or at self.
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


## A DIRECTION spell aimed at the caster's own tile: the overlay covers the
## own tile alongside the neighbours, clicking it (or pressing interact)
## fires at self, and clicking far away still cancels for free.
func _test_direction_self_aim() -> void:
	var mouth: AnatomyData = load(
			"res://resources/bodyparts/flesh/mouth.tres") as AnatomyData
	var main_hand: AnatomyData = load(
			"res://resources/bodyparts/shared/main_hand.tres") as AnatomyData
	_expect(mouth != null and main_hand != null,
			"Aim session body parts should load.")
	if not mouth or not main_hand:
		return
	var race: RaceData = RaceData.new()
	race.body = BodyData.new()
	race.body.anatomy = [main_hand, mouth]
	var abilities: AbilityScores = AbilityScores.new()
	for code: StringName in AbilityScores.CODES:
		abilities.set_score(code, 10)
	var entity_data: EntityData = EntityData.new()
	entity_data.race = race
	entity_data.base_abilities = abilities
	var caster: Entity = Entity.new()
	caster.data = entity_data
	caster.display_name = "Aria"
	caster.is_playable = true
	caster.walkable = false
	caster.known_spells = [_acid_spell]
	var polygon: Polygon2D = Polygon2D.new()
	polygon.polygon = PackedVector2Array([
		Vector2(-8, -8), Vector2(8, -8), Vector2(8, 8), Vector2(-8, 8),
	])
	caster.add_child(polygon)
	var second: Entity = Entity.new()
	second.data = entity_data
	second.display_name = "Bryn"
	second.is_playable = true
	second.walkable = false
	var second_polygon: Polygon2D = Polygon2D.new()
	second_polygon.polygon = polygon.polygon
	second.add_child(second_polygon)

	var universe: AimTestUniverse = AimTestUniverse.new()
	var hud_scene: PackedScene = load("res://scenes/hud/hud.tscn")
	var hud: Hud = hud_scene.instantiate() as Hud
	hud.name = "Hud"
	universe.add_child(hud)
	var canvas_modulate: CanvasModulate = CanvasModulate.new()
	canvas_modulate.name = "CanvasModulate"
	universe.add_child(canvas_modulate)
	var filters: CanvasLayer = CanvasLayer.new()
	filters.name = "Filters"
	universe.add_child(filters)
	var turn_manager: TurnManager = TurnManager.new()
	turn_manager.name = "TurnManager"
	universe.add_child(turn_manager)
	var level: Level = Level.new()
	universe.add_child(level)
	var board: Board = Board.new()
	board.name = "Board"
	level.add_child(board)
	level.board = board
	level.add_child(caster)
	level.add_child(second)

	add_child(universe)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame

	board.place(caster, Vector2i.ZERO)
	board.place(second, Vector2i(2, 0))
	caster.max_hit_points = 50
	caster.hit_points = 50
	caster.max_mana_points = 200
	caster.mana_points = 100
	universe.hud = hud
	universe.turn_manager = turn_manager
	universe.active_level = level
	universe.party = [caster, second]
	universe.current_player_entity = caster
	var actions: EntityActions = EntityActions.new()
	turn_manager.add_child(actions)
	actions.board = board
	actions.perception = Perception.new(board)
	turn_manager.actions = actions
	turn_manager.perception = actions.perception
	# The ranged overlay pool the scene _ready would have created.
	for _index: int in range(9):
		var overlay: MouseTileOverlay = MouseTileOverlay.new()
		overlay.name = "RangedTileOverlay%d" % _index
		overlay.visible = false
		universe.add_child(overlay)
		universe._ranged_overlays.append(overlay)

	_reset_aim_turn(universe, turn_manager, actions, caster)
	universe._activate_spell(_acid_spell)
	_expect(universe._ranged_active
			and universe._aim_kind == Universe.AimKind.MAGIC_DIRECTION,
			"Acid Stream should enter directional aim.")
	_expect(universe._ranged_valid_tiles.has(Vector2i.ZERO),
			"Self should be a valid aim tile for a DIRECTION spell.")
	_expect(_visible_ranged_overlays(universe) == 9
			and universe._ranged_overlays[8].visible,
			"The aim overlay should cover the neighbours and the own tile.")

	# Clicking the own tile fires at self and suppresses the double-click.
	universe._handle_ranged_click(Vector2i.ZERO)
	_expect(caster.hit_points >= 46 and caster.hit_points < 50
			and caster.mana_points == 100 - _acid_spell.mana_cost,
			"Clicking the own tile should cast Acid Stream at the caster.")
	_expect(not universe._ranged_active
			and universe._suppress_left_double_click,
			"A self cast should leave aim and suppress the follow-up "
			+ "double-click.")

	# Pressing interact while aiming also fires at self.
	_reset_aim_turn(universe, turn_manager, actions, caster)
	universe._activate_spell(_acid_spell)
	var interact_event: InputEventAction = InputEventAction.new()
	interact_event.action = &"interact"
	interact_event.pressed = true
	universe._unhandled_input(interact_event)
	_expect(caster.hit_points >= 46 and caster.hit_points < 50
			and not universe._ranged_active
			and universe._suppress_left_double_click,
			"Interacting while aiming should cast at the caster.")

	# Clicking a non-adjacent tile still cancels for free.
	_reset_aim_turn(universe, turn_manager, actions, caster)
	universe._activate_spell(_acid_spell)
	universe._handle_ranged_click(Vector2i(3, 0))
	_expect(not universe._ranged_active
			and caster.hit_points == 50
			and caster.mana_points == 100
			and universe._suppress_left_double_click,
			"Clicking away should cancel aim without casting.")

	# Self-kill through the full universe death flow: the died handler
	# resolves the turn and passes control to the next party member while
	# the cast is still on the stack. Nothing may error or keep aiming.
	_reset_aim_turn(universe, turn_manager, actions, caster)
	caster.hit_points = 2
	caster.died.connect(func(source: Entity) -> void:
		universe._on_entity_died(caster, source))
	Journal.clear()
	universe._activate_spell(_acid_spell)
	universe._handle_ranged_click(Vector2i.ZERO)
	_expect(caster.is_dead
			and caster.mana_points == 100 - _acid_spell.mana_cost
			and not universe._ranged_active
			and universe._suppress_left_double_click,
			"A self-killing click cast should spend mana, leave aim and "
			+ "suppress the follow-up double-click.")
	_expect(universe.current_player_entity == second,
			"Control should pass to the next party member after a "
			+ "self-kill.")
	_expect(Journal.entries.size() == 3
			and Journal.entries[0] == "Aria cast Acid Stream."
			and Journal.entries.has("Aria dies."),
			"A self-kill should journal the cast, the death and no slain "
			+ "line.")

	Journal.speaker = null
	universe.free()


func _reset_aim_turn(universe: Universe, turn_manager: TurnManager,
		actions: EntityActions, caster: Entity) -> void:
	caster.hit_points = 50
	caster.mana_points = 100
	turn_manager.state = TurnManager.State.PLAYER
	turn_manager.current_actor = caster
	actions.begin_turn(caster)
	actions.board = universe.board
	universe._suppress_left_double_click = false


func _visible_ranged_overlays(universe: Universe) -> int:
	var count: int = 0
	for overlay: MouseTileOverlay in universe._ranged_overlays:
		if overlay.visible:
			count += 1
	return count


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
