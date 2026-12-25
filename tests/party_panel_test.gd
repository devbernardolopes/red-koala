extends Node

## Party panel: rows mirror the authored party (visual, display name, level
## name from LevelData), the controlled member is selected, ineligible
## members dim, a single click (or interact on the focused panel) requests a
## switch, and the P toggle works through the shared HUD input.

var failures: PackedStringArray = []
var requested_members: Array[Entity] = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	var level_data: LevelData = load(
			"res://resources/levels/level_01.tres") as LevelData
	var level_scene: PackedScene = load(
			"res://scenes/levels/level_01.tscn") as PackedScene
	var hud_scene: PackedScene = load("res://scenes/hud/hud.tscn") as PackedScene
	_expect(level_data != null and level_scene != null and hud_scene != null,
			"Party panel test content should load.")
	if not (level_data and level_scene and hud_scene):
		_finish(null, null)
		return

	var level: Level = level_scene.instantiate() as Level
	add_child(level)
	await get_tree().process_frame
	var members: Array[Entity] = level.party_members.duplicate()
	_expect(members.size() > 1,
			"The authored level should seed a multi-member party.")
	# The universe assigns this on load; assign it here to stand in for it.
	level.data = level_data

	var hud: Hud = hud_scene.instantiate() as Hud
	add_child(hud)
	await get_tree().process_frame
	hud.party_member_requested.connect(_record_party_request)

	var controlled: Entity = members[0]
	var other: Entity = members[1]
	hud.set_party(members, controlled, [controlled])
	var rows: Array[Dictionary] = hud.party_panel.get_rows()
	_expect(rows.size() == members.size(),
			"Party rows should mirror the authored party members.")
	_expect(String(rows[0].get("text", "")) == controlled.get_display_name()
			and String(rows[1].get("text", "")) == other.get_display_name(),
			"Party rows should show each member's display name.")
	_expect(String(rows[0].get("subtitle", "")) == level_data.name
			and String(rows[1].get("subtitle", "")) == level_data.name,
			"Party rows should show the member's level name from LevelData.")
	_expect(hud.get_selected_party_member() == controlled,
			"The controlled member should be the selected Party row.")
	_expect(not bool(rows[0].get("dim", true))
			and bool(rows[1].get("dim", false)),
			"Members that cannot be switched to should be dimmed.")
	hud.set_party(members, controlled, members)
	rows = hud.party_panel.get_rows()
	_expect(not bool(rows[1].get("dim", true)),
			"An eligible member should not stay dimmed after a refresh.")

	# The entity preview is built from the member's own polygons.
	await get_tree().process_frame
	var first_row: HudItemRow = hud.party_panel._row_nodes[0] as HudItemRow
	_expect(first_row != null and first_row._visual._preview != null,
			"Party rows should preview the member's in-game visual.")

	# Button/panel toggle sync, like the other HUD panels.
	hud.party_panel.set_collapsed(true)
	_expect(not hud.party_button.button_pressed,
			"A collapsed Party panel should leave its button inactive.")
	hud.party_panel.set_collapsed(false)
	_expect(hud.party_button.button_pressed,
			"Opening the Party panel should activate its button.")

	# A single left-click on a row requests control of that member.
	await _wait_for_layout()
	var other_row: Control = hud.party_panel._row_nodes[1] as Control
	var click: InputEventMouseButton = InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = other_row.get_global_rect().get_center()
	hud._input(click)
	_expect(requested_members == [other],
			"A single left-click should request a switch to that member.")

	# Interact while the Party panel is focused requests the selected member.
	var interact: InputEventAction = InputEventAction.new()
	interact.action = &"interact"
	interact.pressed = true
	_expect(hud.handle_input(interact)
			and requested_members == [other, other],
			"Interact on the focused Party panel should request the "
			+ "selected member.")

	# The P toggle flips the panel through handle_input.
	var toggle: InputEventAction = InputEventAction.new()
	toggle.action = &"toggle_party"
	toggle.pressed = true
	_expect(hud.handle_input(toggle) and hud.party_panel.is_collapsed(),
			"The Party toggle should collapse the open panel.")
	_expect(hud.handle_input(toggle) and not hud.party_panel.is_collapsed(),
			"The Party toggle should reopen the collapsed panel.")

	_finish(hud, level)


func _record_party_request(entity: Entity) -> void:
	requested_members.append(entity)


func _wait_for_layout() -> void:
	await get_tree().process_frame
	await get_tree().process_frame


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)


func _finish(hud: Hud, level: Level) -> void:
	if failures.is_empty():
		print("Party panel tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	if is_instance_valid(hud):
		hud.free()
	if is_instance_valid(level):
		level.free()
	call_deferred("_finish_quit", 1 if not failures.is_empty() else 0)


func _finish_quit(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)
