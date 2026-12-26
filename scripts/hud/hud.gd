class_name Hud
extends CanvasLayer

## HUD root: owns the collapsible panels, their toggle/navigation input and the
## data shown in them.
##
## Gameplay input stays in [code]universe.gd[/code]. It calls
## [method handle_input] first and stops processing the event when the HUD
## consumed it. Inventory/ground actions ([code]take[/code], [code]drop[/code],
## [code]equip[/code]) are still handled by the universe; it queries ground
## stacks through [method get_selected_ground_items] and inventory selection
## through [method get_selected_inventory_item].
##
## The journal is owned by the [code]Journal[/code] autoload; this node only
## renders it.

signal inventory_selection_changed(item: Item)
signal inventory_item_activated(item: Item, button_index: int)
signal spell_activated(spell: SpellData)
signal ground_items_activated(items: Array[Item])
## A Party panel row was activated: the universe/turn manager decides whether
## control may switch to that member right now.
signal party_member_requested(entity: Entity)
signal item_menu_requested(items: Array[Item], source: StringName)
signal spell_menu_requested(spell: SpellData)
## A right-clicked Character Skills/Properties entry, as produced by
## [method HudCharacterPanel.entry_at].
signal character_entry_info_requested(entry: Dictionary)
signal choice_activated(choice: Variant)
## Emitted when an outside click dismisses the info panel, so the world
## can suppress the second press of that click's double-click.
signal info_dismissed_by_click
## Emitted when a right double-click lands outside the open Action panel,
## so the world can dismiss into ranged aim instead of a plain cancel when
## the click is on the player's own tile (see Universe).
signal outside_right_double_click
signal camera_recenter_requested
signal wait_requested

const AFFLICTION_ICON_SHADER: Shader = preload(
		"res://shaders/affliction_icon.gdshader")

## Every action that moves the active entity. While the inventory modifier is
## held they are swallowed by the HUD so numpad diagonals cannot leak into
## gameplay.
const MOVE_ACTIONS: Array[StringName] = [
	&"up", &"down", &"left", &"right",
	&"up_left", &"up_right", &"down_left", &"down_right",
]

@onready var journal_panel: HudPanel = %JournalPanel
@onready var inventory_panel: HudPanel = %InventoryPanel
@onready var ground_panel: HudPanel = %GroundPanel
@onready var party_panel: HudPanel = %PartyPanel
@onready var character_panel: HudCharacterPanel = %CharacterPanel
@onready var grimoire_panel: HudPanel = %GrimoirePanel
@onready var action_panel: HudPanel = %ActionPanel
@onready var info_panel: HudInfoPanel = %InfoPanel
@onready var recenter_camera_button: Button = %RecenterCameraButton
@onready var wait_button: Button = %WaitButton
@onready var journal_button: HudIconButton = %JournalButton
@onready var character_button: HudIconButton = %CharacterButton
@onready var grimoire_button: HudIconButton = %GrimoireButton
@onready var inventory_button: HudIconButton = %InventoryButton
@onready var ground_button: HudIconButton = %GroundButton
@onready var party_button: HudIconButton = %PartyButton
@onready var transient_effects: HBoxContainer = %TransientEffects
@onready var affliction_bar: HBoxContainer = %AfflictionBar

var _inventory_items: Array[Item] = []
var _ground_items: Array[Item] = []
var _panel_focus_order: Array[Control] = []
var _focused_panel: Control = null
var _previous_focused_panel: Control = null
var _journal_has_unread_entries: bool = false
var _action_open: bool = false
## Set when an outside click dismisses the info modal: the second press
## of that click's double-click is swallowed here (before panel rows can
## see it) as well as in the universe's world-click handling.
var _suppress_info_left_double_click: bool = false
var _suppress_info_right_double_click: bool = false


func _ready() -> void:
	add_to_group(&"hud")
	journal_panel.selectable = false
	grimoire_panel.selectable = true
	grimoire_panel.set_rows([])
	action_panel.visible = false
	recenter_camera_button.pressed.connect(_on_recenter_camera_pressed)
	wait_button.pressed.connect(_on_wait_pressed)
	inventory_panel.selection_changed.connect(_on_inventory_selection_changed)
	_connect_panel_toggle(journal_panel, journal_button)
	_connect_panel_toggle(character_panel, character_button)
	_connect_panel_toggle(grimoire_panel, grimoire_button)
	_connect_panel_toggle(inventory_panel, inventory_button)
	_connect_panel_toggle(ground_panel, ground_button)
	_connect_panel_toggle(party_panel, party_button)
	Journal.entry_added.connect(_on_journal_entry_added)
	Journal.cleared.connect(_on_journal_cleared)
	_refresh_journal()
	_panel_focus_order = [
		journal_panel, character_panel, grimoire_panel, inventory_panel,
		ground_panel, party_panel,
	]
	_set_focus(inventory_panel)


