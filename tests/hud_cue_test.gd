extends Node

var failures: PackedStringArray = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	var hud_scene: PackedScene = load("res://scenes/hud/hud.tscn")
	var hud: Hud = hud_scene.instantiate() as Hud
	add_child(hud)
	await get_tree().process_frame
	await get_tree().process_frame

	hud.journal_panel.set_collapsed(true)
	Journal.add("An entry while the Journal is collapsed")
	_expect(
			hud.journal_button.is_halo_visible(),
			"A new Journal entry should cue the collapsed Journal button.")
	hud.journal_panel.set_collapsed(false)
	_expect(
			not hud.journal_button.is_halo_visible(),
			"Opening the Journal should clear its cue.")
	Journal.add("An entry while the Journal is open")
	hud.journal_panel.set_collapsed(true)
	_expect(
			not hud.journal_button.is_halo_visible(),
			"Entries added while open should not cue the Journal when collapsed.")

	for index: int in 12:
		Journal.add("Collapsed entry %d" % index)
	await get_tree().process_frame
	await get_tree().process_frame
	_expect(
			hud.journal_button.is_halo_visible(),
			"Additional entries should keep the Journal cue active while collapsed.")
	hud.journal_panel.set_collapsed(false)
	await get_tree().process_frame
	await get_tree().process_frame
	_expect(
			not hud.journal_button.is_halo_visible(),
			"Opening the Journal should clear the cue after collapsed updates.")
	var journal_scrollbar: VScrollBar = (
			hud.journal_panel._body.get_v_scroll_bar())
	_expect(
			journal_scrollbar.max_value > 0
			and hud.journal_panel._body.scroll_vertical
			== int(journal_scrollbar.max_value - journal_scrollbar.page),
			"Opening the Journal should show its latest entry after collapsed updates.")

	var ground_data: ItemData = ItemData.new()
	ground_data.name = "Ground token"
	var ground_item: Item = Item.new()
	ground_item.data = ground_data
	hud.set_ground([ground_item])
	_expect(
			hud.ground_button.is_halo_visible(),
			"Ground items should cue the collapsed Ground button.")
	hud.ground_panel.set_collapsed(false)
	_expect(
			not hud.ground_button.is_halo_visible(),
			"Opening the Ground panel should hide its cue.")
	hud.ground_panel.set_collapsed(true)
	_expect(
			hud.ground_button.is_halo_visible(),
			"Remaining ground items should cue the collapsed Ground button again.")
	hud.set_ground([])
	_expect(
			not hud.ground_button.is_halo_visible(),
			"Removing the ground items should clear the Ground cue.")

	Journal.clear()
	hud.free()
	ground_item.free()
	if failures.is_empty():
		print("HUD cue tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _expect(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)
