extends Node


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed("escape"):
		return
	# Escape cancels UI (info modal, action panel, aim mode) in the
	# universe instead of quitting. The universe normally consumes the
	# event first; this covers any ordering where it reaches here first.
	if is_inside_tree():
		for node: Node in get_tree().get_nodes_in_group(&"universe"):
			var universe: Universe = node as Universe
			if universe and universe.handle_escape():
				get_viewport().set_input_as_handled()
				return
		for node: Node in get_tree().get_nodes_in_group(&"hud"):
			var hud: Hud = node as Hud
			if hud and hud.has_info_panel():
				hud.close_info_panel()
				get_viewport().set_input_as_handled()
				return
	get_viewport().set_input_as_handled()
	get_tree().quit()
