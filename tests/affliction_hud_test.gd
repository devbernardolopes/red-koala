extends Node

## HUD affliction icons: the bottom-center bar rebuilds from the active
## entity's afflictions, tints each icon with its accent color, hides when
## empty, and follows set_active_player switches.

var failures: PackedStringArray = []

var _blood: AnatomyData = null
var _nits: AfflictionData = null
var _poisoning: AfflictionData = null
var _hud: Hud = null
var _universe: Universe = null
var _level: Level = null
var _board: Board = null
var _entities_node: Node2D = null


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_blood = load("res://resources/bodyparts/shared/blood.tres") as AnatomyData
	_nits = load("res://resources/afflictions/nits.tres") as AfflictionData
	_poisoning = load(
			"res://resources/afflictions/poisoning.tres") as AfflictionData
	_expect(_blood != null and _nits != null and _poisoning != null
			and _nits.visual != null and _poisoning.visual != null,
			"Blood and the authored afflictions with visuals should load.")
	if not (_blood and _nits and _poisoning):
		_report_and_finish()
		return

	_hud = (load("res://scenes/hud/hud.tscn") as PackedScene).instantiate() as Hud
	add_child(_hud)
	await get_tree().process_frame
	await get_tree().process_frame

	_test_bar_layout()
	_test_set_afflictions_directly()
	await _test_follows_active_player()
	_teardown()
	_report_and_finish()


func _test_bar_layout() -> void:
	var bar: HBoxContainer = _hud.affliction_bar
	_expect(bar != null, "The HUD should expose its affliction bar.")
	if not bar:
		return
	_expect(bar.anchor_left == 0.5 and bar.anchor_right == 0.5
			and bar.anchor_top == 1.0 and bar.anchor_bottom == 1.0,
			"The affliction bar should anchor bottom-center.")
	_expect(bar.offset_top == -80.0 and bar.offset_bottom == -16.0,
			"The affliction bar should sit in the bottom button row.")
	_expect(bar.grow_horizontal == Control.GROW_DIRECTION_BOTH,
			"The affliction bar should grow both ways from the center.")
	_expect(bar.alignment == BoxContainer.ALIGNMENT_CENTER,
			"Affliction icons should be centered in the bar.")
	_expect(bar.get_theme_constant("separation") == 4,
			"Affliction icons should be separated by 4 pixels.")
	_expect(bar.mouse_filter == Control.MOUSE_FILTER_IGNORE,
			"The affliction bar itself should not eat mouse input.")
	_expect(not bar.visible and bar.get_child_count() == 0,
			"The affliction bar should start empty and hidden.")


func _test_set_afflictions_directly() -> void:
	var visual_less: AfflictionData = AfflictionData.new()
	visual_less.id = &"visual_less"
	visual_less.name = "Visual Less"

	_hud.set_afflictions([_nits, _poisoning, visual_less])
	var bar: HBoxContainer = _hud.affliction_bar
	_expect(bar.get_child_count() == 2,
			"Afflictions without a visual should be skipped.")
	_expect(bar.visible, "The affliction bar should show when it has icons.")

	var first_icon: TextureRect = _icon_at(0)
	_expect(first_icon != null and first_icon.texture == _nits.visual,
			"The first icon should use the nits visual.")
	_expect(first_icon != null
			and first_icon.tooltip_text
					== "Nits\nYou feel unclean and everything itches.",
			"The first icon's tooltip should name and describe nits.")
	_expect(first_icon != null
			and first_icon.mouse_filter == Control.MOUSE_FILTER_PASS,
			"Affliction icons should pass mouse input so tooltips work.")
	var first_material: ShaderMaterial = (
			first_icon.material as ShaderMaterial) if first_icon else null
	_expect(first_material != null
			and first_material.shader.resource_path.ends_with(
					"affliction_icon.gdshader"),
			"Affliction icons should use the affliction icon shader.")
	_expect(first_material != null
			and first_material.get_shader_parameter("accent_color")
					== _nits.accent_color,
			"Affliction icons should carry the affliction's accent color.")
	var second_material: ShaderMaterial = (
			_icon_at(1).material as ShaderMaterial) if _icon_at(1) else null
	_expect(second_material != null
			and second_material.get_shader_parameter("accent_color")
					== _poisoning.accent_color,
			"The second icon should carry the poisoning accent color.")
	var slot: Control = bar.get_child(0) as Control
	_expect(slot.custom_minimum_size == Vector2(48, 48),
			"Affliction icon slots should match the transient icon size.")

	_hud.set_afflictions([])
	_expect(bar.get_child_count() == 0 and not bar.visible,
			"Clearing afflictions should empty and hide the bar.")