func set_camera_detached(is_detached: bool) -> void:
	recenter_camera_button.visible = is_detached


func _on_recenter_camera_pressed() -> void:
	camera_recenter_requested.emit()


func _on_wait_pressed() -> void:
	wait_requested.emit()


func _connect_panel_toggle(panel: Control, button: HudIconButton) -> void:
	button.toggled.connect(_on_panel_toggle_button_toggled.bind(panel))
	if panel is HudPanel:
		var hud_panel: HudPanel = panel as HudPanel
		hud_panel.collapsed_changed.connect(
				_on_panel_collapsed_changed.bind(button))
		button.set_active(not hud_panel.is_collapsed())
	elif panel is HudCharacterPanel:
		var character: HudCharacterPanel = panel as HudCharacterPanel
		character.collapsed_changed.connect(
				_on_panel_collapsed_changed.bind(button))
		button.set_active(not character.is_collapsed())


func _on_panel_toggle_button_toggled(is_active: bool, panel: Control) -> void:
	if panel is HudPanel:
		(panel as HudPanel).set_collapsed(not is_active)
	elif panel is HudCharacterPanel:
		(panel as HudCharacterPanel).set_collapsed(not is_active)


func _on_panel_collapsed_changed(is_collapsed: bool,
		button: HudIconButton) -> void:
	button.set_active(not is_collapsed)
	if button == journal_button:
		if not is_collapsed:
			_journal_has_unread_entries = false
			journal_panel.scroll_to_bottom()
		_update_journal_halo()
	elif button == ground_button:
		_update_ground_halo()


func _update_journal_halo() -> void:
	journal_button.set_halo_visible(
			_journal_has_unread_entries and journal_panel.is_collapsed())


func _update_ground_halo() -> void:
	ground_button.set_halo_visible(
			not _ground_items.is_empty() and ground_panel.is_collapsed())


func _input(event: InputEvent) -> void:
	# The modal gate comes first: this callback runs before GUI controls
	# and before every _unhandled_input handler (world clicks, camera
	# zoom/pan, the escape-to-quit autoload), so consuming here keeps all
	# of them from seeing input while the info panel is open.
	if has_info_panel():
		_handle_info_input(event)
		get_viewport().set_input_as_handled()
		return
	if not event is InputEventMouseButton or not event.pressed:
		return
	var mouse_event: InputEventMouseButton = event as InputEventMouseButton
	var direction: int = 0
	if mouse_event.button_index == MOUSE_BUTTON_WHEEL_UP:
		direction = -1
	elif mouse_event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		direction = 1
	if direction != 0:
		var target_panel: Control = _scroll_panel_at(mouse_event.position)
		if not target_panel:
			return
		_scroll_panel_content(target_panel, direction)
		get_viewport().set_input_as_handled()
		return
	if (mouse_event.button_index != MOUSE_BUTTON_LEFT
			and mouse_event.button_index != MOUSE_BUTTON_RIGHT):
		return
	if _handle_mouse_click(
			mouse_event.position, mouse_event.button_index,
			mouse_event.double_click):
		get_viewport().set_input_as_handled()


## Input while the info modal is open: the wheel and up/down scroll its
## body, escape closes it, and a left/right press outside the card closes
## it. Everything else is swallowed. Always consumes.
func _handle_info_input(event: InputEvent) -> bool:
	if event is InputEventMouseButton:
		var mouse_event: InputEventMouseButton = event as InputEventMouseButton
		if mouse_event.pressed:
			if mouse_event.button_index == MOUSE_BUTTON_WHEEL_UP:
				info_panel.scroll_content(-1)
			elif mouse_event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				info_panel.scroll_content(1)
			elif (mouse_event.button_index == MOUSE_BUTTON_LEFT
					or mouse_event.button_index == MOUSE_BUTTON_RIGHT):
				_handle_info_mouse_click(
						mouse_event.position, mouse_event.button_index,
						mouse_event.double_click)
		return true
	if event.is_action_pressed(&"escape"):
		close_info_panel()
	elif event.is_action_pressed(&"up"):
		info_panel.scroll_content(-1)
	elif event.is_action_pressed(&"down"):
		info_panel.scroll_content(1)
	return true