func _test_follows_active_player() -> void:
	_setup_world()
	var hero_a: Entity = _place_entity("Hero A", Vector2i.ZERO)
	var hero_b: Entity = _place_entity("Hero B", Vector2i(2, 0))
	_universe.levels[&"test"] = _level
	_universe.hud = _hud

	_universe.set_active_player(hero_a)
	_expect(_hud.affliction_bar.get_child_count() == 0,
			"Switching to an unafflicted hero should show no icons.")

	hero_a.add_affliction(_nits)
	_expect(_hud.affliction_bar.get_child_count() == 1
			and _hud.affliction_bar.visible,
			"Afflicting the active hero should show its icon at once.")
	hero_a.add_affliction(_poisoning)
	_expect(_hud.affliction_bar.get_child_count() == 2,
			"A second affliction should add a second icon.")
	hero_a.remove_affliction(_nits)
	_expect(_hud.affliction_bar.get_child_count() == 1,
			"Removing an affliction should remove its icon.")
	var remaining: TextureRect = _icon_at(0)
	_expect(remaining != null and remaining.texture == _poisoning.visual,
			"The remaining icon should be the poisoning one.")

	_universe.set_active_player(hero_b)
	_expect(_hud.affliction_bar.get_child_count() == 0
			and not _hud.affliction_bar.visible,
			"Switching players should refresh the bar immediately.")
	hero_b.add_affliction(_poisoning)
	_expect(_hud.affliction_bar.get_child_count() == 1,
			"Afflicting the new active hero should show its icon.")
	hero_a.add_affliction(_nits)
	_expect(_hud.affliction_bar.get_child_count() == 1,
			"Afflictions on the inactive hero should not reach the bar.")

	_universe.set_active_player(hero_a)
	await get_tree().process_frame
	_expect(_hud.affliction_bar.get_child_count() == 2,
			"Switching back should restore the first hero's afflictions.")
	var viewport_width: float = get_viewport().get_visible_rect().size.x
	var bar_center_x: float = _hud.affliction_bar.get_global_rect().get_center().x
	_expect(absi(bar_center_x - viewport_width * 0.5) < 4.0,
			"The affliction bar should stay centered (center %f of %f)."
			% [bar_center_x, viewport_width])


func _icon_at(index: int) -> TextureRect:
	var bar: HBoxContainer = _hud.affliction_bar
	if index < 0 or index >= bar.get_child_count():
		return null
	var slot: Control = bar.get_child(index) as Control
	if not slot or slot.get_child_count() == 0:
		return null
	return slot.get_child(0) as TextureRect


func _setup_world() -> void:
	_level = Level.new()
	_board = Board.new()
	_board.name = "Board"
	_level.add_child(_board)
	_entities_node = Node2D.new()
	_entities_node.name = "Entities"
	_level.add_child(_entities_node)
	add_child(_level)
	_level.ensure_references()
	_universe = Universe.new()
	_universe.active_level = _level


func _teardown() -> void:
	Journal.speaker = null
	if is_instance_valid(_universe):
		_universe.free()
	_universe = null
	if is_instance_valid(_level):
		_level.free()
	_level = null
	_board = null
	_entities_node = null
	if is_instance_valid(_hud):
		_hud.free()
	_hud = null


func _place_entity(entity_display_name: String, origin: Vector2i) -> Entity:
	var race: RaceData = RaceData.new()
	var body: BodyData = BodyData.new()
	body.anatomy = [_blood]
	race.body = body
	var entity_data: EntityData = EntityData.new()
	entity_data.race = race
	entity_data.base_abilities = AbilityScores.new()
	var entity: Entity = Entity.new()
	entity.data = entity_data
	entity.display_name = entity_display_name
	entity.walkable = false
	entity.is_playable = true
	_entities_node.add_child(entity)
	_board.place(entity, origin)
	return entity


func _report_and_finish() -> void:
	if failures.is_empty():
		print("Affliction HUD tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