## A left/right press while the info modal is open. Outside the card it
## dismisses the modal (the caller marks the event handled and the world
## suppresses a following double-click press); inside it does nothing. A
## double-click press never dismisses, so double-clicking the menu row
## that opened the modal cannot instantly close it.
func _handle_info_mouse_click(position: Vector2, button_index: int,
		double_click: bool = false) -> bool:
	if button_index != MOUSE_BUTTON_LEFT and button_index != MOUSE_BUTTON_RIGHT:
		return true
	if double_click:
		return true
	if not info_panel.panel_contains_position(position):
		close_info_panel()
		_suppress_info_left_double_click = true
		_suppress_info_right_double_click = true
		info_dismissed_by_click.emit()
	return true


func _handle_mouse_click(position: Vector2, button_index: int,
		double_click: bool = false) -> bool:
	if has_info_panel():
		return _handle_info_mouse_click(position, button_index, double_click)
	# Swallow the second press of a click that dismissed the info modal,
	# wherever it lands; a fresh single press clears stale suppressions.
	if button_index == MOUSE_BUTTON_LEFT or button_index == MOUSE_BUTTON_RIGHT:
		if double_click:
			if (button_index == MOUSE_BUTTON_LEFT
					and _suppress_info_left_double_click):
				_suppress_info_left_double_click = false
				return true
			if (button_index == MOUSE_BUTTON_RIGHT
					and _suppress_info_right_double_click):
				_suppress_info_right_double_click = false
				return true
		else:
			_suppress_info_left_double_click = false
			_suppress_info_right_double_click = false
	if _action_open:
		if action_panel.contains_position(position):
			var action_index: int = action_panel.row_index_at(position)
			if button_index == MOUSE_BUTTON_LEFT and action_index >= 0:
				action_panel.select(action_index)
				choice_activated.emit(action_panel.get_selected_meta())
			return true
		if button_index == MOUSE_BUTTON_LEFT or button_index == MOUSE_BUTTON_RIGHT:
			if button_index == MOUSE_BUTTON_RIGHT and double_click:
				outside_right_double_click.emit()
			else:
				choice_activated.emit(&"cancel")
		return true
	for panel: Control in [
			ground_panel, party_panel, inventory_panel, grimoire_panel,
			character_panel, journal_panel]:
		if not panel.visible:
			continue
		if panel is HudPanel:
			var hud_panel: HudPanel = panel as HudPanel
			if not hud_panel.contains_position(position):
				continue
			var row_index: int = hud_panel.row_index_at(position)
			if row_index >= 0 and hud_panel.selectable:
				hud_panel.select(row_index)
				_set_focus(hud_panel)
				if button_index == MOUSE_BUTTON_LEFT:
					if hud_panel == inventory_panel and double_click:
						inventory_item_activated.emit(
								hud_panel.get_selected_meta() as Item,
								button_index)
					elif hud_panel == ground_panel:
						ground_items_activated.emit(
								_get_row_items(hud_panel, row_index))
					elif hud_panel == party_panel:
						var party_member: Entity = (
								hud_panel.get_selected_meta() as Entity)
						if party_member:
							party_member_requested.emit(party_member)
					elif hud_panel == grimoire_panel and double_click:
						var activated_spell: SpellData = (
								hud_panel.get_selected_meta() as SpellData)
						if activated_spell:
							spell_activated.emit(activated_spell)
				elif (button_index == MOUSE_BUTTON_RIGHT
						and hud_panel == inventory_panel):
					var selected_item: Item = (
							hud_panel.get_selected_meta() as Item)
					if selected_item:
						var menu_items: Array[Item] = [selected_item]
						item_menu_requested.emit(menu_items, &"inventory")
				elif (button_index == MOUSE_BUTTON_RIGHT
						and hud_panel == ground_panel):
					item_menu_requested.emit(
							_get_row_items(hud_panel, row_index), &"ground")
				elif (button_index == MOUSE_BUTTON_RIGHT
						and hud_panel == grimoire_panel):
					var menu_spell: SpellData = (
							hud_panel.get_selected_meta() as SpellData)
					if menu_spell:
						spell_menu_requested.emit(menu_spell)
			return true
		var character: HudCharacterPanel = panel as HudCharacterPanel
		if not character.contains_position(position):
			continue
		if button_index == MOUSE_BUTTON_LEFT:
			var tab_index: int = character.tab_index_at(position)
			if tab_index >= 0:
				character.set_current_tab(tab_index)
		elif button_index == MOUSE_BUTTON_RIGHT:
			var entry: Dictionary = character.entry_at(position)
			if not entry.is_empty():
				character_entry_info_requested.emit(entry)
		return true
	return false


func _get_row_items(panel: HudPanel, row_index: int) -> Array[Item]:
	var result: Array[Item] = []
	var rows: Array[Dictionary] = panel.get_rows()
	if row_index < 0 or row_index >= rows.size():
		return result
	var row_items: Variant = rows[row_index].get("items")
	if not row_items is Array:
		return result
	for value: Variant in row_items as Array:
		if value is Item:
			result.append(value as Item)
	return result


## Replaces the inventory rows. Equipped items are listed first as their
## body-part slot; the remaining items are grouped into one row per stack.
## [param current_item] is the entity's selected item and drives the row
## selection, and [param entity] supplies the per-entity equipment slots.
func set_inventory(items: Array[Item], current_item: Item = null,
		entity: Entity = null) -> void:
	_inventory_items.clear()
	_inventory_items.append_array(items)
	var rows: Array[Dictionary] = []
	var equipped: Array[Item] = []
	# Membership checks go through dictionaries: with a hundred-item
	# stack in one slot, Array.has scans would make every rebuild
	# quadratic in the stack size.
	var inventory_set: Dictionary[Item, bool] = {}
	for inventory_item: Item in _inventory_items:
		inventory_set[inventory_item] = true
	var equipped_set: Dictionary[Item, bool] = {}
	for body_part: AnatomyData in _get_body_parts(entity):
		for item: Item in entity.get_equipped_items_in_slot(body_part):
			if (not item.is_equipped or not inventory_set.has(item)
					or equipped_set.has(item)):
				continue
			var stack: Array[Item] = []
			for candidate: Item in entity.get_equipped_items_in_slot(body_part):
				if (not equipped_set.has(candidate)
						and candidate.is_same_stack_as(item)):
					stack.append(candidate)
			var slot_names: Array[String] = []
			for slot: AnatomyData in entity.get_item_slots(item):
				slot_names.append(slot.name)
			rows.append(_make_equipped_row(
					item, " + ".join(slot_names), stack, entity))
			equipped.append_array(stack)
			for stack_item: Item in stack:
				equipped_set[stack_item] = true
	# An equipped item missing from the anatomy still deserves a row, even if
	# that state should not happen.
	for item: Item in _inventory_items:
		if item.is_equipped and not equipped_set.has(item):
			rows.append(_make_equipped_row(item, "", [], entity))
			equipped.append(item)
			equipped_set[item] = true
	for group: Dictionary in _group_items(_inventory_items, equipped, true):
		rows.append(_make_group_row(group, entity))
	inventory_panel.set_rows(rows, current_item)
	var footer: String = ""
	if is_instance_valid(entity):
		footer = "Weight: %.1f / %.1f kg" % [
			entity.get_carried_weight(), entity.get_carry_capacity()]
	inventory_panel.set_footer_text(footer)


## Replaces the ground rows, keeping the current selection when that item is
## still on the ground. [param viewer] is the entity whose skill use the row
## labels judge; without one, no "(unskilled)" suffixes appear.
func set_ground(items: Array[Item], viewer: Entity = null) -> void:
	var previous: Item = get_selected_ground_item()
	_ground_items.clear()
	_ground_items.append_array(items)
	_ground_items.sort_custom(_sort_items_by_name)
	var rows: Array[Dictionary] = []
	var no_exclusions: Array[Item] = []
	for group: Dictionary in _group_items(_ground_items, no_exclusions, false):
		rows.append(_make_group_row(group, viewer))
	ground_panel.set_rows(rows, previous)
	_update_ground_halo()


## Replaces the character sheet with [param entity]'s data.
func set_character(entity: Entity) -> void:
	character_panel.set_entity(entity)


## Replaces the Grimoire rows with the active entity's learned spells,
## keeping the currently selected spell selected across rebuilds.
func set_grimoire(entity: Entity) -> void:
	var selected_spell: SpellData = get_selected_spell()
	var rows: Array[Dictionary] = []
	if is_instance_valid(entity):
		for spell: SpellData in entity.get_effective_known_spells():
			if not spell:
				continue
			var accent_color: Color = (
					spell.school.accent_color if spell.school else Color.WHITE)
			rows.append({
				"text": _spell_display_name(spell),
				"suffix": "%d MP" % spell.mana_cost,
				"meta": spell,
				"spell_icon": spell.visual,
				"icon_color": accent_color,
				"dim": entity.mana_points < spell.mana_cost,
			})
	grimoire_panel.set_rows(rows, selected_spell)


## Replaces the Party rows with [param members], keeping the controlled
## member ([param controlled]) selected. Members missing from
## [param eligible_members] (already acted this pass or unable to act) are
## dimmed: they cannot be switched to right now.
func set_party(members: Array[Entity], controlled: Entity = null,
		eligible_members: Array[Entity] = []) -> void:
	var rows: Array[Dictionary] = []
	for member: Entity in members:
		if not is_instance_valid(member) or member.is_dead:
			continue
		rows.append(HudItemRows.make_party_row(
				member, _party_level_name(member),
				not eligible_members.has(member)))
	party_panel.set_rows(rows, controlled)


func get_selected_party_member() -> Entity:
	return party_panel.get_selected_meta() as Entity


func _party_level_name(member: Entity) -> String:
	var member_level: Level = Level.of(member)
	if not member_level:
		return ""
	if member_level.data and not member_level.data.name.is_empty():
		return member_level.data.name
	return String(member_level.name)


func _spell_display_name(spell: SpellData) -> String:
	if not spell.name.is_empty():
		return spell.name
	return String(spell.id).replace("_", " ").capitalize()


## Shows each visible property from active timed effects, with the duration
## shared by all properties granted by that effect.
func set_transient_effects(effects: Array[Dictionary]) -> void:
	for child: Node in transient_effects.get_children():
		transient_effects.remove_child(child)
		child.queue_free()
	for active_effect: Dictionary in effects:
		var effect: TransientEffectData = active_effect.get("effect")
		if not effect:
			continue
		var turns_remaining: int = int(active_effect.get("turns_remaining", 0))
		for property: PropertyData in effect.properties:
			if not property or not property.visual:
				continue
			transient_effects.add_child(
					_create_transient_effect_icon(property.visual, turns_remaining))


func _create_transient_effect_icon(texture: Texture2D,
		turns_remaining: int) -> Control:
	var icon_slot: Control = Control.new()
	icon_slot.custom_minimum_size = Vector2(48, 48)
	icon_slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var icon: TextureRect = TextureRect.new()
	icon.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	icon.texture = texture
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon_slot.add_child(icon)
	var duration: Label = Label.new()
	duration.text = str(turns_remaining)
	duration.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	duration.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	duration.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	duration.offset_left = -28
	duration.offset_top = -20
	duration.offset_right = 0
	duration.offset_bottom = 0
	duration.add_theme_color_override("font_color", Color.WHITE)
	duration.add_theme_color_override("font_outline_color", Color.BLACK)
	duration.add_theme_constant_override("outline_size", 3)
	duration.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon_slot.add_child(duration)
	return icon_slot


## Shows one tinted icon per affliction the active entity carries, skipping
## afflictions without a visual. The bar hides itself while it is empty.
func set_afflictions(afflictions: Array[AfflictionData]) -> void:
	for child: Node in affliction_bar.get_children():
		affliction_bar.remove_child(child)
		child.queue_free()
	for affliction: AfflictionData in afflictions:
		if not affliction or not affliction.visual:
			continue
		affliction_bar.add_child(_create_affliction_icon(affliction))
	affliction_bar.visible = affliction_bar.get_child_count() > 0


func _create_affliction_icon(affliction: AfflictionData) -> Control:
	var icon_slot: Control = Control.new()
	icon_slot.custom_minimum_size = Vector2(48, 48)
	icon_slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var icon: TextureRect = TextureRect.new()
	icon.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	icon.texture = affliction.visual
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_PASS
	icon.tooltip_text = _affliction_tooltip(affliction)
	var icon_material: ShaderMaterial = ShaderMaterial.new()
	icon_material.shader = AFFLICTION_ICON_SHADER
	icon_material.set_shader_parameter("accent_color", affliction.accent_color)
	icon.material = icon_material
	icon_slot.add_child(icon)
	return icon_slot


func _affliction_tooltip(affliction: AfflictionData) -> String:
	var display_name: String = affliction.name
	if display_name.is_empty():
		display_name = String(affliction.id).replace("_", " ").capitalize()
	if affliction.description.is_empty():
		return display_name
	return display_name + "\n" + affliction.description


## Re-reads the character sheet, for when the active entity's stats changed.
func refresh_character() -> void:
	character_panel.refresh()


func get_selected_ground_item() -> Item:
	return ground_panel.get_selected_meta() as Item


func get_selected_ground_items() -> Array[Item]:
	var result: Array[Item] = []
	var selected_index: int = ground_panel.get_selected_index()
	var rows: Array[Dictionary] = ground_panel.get_rows()
	if selected_index < 0 or selected_index >= rows.size():
		return result
	var row_items: Variant = rows[selected_index].get("items")
	if not (row_items is Array):
		return result
	for value: Variant in row_items as Array:
		if value is Item:
			result.append(value as Item)
	return result


func get_selected_inventory_item() -> Item:
	return inventory_panel.get_selected_meta() as Item


func get_selected_spell() -> SpellData:
	return grimoire_panel.get_selected_meta() as SpellData


func is_grimoire_focused() -> bool:
	return _focused_panel == grimoire_panel


## Item selected in whichever item panel currently has focus.
func get_focused_item() -> Item:
	if _focused_panel == inventory_panel:
		return get_selected_inventory_item()
	if _focused_panel == ground_panel:
		return get_selected_ground_item()
	return null


func show_confirmation(title: String) -> void:
	show_choices(title, [
		{"text": "Yes", "meta": true, "items": [true], "dim": false},
		{"text": "No", "meta": false, "items": [false], "dim": false},
	], false)


func show_choices(title: String, choices: Array[Dictionary],
		include_cancel: bool = true) -> void:
	var was_open: bool = _action_open
	_action_open = true
	if not was_open:
		_previous_focused_panel = _focused_panel
	action_panel.visible = true
	action_panel.set_collapsed(false)
	action_panel.title = title
	var rows: Array[Dictionary] = choices.duplicate()
	if include_cancel and not _has_cancel_choice(rows):
		rows.append({"text": "Cancel", "meta": &"cancel", "dim": false})
	#var selected_meta: Variant = &"cancel" if include_cancel else false
	var selected_meta: Variant = false
	if include_cancel:
		selected_meta = &"cancel"
	if (was_open
			and _has_choice_meta(rows, action_panel.get_selected_meta())):
		selected_meta = action_panel.get_selected_meta()
	action_panel.set_rows(rows, selected_meta)
	_set_focus(action_panel)


func _has_cancel_choice(rows: Array[Dictionary]) -> bool:
	for row: Dictionary in rows:
		if row.get("meta") == &"cancel":
			return true
	return false


func _has_choice_meta(rows: Array[Dictionary], meta: Variant) -> bool:
	for row: Dictionary in rows:
		if row.get("meta") == meta:
			return true
	return false


func has_confirmation() -> bool:
	return _action_open


## Whether the modal info panel is currently open.
func has_info_panel() -> bool:
	return is_instance_valid(info_panel) and info_panel.is_open()


## Opens the modal with the info data a builder produced (see
## [ItemInfoBuilder.build] for items).
func show_info_data(info: Dictionary) -> void:
	if is_instance_valid(info_panel):
		info_panel.show_info_data(info)


## Opens the modal for [param item], representing [param quantity] copies
## when positive (a grouped stack's total; -1 reads the item's quantity).
func show_item_info(item: Item, quantity: int = -1) -> void:
	if not is_instance_valid(item):
		return
	show_info_data(ItemInfoBuilder.build(item, quantity))


## Opens the modal for [param terrain], previewing its tile from
## [param tile_set] (the tile currently shown on the inspected cell
## when [param shown_tile_source_id] is given instead) and showing any
## [param damage] already taken there.
func show_terrain_info(terrain: TerrainData, damage: int = 0,
		tile_set: TileSet = null, shown_tile_source_id: int = -1,
		shown_tile_atlas_coords: Vector2i = Vector2i.ZERO) -> void:
	if not terrain:
		return
	show_info_data(TerrainInfoBuilder.build(terrain, damage, tile_set,
			shown_tile_source_id, shown_tile_atlas_coords))


## Opens the modal for the breakable object [param target_object] (a door,
## chest, crate, ...), with no visual preview.
func show_object_info(target_object: Base) -> void:
	if not is_instance_valid(target_object):
		return
	show_info_data(ObjectInfoBuilder.build(target_object))


## Opens the modal for [param entity] with its essential current state
## (see [EntityInfoBuilder]), with no visual preview.
func show_entity_info(entity: Entity) -> void:
	if not is_instance_valid(entity):
		return
	show_info_data(EntityInfoBuilder.build(entity))


## Opens the modal showing [param _sign]'s carved message (reading it is
## free, like Info; see [SignInfoBuilder]).
func show_sign_info(_sign: Sign) -> void:
	if not is_instance_valid(_sign):
		return
	show_info_data(SignInfoBuilder.build(_sign))


## Opens the modal for [param spell], describing the effect [param viewer]
## would cast (see [SpellInfoBuilder]).
func show_spell_info(spell: SpellData, viewer: Entity = null) -> void:
	if not spell:
		return
	show_info_data(SpellInfoBuilder.build(spell, viewer))


## Opens the modal for [param skill], with [param viewer]'s level and
## tier in it when given (see [SkillInfoBuilder]).
func show_skill_info(skill: SkillData, viewer: Entity = null) -> void:
	if not skill:
		return
	show_info_data(SkillInfoBuilder.build(skill, viewer))


## Opens the modal for [param property], repeating its preformatted
## [param source_labels] when given (see [PropertyInfoBuilder]).
func show_property_info(property: PropertyData,
		source_labels: Array = []) -> void:
	if not property:
		return
	show_info_data(PropertyInfoBuilder.build(property, source_labels))


func close_info_panel() -> void:
	if is_instance_valid(info_panel):
		info_panel.close_info()


func mouse_over_panel(position: Vector2) -> bool:
	if has_info_panel():
		return true
	if _action_open and action_panel.contains_position(position):
		return true
	for panel: Control in [
			journal_panel, character_panel, grimoire_panel, inventory_panel,
			ground_panel, party_panel]:
		if panel.visible and panel.get_global_rect().has_point(position):
			return true
	return false


func get_selected_choice() -> Variant:
	return action_panel.get_selected_meta()


func dismiss_confirmation() -> void:
	if not _action_open:
		return
	_action_open = false
	action_panel.visible = false
	action_panel.title = "Action"
	_set_focus(_previous_focused_panel if _previous_focused_panel else inventory_panel)
	_previous_focused_panel = null


## Consumes HUD-related input. Returns [code]true[/code] when the event must not
## reach gameplay.
func handle_input(event: InputEvent) -> bool:
	if has_info_panel():
		# Modal: escape closes, up/down scroll, everything else (panel
		# toggles, tabs, navigation) is blocked from reaching gameplay.
		if event.is_action_pressed(&"escape"):
			close_info_panel()
		elif event.is_action_pressed(&"up"):
			info_panel.scroll_content(-1)
		elif event.is_action_pressed(&"down"):
			info_panel.scroll_content(1)
		return true
	if event.is_action_pressed(&"toggle_inventory"):
		inventory_panel.toggle_collapsed()
		return true
	if event.is_action_pressed(&"toggle_ground"):
		ground_panel.toggle_collapsed()
		return true
	if event.is_action_pressed(&"toggle_journal"):
		journal_panel.toggle_collapsed()
		return true
	if event.is_action_pressed(&"toggle_entity"):
		character_panel.toggle_collapsed()
		return true
	if event.is_action_pressed(&"toggle_grimoire"):
		grimoire_panel.toggle_collapsed()
		return true
	if event.is_action_pressed(&"toggle_party"):
		party_panel.toggle_collapsed()
		return true
	if _focused_panel == party_panel and event.is_action_pressed(&"interact"):
		var party_member: Entity = get_selected_party_member()
		if party_member:
			party_member_requested.emit(party_member)
		return true
	if character_panel.handle_tab_input(event):
		return true
	# The modal Action panel captures every direction: up/down (and their
	# diagonals) cycle its rows, left/right are swallowed. No modifier
	# is needed; the side panels below keep theirs, so the directions
	# still walk the player while no panel is open.
	if _action_open:
		for action: StringName in MOVE_ACTIONS:
			if event.is_action_pressed(action):
				if (action == &"up" or action == &"up_left"
						or action == &"up_right"):
					action_panel.select_previous()
				elif (action == &"down" or action == &"down_left"
						or action == &"down_right"):
					action_panel.select_next()
				return true
	if not Input.is_action_pressed(&"inventory_modifier"):
		return false
	for action: StringName in MOVE_ACTIONS:
		if event.is_action_pressed(action):
			_handle_navigation(action)
			return true
	return false


func _handle_navigation(action: StringName) -> void:
	match action:
		&"up", &"down":
			_scroll_or_select(action)
		&"left", &"right":
			_cycle_panel_focus(-1 if action == &"left" else 1)


func _scroll_or_select(action: StringName) -> void:
	var direction: int = -1 if action == &"up" else 1
	if _focused_panel is HudPanel:
		var panel: HudPanel = _focused_panel as HudPanel
		if panel.is_collapsed():
			panel.set_collapsed(false)
			return
		if panel.selectable:
			if direction < 0:
				panel.select_previous()
			else:
				panel.select_next()
			return
	elif _focused_panel is HudCharacterPanel:
		var character: HudCharacterPanel = _focused_panel as HudCharacterPanel
		if character.is_collapsed():
			character.set_collapsed(false)
			return
		character.scroll_content(direction)
		return
	if _focused_panel is HudPanel:
		(_focused_panel as HudPanel).scroll_content(direction)


func _cycle_panel_focus(direction: int) -> void:
	if _panel_focus_order.is_empty():
		return
	var current_index: int = _panel_focus_order.find(_focused_panel)
	if current_index < 0:
		current_index = _panel_focus_order.find(inventory_panel)
	_set_focus(_panel_focus_order[posmod(current_index + direction,
			_panel_focus_order.size())])


func _set_focus(panel: Control) -> void:
	if is_instance_valid(_focused_panel):
		_set_panel_focus_style(_focused_panel, false)
	_focused_panel = panel
	_set_panel_focus_style(_focused_panel, true)


func _set_panel_focus_style(panel: Control, focused: bool) -> void:
	if panel is HudPanel:
		(panel as HudPanel).set_focused(focused)
	elif panel is HudCharacterPanel:
		(panel as HudCharacterPanel).set_focused(focused)


func _scroll_panel_at(position: Vector2) -> Control:
	for panel: Control in _panel_focus_order:
		if not panel.visible or _is_panel_collapsed(panel):
			continue
		if panel.get_global_rect().has_point(position):
			return panel
	if _action_open and action_panel.get_global_rect().has_point(position):
		return action_panel
	return null


func _is_panel_collapsed(panel: Control) -> bool:
	if panel is HudPanel:
		return (panel as HudPanel).is_collapsed()
	if panel is HudCharacterPanel:
		return (panel as HudCharacterPanel).is_collapsed()
	return false


func _scroll_panel_content(panel: Control, direction: int) -> void:
	if panel is HudPanel:
		(panel as HudPanel).scroll_content(direction)
	elif panel is HudCharacterPanel:
		(panel as HudCharacterPanel).scroll_content(direction)


func _get_body_parts(entity: Entity) -> Array[AnatomyData]:
	var body_parts: Array[AnatomyData] = []
	if not is_instance_valid(entity) or not (entity.data is EntityData):
		return body_parts
	if not (entity.data as EntityData).race:
		return body_parts
	var body: BodyData = entity.get_body()
	if body:
		body_parts = body.anatomy
	return body_parts


## A body-part slot row; see [HudItemRows.make_equipped_row].
func _make_equipped_row(item: Item, body_part_name: String = "",
		items: Array[Item] = [], viewer: Entity = null) -> Dictionary:
	return HudItemRows.make_equipped_row(item, body_part_name, items, viewer)


func _make_group_row(group: Dictionary,
		viewer: Entity = null) -> Dictionary:
	return HudItemRows.make_group_row(group, viewer)


## Groups items into stacks; see [HudItemRows.group_items].
func _group_items(items: Array[Item], exclude: Array[Item],
		skip_equipped: bool) -> Array[Dictionary]:
	return HudItemRows.group_items(items, exclude, skip_equipped)


func _is_same_stack(group: Dictionary, item: Item) -> bool:
	return HudItemRows.is_same_stack(group, item)


func _get_weight(item: Item) -> float:
	return HudItemRows.get_weight(item)


## Mystic modifiers are shown after the count, but only once the party has
## learned them. Unknown items reveal nothing; see
## [HudItemRows.modifier_suffix].
func _modifier_suffix(item: Item) -> String:
	return HudItemRows.modifier_suffix(item)


func _sort_items_by_name(a: Item, b: Item) -> bool:
	return HudItemRows.sort_items_by_name(a, b)


func _refresh_journal() -> void:
	var rows: Array[Dictionary] = []
	for index: int in Journal.entries.size():
		rows.append(_make_journal_row(index))
	journal_panel.set_rows(rows)
	journal_panel.scroll_to_bottom()


func _make_journal_row(index: int) -> Dictionary:
	var entry: String = Journal.entries[index]
	var rich_entry: String = Journal.rich_entries[index]
	return {
		"text": rich_entry,
		"bbcode": rich_entry != entry,
		"suffix": "",
		"meta": null,
		"dim": false,
	}


func _on_journal_entry_added(_text: String) -> void:
	var last_index: int = Journal.entries.size() - 1
	if last_index < 0:
		return
	journal_panel.append_row(_make_journal_row(last_index), Journal.MAX_ENTRIES)
	journal_panel.scroll_to_bottom()
	if journal_panel.is_collapsed():
		_journal_has_unread_entries = true
	_update_journal_halo()


func _on_journal_cleared() -> void:
	_journal_has_unread_entries = false
	journal_panel.set_rows([])
	_update_journal_halo()


func _on_inventory_selection_changed(_index: int, meta: Variant) -> void:
	if meta is Item:
		inventory_selection_changed.emit(meta as Item)
