class_name Universe
extends Node2D

## Direction actions, in the order [method _action_for_event] checks them.
const MOVE_ACTIONS: Array[StringName] = [
	&"up", &"up_right", &"right", &"down_right",
	&"down", &"down_left", &"left", &"up_left",
]
## Actions that end a held move when pressed, either because they consume the
## turn (switch, wait, take, drop, equip) or because the HUD uses them.
const INTERRUPT_ACTIONS: Array[StringName] = [
	&"switch_player_entity", &"wait", &"take", &"drop", &"read", &"interact",
	&"toggle_inventory", &"toggle_ground", &"toggle_journal",
	&"toggle_entity", &"toggle_grimoire",
	&"character_tab_previous", &"character_tab_next",
	&"use_stairs",
]
const LEVELS_DIR: String = "res://resources/levels/"
## Refused steps a blind click-to-move may learn from and replan around
## before giving up, so a route that keeps failing can never loop forever.
const PATH_MOVE_TOUCH_RETRY_LIMIT: int = 16

@export var current_player_entity: Entity = null:
	set(v):
		current_player_entity = v
		Journal.speaker = v
		if current_player_entity:
			if follow_camera:
				follow_camera.target = current_player_entity
			player_entity_changed.emit()
@export var party: Array[Entity] = []
@export var initial_level: LevelData = null

var follow_camera: FollowCamera = null
var active_level: Level = null
var levels: Dictionary[StringName, Level] = {}
var _next_level_slot: int = 0
## Most recently created universe, so entities that are not descendants of
## it (for example in tests) can still resolve their universe. Ancestry
## always wins over this fallback; see [method of].
static var _instance: Universe = null

var current_filter: Control = null
var filter_list: Array[Control] = []
var _input_disabled: bool = false
## Direction the player is holding down, if any. Driven from [method _process].
var held_move: HeldMove = null
## Entity whose [signal Entity.stats_changed] currently drives the inventory
## footer. Tracked so switching the active player reconnects exactly once.
var _stats_entity: Entity = null
var environment_system: EnvironmentSystem = null
var volatile_system: VolatileSystem = null
enum ConfirmationKind {
	NONE,
	ATTACK,
	STAIRS,
	TELEPORT_PAD,
	HAZARD,
	LOCK,
	BREAK,
	TERRAIN_BREAK,
	INTERACTION,
	EQUIP_SLOT,
	ITEM_ACTION,
	SCROLL_TARGET,
}

enum PathMoveKind {
	TILE,
	BUMP,
	INTERACTION,
	HAZARD,
	PUSH,
	TAKE_ITEMS,
	STAIRS,
	TELEPORT_PAD,
}

var _confirmation_kind: ConfirmationKind = ConfirmationKind.NONE
var _confirmation_payload: Dictionary = {}
var _path_move_active: bool = false
var _path_move_actor: Entity = null
var _path_move_kind: PathMoveKind = PathMoveKind.TILE
var _path_move_destination: Vector2i = Vector2i.ZERO
var _path_move_target: Base = null
var _path_move_target_origin: Vector2i = Vector2i.ZERO
var _path_move_direction: Vector2i = Vector2i.ZERO
var _path_move_cooldown: float = 0.0
var _path_move_finishing_action: bool = false
var _path_move_touch_retries: int = 0
var _path_visible_hostiles: Array[Entity] = []
## Stack identities (see [method Entity.make_item_stack_identity]) queued by
## a TAKE_ITEMS path move, never item nodes: a ground stack node can be
## freed while the path is still travelling or taking earlier stacks (it
## merges away on take), and a freed node cannot be read back from a typed
## array without raising.
var _path_move_take_identities: Array[Dictionary] = []
var _mouse_tile_overlay: MouseTileOverlay = null
enum AimKind { RANGED, MAGIC_DIRECTION, MAGIC_CONFIRM, THROW }
var _aim_kind: AimKind = AimKind.RANGED
var _aim_source: MagicSource = null
var _ranged_active: bool = false
var _ranged_actor: Entity = null
var _ranged_valid_tiles: Dictionary[Vector2i, bool] = {}
var _ranged_overlays: Array[MouseTileOverlay] = []
## Throw aim state, reused through the ranged-mode plumbing. Valid tiles are
## actual tiles (unlike _ranged_valid_tiles' direction keys for ranged and
## magic aim); _ranged_valid_tiles still holds the eight directions so the
## keyboard gate in _unhandled_input works unchanged.
var _throw_item: Item = null
var _throw_source: StringName = &""
var _throw_valid_tiles: Dictionary[Vector2i, bool] = {}
var _throw_traces: Dictionary[Vector2i, Array] = {}
var _throw_overlays: Array[MouseTileOverlay] = []
var _suppress_left_double_click: bool = false
var _suppress_right_double_click: bool = false
var _mouse_tile_level: Level = null
var _mouse_tile: Vector2i = Vector2i.ZERO

@onready var canvas_modulate: CanvasModulate = $CanvasModulate
@onready var filters: CanvasLayer = $Filters
@onready var hud: Hud = $Hud
@onready var turn_manager: TurnManager = $TurnManager

signal player_entity_changed
signal no_player_left
signal world_secondary_clicked(tile: Vector2i, target: Base)


var board: Board:
	get:
		return active_level.board if active_level else null

var fog_of_war: FogOfWar:
	get:
		return active_level.fog_of_war if active_level else null

var board_debug_overlay: Node2D:
	get:
		return active_level.board_debug_overlay if active_level else null

var decals_node: Node2D:
	get:
		return active_level.decals_node if active_level else null

var volatiles_node: Node2D:
	get:
		return active_level.volatiles_node if active_level else null

var goals_node: Node2D:
	get:
		return active_level.goals_node if active_level else null

var items_node: Node2D:
	get:
		return active_level.items_node if active_level else null

var crates_node: Node2D:
	get:
		return active_level.crates_node if active_level else null

var entities_node: Node2D:
	get:
		return active_level.entities_node if active_level else null

var walls_node: TileMapLayer:
	get:
		return active_level.walls_node if active_level else null


func _init() -> void:
	_instance = self
	add_to_group(&"universe")


func _exit_tree() -> void:
	if _instance == self:
		_instance = null


## The universe owning [param node]: the nearest [Universe] ancestor when
## there is one (levels are children of the universe in the real game),
## otherwise the most recently created universe, otherwise null.
static func of(node: Node) -> Universe:
	var ancestor_node: Node = node
	while is_instance_valid(ancestor_node):
		if ancestor_node is Universe:
			return ancestor_node as Universe
		ancestor_node = ancestor_node.get_parent()
	if is_instance_valid(_instance):
		return _instance
	return null


## Whether [param entity] may show feedback to the player: it is playable,
## or it sits in the active level on a tile the current player can see and
## at least one living party member (the current player included) can see
## it. Playable entities in a non-active level never show. Entities outside
## the active level, in fog, or unseen (invisible without see-invisible
## or touch-sense) return false.
func is_entity_visible_to_party(entity: Entity) -> bool:
	if not is_instance_valid(entity):
		return false
	var entity_level: Level = Level.of(entity)
	if not entity_level:
		return false
	if is_instance_valid(active_level) and entity_level != active_level:
		return false
	if entity.is_playable:
		return true
	var observers: Array[Entity] = []
	if is_instance_valid(current_player_entity):
		observers.append(current_player_entity)
	for member: Entity in party:
		if is_instance_valid(member) and not observers.has(member):
			observers.append(member)
	var sight_source: Entity = null
	for observer: Entity in observers:
		if (is_instance_valid(observer) and not observer.is_dead
				and Level.of(observer) == entity_level):
			sight_source = observer
			break
	if not sight_source:
		return false
	var resolved_perception: Perception = _party_perception(entity_level)
	if not resolved_perception.is_origin_in_visible_tiles(sight_source, entity):
		return false
	for observer: Entity in observers:
		if (not is_instance_valid(observer) or observer == entity
				or observer.is_dead or Level.of(observer) != entity_level):
			continue
		if resolved_perception.can_see(observer, entity):
			return true
	return false


## The perception used for party visibility: the turn manager's when it
## exists, otherwise a throwaway one bound to [param entity_level]'s board.
## [Perception] resolves each entity's own board first, so a stale bound
## board is harmless.
func _party_perception(entity_level: Level) -> Perception:
	if is_instance_valid(turn_manager) and turn_manager.perception:
		return turn_manager.perception
	return Perception.new(entity_level.board if entity_level else null)


func get_or_create_level(level_data: LevelData) -> Level:
	if not level_data:
		push_warning("Universe has no initial LevelData.")
		return null
	if levels.has(level_data.id):
		var existing: Level = levels[level_data.id]
		if not existing.is_inside_tree():
			existing.visible = (
					is_level_live(existing) and existing == active_level)
			add_child(existing)
		existing.ensure_references()
		existing.setup(self)
		return existing
	if level_data.scene_path.is_empty():
		push_warning("LevelData %s has no scene_path." % level_data.id)
		return null
	var packed: PackedScene = load(level_data.scene_path) as PackedScene
	if not packed:
		push_warning("Could not load level scene: %s" % level_data.scene_path)
		return null
	var level: Level = packed.instantiate() as Level
	if not level:
		push_warning("Level scene is not a Level: %s" % level_data.scene_path)
		return null
	level.position = Vector2(_next_level_slot * 200000.0, 0.0)
	level.visible = false
	_next_level_slot += 1
	levels[level_data.id] = level
	add_child(level)
	level.ensure_references()
	level.setup(self)
	return level


func get_live_levels() -> Array[Level]:
	var result: Array[Level] = []
	for level_value: Variant in levels.values():
		var level: Level = level_value as Level
		if is_instance_valid(level) and level.is_inside_tree() and is_level_live(level):
			result.append(level)
	return result


func get_live_actors() -> Array[Entity]:
	var result: Array[Entity] = []
	for level: Level in get_live_levels():
		result.append_array(level.get_actors())
	return result


func is_level_live(level: Level) -> bool:
	return is_instance_valid(level) and _has_living_party_member(level)


func _ready() -> void:
	environment_system = EnvironmentSystem.new()
	environment_system.name = "EnvironmentSystem"
	add_child(environment_system)
	environment_system.setup(self)
	volatile_system = VolatileSystem.new()
	volatile_system.name = "VolatileSystem"
	add_child(volatile_system)
	volatile_system.setup(self)
	held_move = HeldMove.new()
	_mouse_tile_overlay = MouseTileOverlay.new()
	_mouse_tile_overlay.name = "MouseTileOverlay"
	_mouse_tile_overlay.z_index = 100
	_mouse_tile_overlay.visible = false
	add_child(_mouse_tile_overlay)
	# Nine: the eight neighbour tiles plus the caster's own tile, which a
	# MAGIC_DIRECTION aim can also target (self).
	for index: int in range(9):
		var ranged_overlay: MouseTileOverlay = MouseTileOverlay.new()
		ranged_overlay.name = "RangedTileOverlay%d" % index
		ranged_overlay.z_index = 101
		ranged_overlay.overlay_color = Color(0.95, 0.18, 0.18, 0.82)
		ranged_overlay.visible = false
		add_child(ranged_overlay)
		_ranged_overlays.append(ranged_overlay)
	follow_camera = Helper.find_control(self, "FollowCamera")
	hud.camera_recenter_requested.connect(_on_camera_recenter_requested)
	hud.wait_requested.connect(_on_wait_requested)
	if follow_camera:
		follow_camera.detached_changed.connect(hud.set_camera_detached)
	active_level = get_or_create_level(initial_level)
	if active_level:
		party = active_level.party_members.duplicate()
		current_player_entity = active_level.starting_player
	if not current_player_entity:
		push_warning("No player entity!")
	if not party or party.is_empty():
		push_warning("No player party!")
	if not follow_camera:
		push_warning("No FollowCamera!")
	hud.inventory_selection_changed.connect(_on_inventory_selection_changed)
	hud.inventory_item_activated.connect(_on_inventory_item_activated)
	hud.spell_activated.connect(_activate_spell)
	hud.ground_items_activated.connect(_on_ground_items_activated)
	hud.item_menu_requested.connect(_on_item_menu_requested)
	hud.choice_activated.connect(_on_choice_activated)
	hud.info_dismissed_by_click.connect(_on_info_dismissed_by_click)
	world_secondary_clicked.connect(_on_world_secondary_clicked)
	Journal.speaker = current_player_entity
	AudioManager.set_listener_target(current_player_entity)
	if fog_of_war:
		fog_of_war.visible = true
	if canvas_modulate:
		canvas_modulate.visible = false
	if filters:
		filters.visible = true
		for filter in filters.get_children():
			filter_list.append(filter)
			if filter.visible:
				current_filter = filter
		filter_list.append(null)
	_update_inventory()
	_update_ground()
	_update_character()
	_connect_stats(current_player_entity)
	_dispel_fog_of_war()
	if fog_of_war:
		fog_of_war.refresh()
	for entity in party:
		entity.is_playable = true
		entity.team = Helper.EntityTeam.FRIEND
		entity.inventory_changed.connect(_on_inventory_changed.bind(entity))
		entity.encumbrance_changed.connect(_on_encumbrance_changed.bind(entity))
	follow_camera.target = current_player_entity
	MusicPlayer.play_music(Helper.FOREBODING_THEME, true)
	turn_manager.setup(self)
	turn_manager.player_action_performed.connect(_on_player_action_performed)
	turn_manager.actions.attack_confirmation_requested.connect(
			_on_attack_confirmation_requested)
	turn_manager.actions.stairs_confirmation_requested.connect(
			_on_stairs_confirmation_requested)
	turn_manager.actions.teleport_pad_confirmation_requested.connect(
			_on_teleport_pad_confirmation_requested)
	turn_manager.actions.hazard_confirmation_requested.connect(
			_on_hazard_confirmation_requested)
	turn_manager.actions.lock_confirmation_requested.connect(
			_on_lock_confirmation_requested)
	turn_manager.actions.break_confirmation_requested.connect(
			_on_break_confirmation_requested)
	turn_manager.actions.terrain_break_confirmation_requested.connect(
			_on_terrain_break_confirmation_requested)
	turn_manager.actions.interaction_choices_requested.connect(
			_on_interaction_choices_requested)
	turn_manager.actions.scroll_target_requested.connect(
			_on_scroll_target_requested)
	_refresh_live_levels()
	# Let the scene finish becoming ready first: brains initialize their
	# behavior trees against the scene root when it is ready.
	turn_manager.start.call_deferred()
	for member: Entity in party:
		if is_instance_valid(member):
			Journal.entered_dungeon(member)


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("debug_toggle_music"):
		#audio
		return
	if event.is_action_pressed("debug_toggle_canvas_modulate"):
		if not canvas_modulate:
			return
		canvas_modulate.visible = !canvas_modulate.visible
	if event.is_action_pressed("debug_cycle_filters"):
		if not filters:
			return
		if not filter_list:
			return
		if current_filter is Control:
			current_filter.visible = false
		var filter_index: int = filter_list.find(current_filter)
		if filter_index < filter_list.size() - 1:
			current_filter = filter_list.get(filter_index + 1)
		else:
			current_filter = filter_list.front()
		if current_filter:
			current_filter.visible = true
	if event.is_action_pressed("debug_toggle_board"):
		if not board_debug_overlay:
			return
		board_debug_overlay.visible = not board_debug_overlay.visible
		if board_debug_overlay.visible:
			board_debug_overlay.queue_redraw()
	if event.is_action_pressed("debug_toggle_turn_delay"):
		if not turn_manager:
			return
		turn_manager.instant = not turn_manager.instant


## Repeats a held direction once per action. The first press is handled in
## [method _unhandled_input]; this only drives the repeats.
func _process(delta: float) -> void:
	if Engine.is_editor_hint():
		return
	_validate_ranged_mode()
	_update_mouse_tile_overlay()
	_update_ranged_overlays()
	if held_move and held_move.active:
		_process_held_move(delta)
	if _path_move_active:
		_process_path_move(delta)


func _process_held_move(delta: float) -> void:
	if hud and (hud.has_confirmation() or hud.has_info_panel()):
		_cancel_held_move()
		return
	var actor: Entity = held_move.actor
	if (_input_disabled
			or not Input.is_action_pressed(held_move.action)
			or not is_instance_valid(actor)
			or actor.is_dead):
		_cancel_held_move()
		return
	if not turn_manager or not turn_manager.is_player_turn():
		held_move.cooldown = maxf(0.0, held_move.cooldown - delta)
		return
	if turn_manager.get_current_actor() != actor:
		_cancel_held_move()
		return
	held_move.cooldown -= delta
	if held_move.cooldown > 0.0:
		return
	var dir: Vector2i = _direction_from_action(held_move.action)
	if dir == Vector2i.ZERO:
		_cancel_held_move()
		return
	turn_manager.actions.bump(actor, dir)
	if not turn_manager.actions.has_acted():
		_cancel_held_move()
		return
	var killed: bool = turn_manager.actions.last_attack_killed
	var redirected: bool = turn_manager.actions.last_move_redirected
	turn_manager.on_player_action()
	if killed or redirected:
		_cancel_held_move()
		return
	held_move.cooldown = HeldMove.REPEAT_INTERVAL


func _unhandled_input(event: InputEvent) -> void:
	# The info modal blocks every event; the HUD decides what still works
	# (escape, scrolling). Real events are usually consumed earlier in
	# Hud._input, so this also covers direct calls.
	if hud and hud.has_info_panel():
		hud.handle_input(event)
		get_viewport().set_input_as_handled()
		return
	# Escape cancels the topmost UI (action panel, then aim mode) instead
	# of falling through to the quit autoload.
	if event.is_action_pressed(&"escape") and handle_escape():
		get_viewport().set_input_as_handled()
		return
	if _input_disabled:
		return
	if event.is_action_pressed(&"toggle_ranged"):
		if _ranged_active:
			_exit_ranged_mode()
		else:
			_enter_ranged_mode()
		get_viewport().set_input_as_handled()
		return
	if _ranged_active:
		if hud.has_confirmation():
			_exit_ranged_mode()
		if event is InputEventMouseButton:
			var ranged_mouse: InputEventMouseButton = event as InputEventMouseButton
			if ranged_mouse.pressed:
				if ranged_mouse.button_index == MOUSE_BUTTON_RIGHT:
					_exit_ranged_mode()
					get_viewport().set_input_as_handled()
					return
				if ranged_mouse.button_index == MOUSE_BUTTON_LEFT:
					if ranged_mouse.double_click and _suppress_left_double_click:
						_suppress_left_double_click = false
						get_viewport().set_input_as_handled()
						return
					var clicked_ranged_tile: Vector2i = _world_tile_at_cursor()
					_handle_ranged_click(clicked_ranged_tile)
					get_viewport().set_input_as_handled()
					return
		var ranged_action: StringName = _action_for_event(event)
		if ranged_action != &"":
			var ranged_direction: Vector2i = _direction_from_action(ranged_action)
			if (_aim_kind != AimKind.MAGIC_CONFIRM
					and _ranged_valid_tiles.has(ranged_direction)):
				_fire_ranged_direction(ranged_direction)
			get_viewport().set_input_as_handled()
			return
		if ((_aim_kind == AimKind.MAGIC_CONFIRM
				or _aim_kind == AimKind.MAGIC_DIRECTION)
				and event.is_action_pressed(&"interact")):
			_confirm_magic()
			get_viewport().set_input_as_handled()
			return
		if _ranged_command_pressed(event):
			_exit_ranged_mode()
	if event.is_action_pressed(&"wait") and _path_move_active:
		_cancel_held_move()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseButton:
		var mouse_event: InputEventMouseButton = event as InputEventMouseButton
		# A fresh single press starts a new gesture, so stale suppressions
		# from an older dismissal no longer apply. The second press of the
		# dismissing click arrives flagged double_click and is caught by
		# the checks below instead.
		if (mouse_event.pressed and not mouse_event.double_click
				and (mouse_event.button_index == MOUSE_BUTTON_LEFT
						or mouse_event.button_index == MOUSE_BUTTON_RIGHT)):
			_suppress_left_double_click = false
			_suppress_right_double_click = false
		if (mouse_event.pressed
				and mouse_event.button_index == MOUSE_BUTTON_LEFT
				and mouse_event.double_click
				and _suppress_left_double_click):
			_suppress_left_double_click = false
			get_viewport().set_input_as_handled()
			return
		if (mouse_event.pressed
				and mouse_event.button_index == MOUSE_BUTTON_RIGHT
				and mouse_event.double_click
				and _suppress_right_double_click):
			_suppress_right_double_click = false
			get_viewport().set_input_as_handled()
			return
		if (mouse_event.pressed
				and mouse_event.button_index == MOUSE_BUTTON_LEFT
				and mouse_event.double_click):
			_handle_world_double_click(_world_tile_at_cursor())
			get_viewport().set_input_as_handled()
			return
		if (mouse_event.pressed
				and (mouse_event.button_index == MOUSE_BUTTON_LEFT
						or mouse_event.button_index == MOUSE_BUTTON_RIGHT)):
			if hud.has_confirmation():
				# A right double-click on the player's own tile enters ranged
				# mode. Its first press opens the underfoot stairs/pad panel,
				# so that panel (and only that kind) must not swallow the
				# second press here. Other confirmation kinds keep their
				# usual behaviour.
				var right_double_click_own_tile: bool = (
						mouse_event.button_index == MOUSE_BUTTON_RIGHT
						and mouse_event.double_click
						and (_confirmation_kind == ConfirmationKind.STAIRS
								or _confirmation_kind == ConfirmationKind.TELEPORT_PAD)
						and is_instance_valid(current_player_entity)
						and board
						and board.get_origin(current_player_entity)
								== _world_tile_at_cursor())
				if right_double_click_own_tile:
					_dismiss_confirmation()
					_enter_ranged_mode()
				elif mouse_event.button_index == MOUSE_BUTTON_LEFT:
					_dismiss_confirmation()
				get_viewport().set_input_as_handled()
				return
			if mouse_event.button_index == MOUSE_BUTTON_LEFT:
				if _path_move_active:
					_cancel_held_move()
				else:
					_start_path_move(_world_tile_at_cursor())
			else:
				var clicked_tile: Vector2i = _world_tile_at_cursor()
				if (is_instance_valid(current_player_entity)
						and board
						and board.get_origin(current_player_entity) == clicked_tile):
					if mouse_event.double_click:
						_enter_ranged_mode()
					else:
						_open_underfoot_confirmation()
					get_viewport().set_input_as_handled()
					return
				var clicked_target: Base = _visible_entity_at(clicked_tile)
				if not clicked_target:
					clicked_target = _first_visible_interaction_target_at(
							clicked_tile)
				if not clicked_target:
					clicked_target = _first_visible_element_at(clicked_tile)
				world_secondary_clicked.emit(
						clicked_tile, clicked_target)
			get_viewport().set_input_as_handled()
			return
	# Any direction (which starts its own hold below) or turn/HUD action ends
	# the current hold before it is handled.
	if _hold_interrupted_by(event):
		_cancel_held_move()
	if hud.has_confirmation():
		if event.is_action_pressed(&"interact"):
			_resolve_confirmation()
			get_viewport().set_input_as_handled()
			return
		var keep_interaction_open: bool = (
				_confirmation_kind == ConfirmationKind.INTERACTION
				and event.is_action_pressed(&"toggle_inventory"))
		if _confirmation_should_dismiss(event) and not keep_interaction_open:
			var underfoot_confirmation: bool = (
					_confirmation_kind == ConfirmationKind.STAIRS
					or _confirmation_kind == ConfirmationKind.TELEPORT_PAD)
			_dismiss_confirmation()
			if underfoot_confirmation and event.is_action_pressed(&"use_stairs"):
				# Pressing the key again dismisses the panel instead of
				# reopening it below.
				get_viewport().set_input_as_handled()
				return
	if hud.handle_input(event):
		get_viewport().set_input_as_handled()
		return
	if not current_player_entity:
		return
	if not turn_manager or not turn_manager.is_player_turn():
		return
	if event.is_action_pressed("switch_player_entity"):
		turn_manager.cycle_player()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("wait"):
		turn_manager.request_wait()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed(&"read"):
		var item: Item = hud.get_focused_item()
		if turn_manager.actions.read(current_player_entity, item):
			turn_manager.on_player_action()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("take"):
		_take_item()
		turn_manager.on_player_action()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("drop"):
		var dropped: Item = current_player_entity.current_inventory_item
		if dropped:
			turn_manager.actions.drop(current_player_entity, dropped)
			turn_manager.on_player_action()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed(&"use_stairs"):
		_open_underfoot_confirmation()
		get_viewport().set_input_as_handled()
		return
	# The contextual interact action drinks from flasks or equips items.
	# While the Grimoire panel has focus it casts the selected spell instead.
	if event.is_action_pressed("interact"):
		if hud and hud.is_grimoire_focused():
			var selected_spell: SpellData = hud.get_selected_spell()
			if selected_spell:
				_activate_spell(selected_spell)
			get_viewport().set_input_as_handled()
			return
		var item: Item = current_player_entity.current_inventory_item
		if not item:
			return
		if item is GlassFlask:
			if turn_manager.actions.drink(current_player_entity, item):
				turn_manager.on_player_action()
		else:
			_request_equip(current_player_entity, item)
		get_viewport().set_input_as_handled()
		return
	
	var move_action: StringName = _action_for_event(event)
	if move_action == &"":
		return
	# Capture the actor before acting: resolving the turn may switch the active
	# player, but the hold belongs to whoever performed this first step.
	var actor: Entity = current_player_entity
	turn_manager.actions.bump(actor, _direction_from_action(move_action))
	if hud.has_confirmation():
		get_viewport().set_input_as_handled()
		return
	# Read the flag before resolving the turn, which resets it.
	if not turn_manager.actions.has_acted():
		return
	var killed: bool = turn_manager.actions.last_attack_killed
	var redirected: bool = turn_manager.actions.last_move_redirected
	turn_manager.on_player_action()
	if not killed and not redirected:
		held_move.start(move_action, actor)
	get_viewport().set_input_as_handled()


## The direction action [param event] presses, or an empty name.
func _action_for_event(event: InputEvent) -> StringName:
	for action: StringName in MOVE_ACTIONS:
		if event.is_action_pressed(action):
			return action
	return &""


func _direction_from_action(action: StringName) -> Vector2i:
	match action:
		&"up":
			return Vector2i.UP
		&"up_right":
			return Vector2i(1, -1)
		&"right":
			return Vector2i.RIGHT
		&"down_right":
			return Vector2i(1, 1)
		&"down":
			return Vector2i.DOWN
		&"down_left":
			return Vector2i(-1, 1)
		&"left":
			return Vector2i.LEFT
		&"up_left":
			return Vector2i(-1, -1)
	return Vector2i.ZERO


func _hold_interrupted_by(event: InputEvent) -> bool:
	for action: StringName in MOVE_ACTIONS:
		if event.is_action_pressed(action):
			return true
	for action: StringName in INTERRUPT_ACTIONS:
		if event.is_action_pressed(action):
			return true
	return false


func _cancel_held_move() -> void:
	if held_move:
		held_move.cancel()
	_cancel_path_move()


func _cancel_path_move() -> void:
	if (is_instance_valid(_path_move_actor)
			and _path_move_actor.damaged.is_connected(_on_path_actor_damaged)):
		_path_move_actor.damaged.disconnect(_on_path_actor_damaged)
	_path_move_active = false
	_path_move_actor = null
	_path_move_kind = PathMoveKind.TILE
	_path_move_destination = Vector2i.ZERO
	_path_move_target = null
	_path_move_target_origin = Vector2i.ZERO
	_path_move_direction = Vector2i.ZERO
	_path_move_cooldown = 0.0
	_path_move_finishing_action = false
	_path_move_touch_retries = 0
	_path_visible_hostiles.clear()
	_path_move_take_identities.clear()


## Whether the player is being moved automatically, by a click-to-move path
## or a held direction. [TurnManager] uses this to shorten CPU pacing so
## automated steps are not separated by full enemy-turn waits.
func is_automated_move_active() -> bool:
	return _path_move_active or (held_move != null and held_move.active)


func _on_camera_recenter_requested() -> void:
	if follow_camera and is_instance_valid(current_player_entity):
		follow_camera.target = current_player_entity


## Waits for the active entity, as pressing [code]wait[/code] (Space) does.
## While a click-to-move path is running the press only cancels it, again as
## Space does, instead of spending the turn.
func _on_wait_requested() -> void:
	if _input_disabled:
		return
	if hud and hud.has_info_panel():
		return
	if _ranged_active:
		_exit_ranged_mode()
	if _path_move_active:
		_cancel_held_move()
		return
	_cancel_held_move()
	if hud and hud.has_confirmation():
		return
	if not current_player_entity:
		return
	if not turn_manager or not turn_manager.is_player_turn():
		return
	turn_manager.request_wait()


func _on_player_action_performed(actor: Entity) -> void:
	if (follow_camera and follow_camera.detached
			and actor == current_player_entity):
		follow_camera.target = actor
	_refresh_pending_interaction_choices(actor)


func _start_path_move(
		destination: Vector2i, interaction_target: Base = null) -> void:
	if (not current_player_entity or not turn_manager
			or not turn_manager.is_player_turn()
			or turn_manager.get_current_actor() != current_player_entity
			or not board):
		return
	_cancel_held_move()
	var actor: Entity = current_player_entity
	var has_interaction_target: bool = is_instance_valid(interaction_target)
	var target: Base = (
			interaction_target if has_interaction_target
			else _first_visible_element_at(destination))
	_path_move_actor = actor
	actor.damaged.connect(_on_path_actor_damaged)
	_path_move_destination = destination
	_path_move_target = target
	_path_move_target_origin = (
			board.get_origin(target) if target else destination)
	_path_move_direction = Vector2i.ZERO
	_path_move_kind = PathMoveKind.TILE
	_path_move_touch_retries = 0
	_path_visible_hostiles.clear()
	_path_move_take_identities.clear()
	if turn_manager.perception:
		_path_visible_hostiles.append_array(
				turn_manager.perception.visible_hostiles(actor))
	if has_interaction_target:
		_path_move_kind = PathMoveKind.INTERACTION
	elif (target is Entity
			or (target and not target is Stairs and not target.walkable)):
		if target is Crate:
			_path_move_kind = PathMoveKind.PUSH
			if not _configure_push_target(actor, target as Crate):
				_cancel_path_move()
				return
		else:
			_path_move_kind = PathMoveKind.BUMP
	elif (_known_tiles_for(actor).has(destination)
			and _is_harmful_to_entity_on_tile(actor, destination)):
		_path_move_kind = PathMoveKind.HAZARD
		_path_move_target = null
	else:
		_path_move_target = null
	_path_move_cooldown = HeldMove.INITIAL_DELAY
	_path_move_active = true


func _handle_world_double_click(tile: Vector2i) -> void:
	if hud.has_confirmation():
		return
	_cancel_held_move()
	if _visible_entity_at(tile):
		_start_path_move(tile)
		return
	var items: Array[Item] = _visible_items_at(tile)
	if not items.is_empty():
		_start_path_move(tile)
		if _path_move_active:
			_path_move_kind = PathMoveKind.TAKE_ITEMS
			_path_move_target = null
			_path_move_take_identities = _item_stack_identities(
					_path_move_actor, items)
		return
	var stairs: Stairs = _visible_stairs_at(tile)
	if stairs:
		_start_path_move(tile)
		if _path_move_active:
			_path_move_kind = PathMoveKind.STAIRS
			_path_move_target = stairs
		return
	var pad: TeleportPad = _usable_teleport_pad_at(tile)
	if pad:
		_start_path_move(tile)
		if _path_move_active:
			_path_move_kind = PathMoveKind.TELEPORT_PAD
			_path_move_target = pad
		return
	if (is_instance_valid(current_player_entity) and board
			and board.get_origin(current_player_entity) == tile):
		if (turn_manager and turn_manager.is_player_turn()
				and turn_manager.get_current_actor() == current_player_entity):
			turn_manager.request_wait()
		return
	if _first_visible_element_at(tile):
		_start_path_move(tile)
		return
	_start_path_move(tile)


func _on_world_secondary_clicked(tile: Vector2i, target: Base) -> void:
	if (not is_instance_valid(current_player_entity)
			or not is_instance_valid(target)
			or not turn_manager or not turn_manager.is_player_turn()
			or turn_manager.get_current_actor() != current_player_entity):
		return
	if board and board.get_origin(current_player_entity) == tile:
		return
	if target is Entity:
		# Right-clicking another entity does nothing for now: no approach,
		# no attack prompt. It will open an Action panel in a later phase.
		return
	if target.get_interaction_choices(current_player_entity).is_empty():
		return
	_start_path_move(tile, target)


func _visible_entity_at(tile: Vector2i) -> Entity:
	if (not board or not is_instance_valid(current_player_entity)
			or (fog_of_war and not fog_of_war.is_tile_visible(tile))):
		return null
	for element: Base in board.get_elements_at(tile):
		if (not element is Entity or element == current_player_entity
				or not is_instance_valid(element)):
			continue
		var entity: Entity = element as Entity
		if (turn_manager and turn_manager.perception
				and turn_manager.perception.can_see(current_player_entity, entity)):
			return entity
	return null


func _visible_stairs_at(tile: Vector2i) -> Stairs:
	if not board or (fog_of_war and not fog_of_war.is_tile_visible(tile)):
		return null
	for element: Base in board.get_elements_at(tile):
		if (element is Stairs and element.visible and not element.concealed):
			return element as Stairs
	return null


## A teleport pad the player can explicitly use on [param tile]: visible,
## not concealed, and ready to teleport. Inactive or unlinked pads are
## plain floor and never returned.
func _usable_teleport_pad_at(tile: Vector2i) -> TeleportPad:
	if not board or (fog_of_war and not fog_of_war.is_tile_visible(tile)):
		return null
	for element: Base in board.get_elements_at(tile):
		if (element is TeleportPad and element.visible and not element.concealed
				and (element as TeleportPad).would_teleport()):
			return element as TeleportPad
	return null


## Opens the Action panel for whatever explicit-use feature (stairs first,
## then a usable teleport pad) the current player stands on, if any. Used by
## the [code]use_stairs[/code] key and a single right-click on the player's
## own tile.
func _open_underfoot_confirmation() -> void:
	if (not is_instance_valid(current_player_entity) or not turn_manager
			or not turn_manager.actions or not turn_manager.is_player_turn()
			or turn_manager.get_current_actor() != current_player_entity):
		return
	var stairs: Stairs = _stairs_at(current_player_entity)
	if stairs:
		turn_manager.actions.request_stairs_confirmation(
				current_player_entity, stairs)
		return
	if not board:
		return
	var pad: TeleportPad = _usable_teleport_pad_at(
			board.get_origin(current_player_entity))
	if pad:
		turn_manager.actions.request_teleport_pad_confirmation(
				current_player_entity, pad)


func _visible_items_at(tile: Vector2i) -> Array[Item]:
	var items: Array[Item] = []
	if not board or (fog_of_war and not fog_of_war.is_tile_visible(tile)):
		return items
	for element: Base in board.get_elements_at(tile):
		if not element is Item or not element.visible or element.concealed:
			continue
		var item: Item = element as Item
		if item.get_item_data() is ItemData:
			items.append(item)
	return items


func _first_visible_interaction_target_at(tile: Vector2i) -> Base:
	if (not board or not is_instance_valid(current_player_entity)
			or (fog_of_war and not fog_of_war.is_tile_visible(tile))):
		return null
	for element: Base in board.get_elements_at(tile):
		if (not is_instance_valid(element)
				or element == current_player_entity
				or not element.visible or element.concealed):
			continue
		if element is Door and (element as Door).is_concealed_by_wall():
			continue
		if not element.get_interaction_choices(current_player_entity).is_empty():
			return element
	return null


## One identity per distinct stack among [param items], in first-seen
## order. Identities rather than representative nodes so the queue stays
## readable after a ground stack is freed meanwhile (see
## [_path_move_take_identities]); unique items such as wands share one
## identity per kind and are still taken one per turn, because the take
## loop rechecks whether the identity remains on the ground.
func _item_stack_identities(actor: Entity, items: Array[Item]) -> Array[Dictionary]:
	var identities: Array[Dictionary] = []
	if not is_instance_valid(actor):
		return identities
	for item: Item in items:
		var already_queued: bool = false
		for identity: Dictionary in identities:
			if actor.item_matches_stack_identity(item, identity):
				already_queued = true
				break
		if already_queued:
			continue
		var identity: Dictionary = actor.make_item_stack_identity(item)
		if not identity.is_empty():
			identities.append(identity)
	return identities


func _on_path_actor_damaged(_amount: int, _source: Entity) -> void:
	_cancel_path_move()


func _configure_push_target(actor: Entity, crate: Crate) -> bool:
	var known_tiles: Dictionary[Vector2i, bool] = _known_tiles_for(actor)
	var visible_tiles: Dictionary[Vector2i, bool] = _visible_tiles_for(actor)
	var known_blocked_modes: Dictionary[Vector2i, int] = _known_blocked_modes_for()
	var path_options: PathOptions = _path_options_for(actor)
	# The stand tile is a route endpoint like any other: route around
	# avoided elements instead of exempting it.
	path_options.exempt_destination = false
	var crate_origin: Vector2i = board.get_origin(crate)
	var best_path: Array[Vector2i] = []
	var best_direction: Vector2i = Vector2i.ZERO
	var has_best: bool = false
	for direction: Vector2i in Board.NEIGHBOURS:
		var stand_tile: Vector2i = crate_origin - direction
		var push_tile: Vector2i = crate_origin + direction
		if (not known_tiles.has(stand_tile) or not known_tiles.has(push_tile)
				or not known_tiles.has(crate_origin)
				or _is_harmful_to_entity_on_tile(actor, crate_origin)):
			continue
		if (direction.x != 0 and direction.y != 0
				and (not board.can_occupy(
								actor,
								stand_tile + Vector2i(direction.x, 0),
								actor.get_move_mode())
						or not board.can_occupy(
								actor,
								stand_tile + Vector2i(0, direction.y),
								actor.get_move_mode()))):
			continue
		if visible_tiles.has(push_tile):
			if not board.can_occupy(crate, push_tile, Helper.MoveMode.WALK):
				continue
		else:
			var blocked_modes: int = known_blocked_modes.get(push_tile, 0)
			if (blocked_modes & (1 << int(Helper.MoveMode.WALK))) != 0:
				continue
		var blocked_by_element: bool = false
		for element: Base in board.get_elements_at(crate_origin):
			if element != crate and not element.walkable:
				blocked_by_element = true
				break
		if blocked_by_element:
			continue
		var path: Array[Vector2i] = board.find_path(
				actor, stand_tile, actor.get_move_mode(), path_options)
		if path.is_empty() and board.get_origin(actor) != stand_tile:
			continue
		if not path.is_empty() and path.back() != stand_tile:
			continue
		if not has_best or path.size() < best_path.size():
			best_path = path
			best_direction = direction
			has_best = true
	if not has_best:
		return false
	_path_move_destination = crate_origin - best_direction
	_path_move_direction = best_direction
	_path_move_target_origin = crate_origin
	return true


func _process_path_move(delta: float) -> void:
	if hud and (hud.has_confirmation() or hud.has_info_panel()):
		_cancel_path_move()
		return
	var actor: Entity = _path_move_actor
	if (_input_disabled or not is_instance_valid(actor) or actor.is_dead):
		_cancel_path_move()
		return
	if not turn_manager or not turn_manager.is_player_turn():
		_path_move_cooldown = maxf(0.0, _path_move_cooldown - delta)
		return
	if turn_manager.get_current_actor() != actor:
		if _path_move_kind != PathMoveKind.TAKE_ITEMS:
			_cancel_path_move()
		return
	if _has_new_visible_hostile(actor):
		_cancel_path_move()
		return
	if ((_path_move_kind == PathMoveKind.STAIRS
			or _path_move_kind == PathMoveKind.TELEPORT_PAD)
			and board.get_origin(actor) == _path_move_destination):
		_use_path_destination_feature(actor)
		return
	_path_move_cooldown -= delta
	if _path_move_cooldown > 0.0:
		return
	if (_path_move_kind == PathMoveKind.TAKE_ITEMS
			and board.get_origin(actor) == _path_move_destination):
		_take_next_path_item_stack(actor)
		return
	var direction: Vector2i = _next_path_move_direction(actor)
	if direction == Vector2i.ZERO:
		_cancel_path_move()
		return
	var from_origin: Vector2i = board.get_origin(actor)
	var finish_action: bool = _path_move_finishing_action
	var next_origin: Vector2i = from_origin + direction
	var allow_interaction_prompts: bool = (
			next_origin == _path_move_destination)
	turn_manager.actions.bump(
			actor, direction, false, allow_interaction_prompts,
			_path_move_kind == PathMoveKind.INTERACTION)
	if hud.has_confirmation():
		_cancel_path_move()
		return
	if not turn_manager.actions.has_acted():
		# A blind TILE move that bumped into an unseen blocker has already
		# learned it by touch in EntityActions.move, without spending the
		# turn. Replan around it on the next step instead of cancelling,
		# bounded so a route that keeps failing still ends.
		if (_path_move_kind == PathMoveKind.TILE
				and _is_blind_actor(actor)
				and turn_manager.actions.last_move_learned_blocker
				and not turn_manager.actions.last_move_redirected
				and _path_move_touch_retries
						< PATH_MOVE_TOUCH_RETRY_LIMIT):
			_path_move_touch_retries += 1
			_path_move_cooldown = HeldMove.REPEAT_INTERVAL
			return
		_cancel_path_move()
		return
	var moved: bool = board.get_origin(actor) != from_origin
	var moved_to_unexpected_origin: bool = (
			moved and board.get_origin(actor) != next_origin)
	if ((_path_move_kind == PathMoveKind.STAIRS
			or _path_move_kind == PathMoveKind.TELEPORT_PAD) and moved
			and board.get_origin(actor) == _path_move_destination):
		_use_path_destination_feature(actor)
		return
	var attacked: bool = turn_manager.actions.last_attack_killed or not moved
	var redirected: bool = turn_manager.actions.last_move_redirected
	turn_manager.on_player_action()
	if finish_action or attacked or moved_to_unexpected_origin or redirected:
		_cancel_path_move()
		return
	_path_move_cooldown = HeldMove.REPEAT_INTERVAL


## Uses whichever explicit-use feature a STAIRS or TELEPORT_PAD path move
## arrived on, with no panel, then ends the path.
func _use_path_destination_feature(actor: Entity) -> void:
	match _path_move_kind:
		PathMoveKind.STAIRS:
			_use_path_stairs(actor, _path_move_target as Stairs)
		PathMoveKind.TELEPORT_PAD:
			_use_path_teleport_pad(actor, _path_move_target as TeleportPad)
		_:
			_cancel_path_move()


func _use_path_stairs(actor: Entity, stairs: Stairs) -> void:
	if not turn_manager or not turn_manager.actions or not is_instance_valid(stairs):
		_cancel_path_move()
		return
	var used_stairs: bool = turn_manager.actions.use_stairs(actor, stairs)
	var action_taken: bool = used_stairs or turn_manager.actions.has_acted()
	_cancel_path_move()
	if action_taken:
		turn_manager.on_player_action()


func _use_path_teleport_pad(actor: Entity, pad: TeleportPad) -> void:
	if not turn_manager or not turn_manager.actions or not is_instance_valid(pad):
		_cancel_path_move()
		return
	var used_pad: bool = turn_manager.actions.use_teleport_pad(actor, pad)
	var action_taken: bool = used_pad or turn_manager.actions.has_acted()
	_cancel_path_move()
	if action_taken:
		turn_manager.on_player_action()


func _take_next_path_item_stack(actor: Entity) -> void:
	if not turn_manager or not turn_manager.actions:
		_cancel_path_move()
		return
	var ground_items: Array[Item] = _visible_items_at(_path_move_destination)
	while not _path_move_take_identities.is_empty():
		var identity: Dictionary = _path_move_take_identities.front()
		var stack_items: Array[Item] = []
		for item: Item in ground_items:
			if actor.item_matches_stack_identity(item, identity):
				stack_items.append(item)
		if stack_items.is_empty():
			_path_move_take_identities.pop_front()
			continue
		if turn_manager.actions.take_stack(actor, stack_items):
			ground_items = _visible_items_at(_path_move_destination)
			var stack_remains: bool = false
			for item: Item in ground_items:
				if actor.item_matches_stack_identity(item, identity):
					stack_remains = true
					break
			if not stack_remains:
				_path_move_take_identities.pop_front()
			if _path_move_take_identities.is_empty():
				_cancel_path_move()
			else:
				_path_move_cooldown = HeldMove.REPEAT_INTERVAL
			turn_manager.on_player_action()
			return
		_path_move_take_identities.pop_front()
	_cancel_path_move()


func _next_path_move_direction(actor: Entity) -> Vector2i:
	_path_move_finishing_action = false
	var origin: Vector2i = board.get_origin(actor)
	if (_path_move_kind == PathMoveKind.BUMP
			or _path_move_kind == PathMoveKind.INTERACTION):
		if not is_instance_valid(_path_move_target):
			return Vector2i.ZERO
		if _path_move_target is Entity:
			var entity_target: Entity = _path_move_target as Entity
			if (not turn_manager.perception
					or (not turn_manager.perception.can_see(actor, entity_target)
							and not turn_manager.perception.can_touch_sense(
									actor, entity_target))):
				var last_known_path: Array[Vector2i] = _find_known_path(
						actor, _path_move_target_origin)
				if last_known_path.is_empty():
					return Vector2i.ZERO
				return last_known_path.front() - origin
			_path_move_target_origin = board.get_origin(entity_target)
		if board.can_reach_adjacent_attack(actor, _path_move_target):
			_path_move_finishing_action = true
			return _direction_to(actor, _path_move_target)
		var target_path: Array[Vector2i] = _find_known_path_to_adjacent(
				actor, _path_move_target)
		if target_path.is_empty():
			return Vector2i.ZERO
		return target_path.front() - origin
	if _path_move_kind == PathMoveKind.PUSH:
		if not is_instance_valid(_path_move_target):
			return Vector2i.ZERO
		var crate_current_origin: Vector2i = board.get_origin(_path_move_target)
		if (not fog_of_war or fog_of_war.is_tile_visible(crate_current_origin)):
			if crate_current_origin != _path_move_target_origin:
				return Vector2i.ZERO
		if origin == _path_move_destination:
			_path_move_finishing_action = true
			return _path_move_direction
	if _path_move_kind == PathMoveKind.HAZARD:
		var hazard_direction: Vector2i = _path_move_destination - origin
		if (hazard_direction != Vector2i.ZERO
				and absi(hazard_direction.x) <= 1
				and absi(hazard_direction.y) <= 1):
			_path_move_finishing_action = true
			return hazard_direction
	var path: Array[Vector2i] = _find_known_path(actor, _path_move_destination)
	if path.is_empty():
		return Vector2i.ZERO
	return path.front() - origin


func _has_new_visible_hostile(actor: Entity) -> bool:
	if not turn_manager.perception:
		return false
	for hostile: Entity in turn_manager.perception.visible_hostiles(actor):
		if not _path_visible_hostiles.has(hostile):
			return true
	return false


func _direction_to(actor: Entity, target: Base) -> Vector2i:
	var delta: Vector2i = board.get_origin(target) - board.get_origin(actor)
	return Vector2i(
			int(delta.x > 0) - int(delta.x < 0),
			int(delta.y > 0) - int(delta.y < 0))


func _known_tiles_for(actor: Entity) -> Dictionary[Vector2i, bool]:
	var known: Dictionary[Vector2i, bool] = {}
	if not fog_of_war:
		return known
	for tile: Vector2i in fog_of_war.get_explored_tiles():
		known[tile] = true
	if turn_manager and turn_manager.perception:
		for tile: Vector2i in turn_manager.perception.visible_tiles(actor):
			known[tile] = true
	for tile: Vector2i in Board.footprint_cells(
			board.get_origin(actor), actor.tile_size):
		known[tile] = true
	return known


func _known_blocked_modes_for() -> Dictionary[Vector2i, int]:
	var blocked: Dictionary[Vector2i, int] = {}
	if fog_of_war:
		blocked = fog_of_war.get_known_blocked_modes()
	return blocked


func _visible_tiles_for(actor: Entity) -> Dictionary[Vector2i, bool]:
	var _visible: Dictionary[Vector2i, bool] = {}
	if fog_of_war:
		for tile: Vector2i in fog_of_war.get_visible_tiles():
			_visible[tile] = true
	elif turn_manager and turn_manager.perception:
		for tile: Vector2i in turn_manager.perception.visible_tiles(actor):
			_visible[tile] = true
	for tile: Vector2i in Board.footprint_cells(
			board.get_origin(actor), actor.tile_size):
		_visible[tile] = true
	return _visible


func _find_known_path(actor: Entity, destination: Vector2i) -> Array[Vector2i]:
	return board.find_path(
			actor, destination, actor.get_move_mode(), _path_options_for(actor))


func _find_known_path_to_adjacent(
		actor: Entity, target: Base) -> Array[Vector2i]:
	return board.find_path_to_adjacent(
			actor, target, actor.get_move_mode(), _path_options_for(actor))


## Whether [param actor] is blind: its effective field of view has collapsed
## to its own footprint.
func _is_blind_actor(actor: Entity) -> bool:
	if not is_instance_valid(actor):
		return false
	if actor.has_property_id(&"blindness"):
		return true
	return (turn_manager != null and turn_manager.perception != null
			and turn_manager.perception.effective_fov_radius(actor) == 0)


## Path options for an actor's known and visible board state. Harmful terrain is
## avoided, and unreachable destinations fall back to the closest reachable
## tile. Playable actors also route around avoided elements such as known
## holes. A blind actor instead plans from memory alone: no known-tile limit,
## unseen tiles are assumed open unless a remembered blocker says otherwise,
## so a click-to-move can target any tile without leaking the real board.
func _path_options_for(actor: Entity) -> PathOptions:
	var options: PathOptions = PathOptions.new()
	var blind: bool = _is_blind_actor(actor)
	if blind:
		var empty_known: Dictionary[Vector2i, bool] = {}
		options.known_tiles = empty_known
	else:
		options.known_tiles = _known_tiles_for(actor)
	options.memory_only = blind
	options.known_blocked_modes = _known_blocked_modes_for()
	options.visible_tiles = _visible_tiles_for(actor)
	options.avoid_harmful = true
	options.avoid_path_elements = actor.is_playable
	options.allow_partial = true
	if (actor.is_playable and board and turn_manager
			and turn_manager.perception):
		for entity: Entity in board.get_entities():
			if (entity == actor or not is_instance_valid(entity)
					or entity.is_dead or not entity.is_invisible):
				continue
			if (turn_manager.perception.can_see(actor, entity)
					or turn_manager.perception.can_touch_sense(actor, entity)):
				continue
			options.unseen_invisible_blockers[entity.get_instance_id()] = true
	return options


func _is_harmful_to_entity_on_tile(actor: Entity, tile: Vector2i) -> bool:
	var terrain: TerrainData = board.get_terrain(tile)
	if not terrain:
		return false
	for effect: TerrainEffect in terrain.effects:
		if effect and effect.is_harmful_to(actor):
			return true
	return false


func _first_visible_element_at(tile: Vector2i) -> Base:
	if not board:
		return null
	if fog_of_war and not fog_of_war.is_tile_visible(tile):
		return null
	var visible_entity: Entity = _visible_entity_at(tile)
	if visible_entity:
		return visible_entity
	for element: Base in board.get_elements_at(tile):
		if element is Entity or not is_instance_valid(element):
			continue
		if not element.visible or element.concealed:
			continue
		if element is Door and (element as Door).is_concealed_by_wall():
			continue
		if element.pushable or not element.walkable:
			return element
	return null


func _world_tile_at_cursor() -> Vector2i:
	if not board or not active_level:
		return Vector2i.ZERO
	var board_position: Vector2 = active_level.to_local(get_global_mouse_position())
	return Board.world_to_origin(board_position)


func _update_mouse_tile_overlay() -> void:
	if not is_instance_valid(_mouse_tile_overlay):
		return
	var mouse_position: Vector2 = get_viewport().get_mouse_position()
	if (not board or not active_level
			or (hud and hud.mouse_over_panel(mouse_position))):
		_mouse_tile_overlay.visible = false
		_mouse_tile_level = null
		return
	var tile: Vector2i = _world_tile_at_cursor()
	if _mouse_tile_level != active_level or _mouse_tile != tile:
		_mouse_tile = tile
		_mouse_tile_level = active_level
		_mouse_tile_overlay.queue_redraw()
	var tile_center: Vector2 = active_level.to_global(Board.tile_to_world(tile))
	_mouse_tile_overlay.position = to_local(tile_center)
	_mouse_tile_overlay.visible = true


func _can_start_aim() -> bool:
	if hud and (hud.has_confirmation() or hud.has_info_panel()):
		return false
	return (is_instance_valid(current_player_entity)
			and turn_manager != null and turn_manager.is_player_turn()
			and turn_manager.get_current_actor() == current_player_entity
			and board != null)


func _enter_ranged_mode() -> void:
	if _ranged_active:
		return
	if not _can_start_aim():
		return
	var actor: Entity = current_player_entity
	var wand: Wand = Wands.resolve_wand(actor)
	if wand == null and not Ranged.can_use(actor):
		Journal.add("There is nothing to shoot, throw or zap.")
		return
	if wand == null:
		_aim_kind = AimKind.RANGED
		_aim_source = null
	else:
		var effect: MysticEffectData = Wands.get_effect(wand)
		if effect == null:
			Journal.nothing_happened(actor)
			push_warning("Wand %s has no effect for its mystic modifier"
					% wand.get_display_name())
			return
		_aim_source = MagicSource.from_wand(wand, effect)
		if (not wand.has_charges()
				or effect.get_target_kind() != Helper.SpellTarget.DIRECTION):
			# TODO(area): the real area overlay comes with area effects;
			# SELF, AREA and empty wands confirm on the caster's tile only.
			_aim_kind = AimKind.MAGIC_CONFIRM
		else:
			_aim_kind = AimKind.MAGIC_DIRECTION
	_cancel_held_move()
	_ranged_active = true
	_ranged_actor = actor
	_ranged_valid_tiles.clear()
	if _aim_kind != AimKind.MAGIC_CONFIRM:
		_ranged_valid_tiles = _compute_ranged_direction_tiles(
				board.get_origin(actor))
		if _aim_kind == AimKind.MAGIC_DIRECTION:
			# A directional spell or wand can also target the caster.
			_ranged_valid_tiles[Vector2i.ZERO] = true
	_update_ranged_overlays()


## Starts aiming the selected spell from the Grimoire. Direction spells get
## the 8-neighbour overlay plus the caster's own tile (self-target);
## everything else confirms on the caster's tile only.
func _activate_spell(spell: SpellData) -> void:
	if not spell:
		return
	if _ranged_active:
		_exit_ranged_mode()
	if not _can_start_aim():
		return
	var actor: Entity = current_player_entity
	if not Spells.knows(spell, actor):
		return
	if not Spells.can_afford(spell, actor):
		Journal.spell_no_mana(actor, spell)
		return
	var effect: SpellSkillLevel = Spells.get_effect(spell, actor)
	if effect == null:
		Journal.nothing_happened(actor)
		return
	_aim_source = MagicSource.from_spell(spell, effect)
	if effect.get_target_kind() != Helper.SpellTarget.DIRECTION:
		_aim_kind = AimKind.MAGIC_CONFIRM
	else:
		_aim_kind = AimKind.MAGIC_DIRECTION
	_cancel_held_move()
	_ranged_active = true
	_ranged_actor = actor
	_ranged_valid_tiles.clear()
	if _aim_kind != AimKind.MAGIC_CONFIRM:
		_ranged_valid_tiles = _compute_ranged_direction_tiles(
				board.get_origin(actor))
		if _aim_kind == AimKind.MAGIC_DIRECTION:
			# A directional spell or wand can also target the caster.
			_ranged_valid_tiles[Vector2i.ZERO] = true
	_update_ranged_overlays()


## Starts aiming a throw of [param item] by [param entity], entered from the
## item Action menu's Throw choice. Validation runs first, with feedback,
## so refusals (CAN'T THROW, CAN'T REACH, TOO HEAVY) label immediately and
## aim never opens.
func _enter_throw_mode(entity: Entity, item: Item, source: StringName) -> void:
	if _ranged_active:
		return
	if not _can_start_aim():
		return
	if (not is_instance_valid(entity) or not is_instance_valid(item)
			or not turn_manager or not turn_manager.actions):
		return
	if not turn_manager.actions.validate_throw(entity, item):
		return
	_cancel_held_move()
	_ranged_active = true
	_aim_kind = AimKind.THROW
	_aim_source = null
	_ranged_actor = entity
	_throw_item = item
	_throw_source = source
	_ranged_valid_tiles.clear()
	_throw_valid_tiles.clear()
	_throw_traces.clear()
	_compute_throw_traces(
			board.get_origin(entity), Throwing.get_range(entity, item))
	_update_ranged_overlays()


## Fills the throw traces for the eight directions from [param origin]:
## every tile of each projectile trace (stopping at blockers and at the
## first living entity) becomes clickable, and every direction becomes a
## keyboard aim.
func _compute_throw_traces(origin: Vector2i, throw_range: int) -> void:
	for direction: Vector2i in [
			Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT,
			Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1),
			Vector2i(1, 1),
	]:
		var trace: Dictionary = board.trace_projectile(
				origin, direction, throw_range, _ranged_actor)
		var path: Array = trace.get("path", [])
		_throw_traces[direction] = path
		_ranged_valid_tiles[direction] = true
		for tile: Vector2i in path:
			if tile != origin:
				_throw_valid_tiles[tile] = true


## Grows the throw overlay pool by one, up to every tile of every direction
## at maximum range. The throw pool is lazily grown here rather than
## pre-created beside the ranged overlays in _ready.
func _grow_throw_overlay() -> void:
	if _throw_overlays.size() >= 8 * Throwing.MAX_RANGE:
		return
	var throw_overlay: MouseTileOverlay = MouseTileOverlay.new()
	throw_overlay.name = "ThrowTileOverlay%d" % _throw_overlays.size()
	throw_overlay.z_index = 101
	throw_overlay.overlay_color = Color(0.95, 0.55, 0.18, 0.82)
	throw_overlay.visible = false
	add_child(throw_overlay)
	_throw_overlays.append(throw_overlay)


func _compute_ranged_direction_tiles(origin: Vector2i) -> Dictionary[Vector2i, bool]:
	var valid_tiles: Dictionary[Vector2i, bool] = {}
	if not board:
		return valid_tiles
	for direction: Vector2i in [
			Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT,
			Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1),
			Vector2i(1, 1),
	]:
		var tile: Vector2i = origin + direction
		if board.is_projectile_solid(tile):
			continue
		if direction.x != 0 and direction.y != 0:
			if (board.is_projectile_solid(origin + Vector2i(direction.x, 0))
					or board.is_projectile_solid(origin + Vector2i(0, direction.y))):
				continue
		valid_tiles[direction] = true
	return valid_tiles


func _exit_ranged_mode() -> void:
	_ranged_active = false
	_ranged_actor = null
	_aim_kind = AimKind.RANGED
	_aim_source = null
	_throw_item = null
	_throw_source = &""
	_throw_valid_tiles.clear()
	_throw_traces.clear()
	_ranged_valid_tiles.clear()
	_suppress_left_double_click = false
	for ranged_overlay: MouseTileOverlay in _ranged_overlays:
		if is_instance_valid(ranged_overlay):
			ranged_overlay.visible = false
	for throw_overlay: MouseTileOverlay in _throw_overlays:
		if is_instance_valid(throw_overlay):
			throw_overlay.visible = false


func _handle_ranged_click(clicked_tile: Vector2i) -> void:
	if (not _ranged_active or not is_instance_valid(_ranged_actor)
			or not board):
		_exit_ranged_mode()
		return
	var origin: Vector2i = board.get_origin(_ranged_actor)
	if _aim_kind == AimKind.MAGIC_CONFIRM:
		if clicked_tile == origin:
			_confirm_magic()
		else:
			_exit_ranged_mode()
			_suppress_left_double_click = true
		return
	# Clicking the caster's own tile fires the directional effect at self.
	if _aim_kind == AimKind.MAGIC_DIRECTION and clicked_tile == origin:
		_confirm_magic()
		return
	if _aim_kind == AimKind.THROW:
		if _throw_valid_tiles.has(clicked_tile):
			if _throw_at_tile(clicked_tile):
				_finish_ranged_action()
		else:
			_exit_ranged_mode()
			_suppress_left_double_click = true
		return
	var difference: Vector2i = clicked_tile - origin
	if (abs(difference.x) > 1 or abs(difference.y) > 1):
		_exit_ranged_mode()
		_suppress_left_double_click = true
		return
	var direction: Vector2i = Vector2i(
			int(difference.x > 0) - int(difference.x < 0),
			int(difference.y > 0) - int(difference.y < 0))
	if (difference != Vector2i.ZERO
			and _ranged_valid_tiles.has(direction)):
		_fire_ranged_direction(direction)
		return
	_exit_ranged_mode()
	_suppress_left_double_click = true


func _fire_ranged_direction(direction: Vector2i) -> void:
	if (not _ranged_active or not is_instance_valid(_ranged_actor)
			or not turn_manager or not turn_manager.actions):
		return
	var actor: Entity = _ranged_actor
	var fired: bool = false
	if _aim_kind == AimKind.THROW:
		fired = _throw_in_direction(direction)
	elif _aim_kind == AimKind.MAGIC_DIRECTION:
		if _aim_source and _aim_source.kind == MagicSource.Kind.WAND:
			fired = turn_manager.actions.zap_wand(
					actor, _aim_source.wand, direction)
		elif _aim_source and _aim_source.kind == MagicSource.Kind.SPELL:
			fired = turn_manager.actions.cast_spell(
					actor, _aim_source.spell, direction)
	else:
		fired = turn_manager.actions.fire_ranged(actor, direction)
	if fired:
		_finish_ranged_action()


## Throws the aim item at [param target_tile]. Returns whether the throw
## performed; the caller finishes the turn on success.
func _throw_at_tile(target_tile: Vector2i) -> bool:
	if (not _ranged_active or not is_instance_valid(_ranged_actor)
			or not is_instance_valid(_throw_item)
			or not turn_manager or not turn_manager.actions):
		return false
	return turn_manager.actions.throw_item(_ranged_actor, _throw_item, target_tile)


## Keyboard aim: throws at the full reachable distance in [param direction]
## (the last tile of that direction's trace). A direction blocked at the
## first step has only the thrower's tile in its trace, so it throws at the
## adjacent tile instead and lands back at the thrower's feet.
func _throw_in_direction(direction: Vector2i) -> bool:
	if not _ranged_active or not is_instance_valid(_ranged_actor) or not board:
		return false
	var origin: Vector2i = board.get_origin(_ranged_actor)
	var target_tile: Vector2i = origin + direction
	var path: Array = _throw_traces.get(direction, [])
	if path.size() > 1:
		target_tile = path.back()
	return _throw_at_tile(target_tile)


func _confirm_magic() -> void:
	if (not _ranged_active or not is_instance_valid(_ranged_actor)
			or not turn_manager or not turn_manager.actions):
		return
	var actor: Entity = _ranged_actor
	var confirmed: bool = false
	if _aim_source and _aim_source.kind == MagicSource.Kind.WAND:
		confirmed = turn_manager.actions.zap_wand(
				actor, _aim_source.wand, Vector2i.ZERO)
	elif _aim_source and _aim_source.kind == MagicSource.Kind.SPELL:
		confirmed = turn_manager.actions.cast_spell(
				actor, _aim_source.spell, Vector2i.ZERO)
	if confirmed:
		_finish_ranged_action()
	_suppress_left_double_click = true


## Spends the player turn after a successful ranged or magic action, leaves
## aim mode and rebuilds the panels that action may have changed. Rebuilding
## the inventory is what refreshes a used wand's "(n)" suffix, and rebuilding
## the character sheet refreshes the Grimoire's mana dimming.
func _finish_ranged_action() -> void:
	turn_manager.on_player_action()
	_exit_ranged_mode()
	_update_inventory()
	_update_ground()
	_update_character()


func _ranged_command_pressed(event: InputEvent) -> bool:
	for action: StringName in [
			&"wait", &"take", &"drop", &"interact", &"read",
			&"use_stairs", &"switch_player_entity",
	]:
		if event.is_action_pressed(action):
			return true
	return false


func _validate_ranged_mode() -> void:
	if not _ranged_active:
		return
	var aim_valid: bool = false
	if is_instance_valid(_ranged_actor):
		match _aim_kind:
			AimKind.RANGED:
				aim_valid = Ranged.can_use(_ranged_actor)
			AimKind.THROW:
				aim_valid = (is_instance_valid(_throw_item)
						and turn_manager and turn_manager.actions
						and turn_manager.actions.validate_throw(
								_ranged_actor, _throw_item, false))
			_:
				if _aim_source == null:
					aim_valid = false
				elif _aim_source.kind == MagicSource.Kind.WAND:
					aim_valid = (is_instance_valid(_aim_source.wand)
							and Wands.get_equipped_wands(
									_ranged_actor).has(_aim_source.wand))
				elif _aim_source.kind == MagicSource.Kind.SPELL:
					aim_valid = (Spells.knows(_aim_source.spell, _ranged_actor)
							and Spells.can_afford(
									_aim_source.spell, _ranged_actor))
	if (not is_instance_valid(_ranged_actor)
			or _ranged_actor.is_dead
			or _ranged_actor != current_player_entity
			or not turn_manager or not turn_manager.is_player_turn()
			or turn_manager.get_current_actor() != _ranged_actor
			or not aim_valid
			or (active_level and Level.of(_ranged_actor) != active_level)):
		_exit_ranged_mode()


func _update_ranged_overlays() -> void:
	for ranged_overlay: MouseTileOverlay in _ranged_overlays:
		if is_instance_valid(ranged_overlay):
			ranged_overlay.visible = false
	for throw_overlay: MouseTileOverlay in _throw_overlays:
		if is_instance_valid(throw_overlay):
			throw_overlay.visible = false
	if not _ranged_active or not is_instance_valid(_ranged_actor) or not board:
		return
	var origin: Vector2i = board.get_origin(_ranged_actor)
	if _aim_kind == AimKind.MAGIC_CONFIRM:
		if _ranged_overlays.is_empty():
			return
		var confirm_overlay: MouseTileOverlay = _ranged_overlays[0]
		var confirm_center: Vector2 = active_level.to_global(
				Board.tile_to_world(origin))
		confirm_overlay.position = to_local(confirm_center)
		confirm_overlay.visible = true
		return
	if _aim_kind == AimKind.THROW:
		var throw_index: int = 0
		for highlighted_tile: Vector2i in _throw_valid_tiles:
			while throw_index >= _throw_overlays.size():
				_grow_throw_overlay()
				if throw_index >= _throw_overlays.size():
					break
			if throw_index >= _throw_overlays.size():
				break
			var throw_overlay: MouseTileOverlay = _throw_overlays[throw_index]
			var throw_center: Vector2 = active_level.to_global(
					Board.tile_to_world(highlighted_tile))
			throw_overlay.position = to_local(throw_center)
			throw_overlay.visible = true
			throw_index += 1
		return
	var index: int = 0
	for direction: Vector2i in _ranged_valid_tiles:
		if index >= _ranged_overlays.size():
			break
		var tile: Vector2i = origin + direction
		var tile_center: Vector2 = active_level.to_global(
				Board.tile_to_world(tile))
		var ranged_overlay: MouseTileOverlay = _ranged_overlays[index]
		ranged_overlay.position = to_local(tile_center)
		ranged_overlay.visible = true
		index += 1


func _confirmation_should_dismiss(event: InputEvent) -> bool:
	var move_action: StringName = _action_for_event(event)
	if move_action != &"" and Input.is_action_pressed(&"inventory_modifier"):
		return false
	if move_action != &"":
		return true
	for action: StringName in INTERRUPT_ACTIONS:
		if event.is_action_pressed(action):
			return true
	return false


## Cancels the topmost cancellable UI for an escape press: the info
## modal, then an open action panel, then aim mode. Returns whether
## anything was cancelled; when false the event falls through (the
## GameManager autoload quits on escape). Also called by that autoload
## as a fallback.
func handle_escape() -> bool:
	if hud and hud.has_info_panel():
		hud.close_info_panel()
		return true
	if hud and hud.has_confirmation():
		_dismiss_confirmation()
		return true
	if _ranged_active:
		_exit_ranged_mode()
		return true
	return false


func _dismiss_confirmation() -> void:
	hud.dismiss_confirmation()
	_confirmation_kind = ConfirmationKind.NONE
	_confirmation_payload.clear()


func _on_attack_confirmation_requested(attacker: Entity, target: Entity) -> void:
	if attacker != current_player_entity or not is_instance_valid(target):
		return
	_confirmation_kind = ConfirmationKind.ATTACK
	_confirmation_payload = {"attacker": attacker, "target": target}
	_cancel_held_move()
	hud.show_choices(target.get_display_name(), [
		{"text": "Attack", "meta": true},
		{"text": "Cancel", "meta": false},
	], false)


func _on_stairs_confirmation_requested(entity: Entity, stairs: Stairs) -> void:
	if entity != current_player_entity or not is_instance_valid(stairs):
		return
	_confirmation_kind = ConfirmationKind.STAIRS
	_confirmation_payload = {"entity": entity, "stairs": stairs}
	_cancel_held_move()
	var action: String = (
			"Climb" if stairs.direction == Helper.StairsDirection.UP else "Descend")
	hud.show_choices(stairs.get_display_name(), [
		{"text": action, "meta": true},
		{"text": "Cancel", "meta": false},
	], false)


func _on_teleport_pad_confirmation_requested(entity: Entity,
		pad: TeleportPad) -> void:
	if entity != current_player_entity or not is_instance_valid(pad):
		return
	_confirmation_kind = ConfirmationKind.TELEPORT_PAD
	_confirmation_payload = {"entity": entity, "pad": pad}
	_cancel_held_move()
	hud.show_choices(pad.get_display_name(), [
		{"text": "Teleport", "meta": true},
		{"text": "Cancel", "meta": false},
	], false)


func _on_hazard_confirmation_requested(entity: Entity, direction: Vector2i,
		terrain_name: String) -> void:
	if entity != current_player_entity:
		return
	_confirmation_kind = ConfirmationKind.HAZARD
	_confirmation_payload = {
		"entity": entity,
		"direction": direction,
	}
	_cancel_held_move()
	hud.show_choices(terrain_name, [
		{"text": "Step in", "meta": true},
		{"text": "Cancel", "meta": false},
	], false)


func _on_lock_confirmation_requested(entity: Entity, target: Base) -> void:
	if entity != current_player_entity or not is_instance_valid(target):
		return
	_confirmation_kind = ConfirmationKind.LOCK
	_confirmation_payload = {"entity": entity, "target": target}
	_cancel_held_move()
	hud.show_choices(target.get_display_name(), [
		{"text": "Unlock", "meta": true},
		{"text": "Cancel", "meta": false},
	], false)


func _on_break_confirmation_requested(entity: Entity, target: Base) -> void:
	if entity != current_player_entity or not is_instance_valid(target):
		return
	_confirmation_kind = ConfirmationKind.BREAK
	_confirmation_payload = {"entity": entity, "target": target}
	_cancel_held_move()
	hud.show_choices(target.get_display_name(), [
		{"text": "Break", "meta": true},
		{"text": "Cancel", "meta": false},
	], false)


func _on_terrain_break_confirmation_requested(entity: Entity,
		cell: Vector2i) -> void:
	if entity != current_player_entity:
		return
	_confirmation_kind = ConfirmationKind.TERRAIN_BREAK
	_confirmation_payload = {"entity": entity, "cell": cell}
	_cancel_held_move()
	var terrain: TerrainData = board.get_terrain(cell) if board else null
	hud.show_choices(terrain.name if terrain else "Terrain", [
		{"text": "Break", "meta": true},
		{"text": "Cancel", "meta": false},
	], false)


func _on_interaction_choices_requested(
		entity: Entity, target: Base, choices: Array[Dictionary]) -> void:
	if (entity != current_player_entity or not is_instance_valid(target)
			or choices.is_empty()):
		return
	_confirmation_kind = ConfirmationKind.INTERACTION
	_confirmation_payload = {"entity": entity, "target": target}
	_cancel_held_move()
	hud.show_choices(target.get_display_name(), choices)


## Opens the target selection panel for a calm targeted scroll read.
## Row metas are "scroll_target_<candidate index>" StringNames into the
## payload's candidate list (distinguishable from other confirmations'
## metas, and comparable by the HUD's generic meta checks, which only
## tolerate bool/StringName/object metas); the panel's own Cancel row
## carries &"cancel" as usual. The pending
## {entity, scroll, candidates} record lives in the confirmation payload,
## so every dismissal path (Esc, click elsewhere, resolve) clears it with
## the rest.
func _on_scroll_target_requested(entity: Entity, scroll_item: Item,
		candidates: Array[Dictionary]) -> void:
	if (entity != current_player_entity or not is_instance_valid(scroll_item)
			or candidates.is_empty()):
		return
	_confirmation_kind = ConfirmationKind.SCROLL_TARGET
	_confirmation_payload = {
		"entity": entity,
		"scroll": scroll_item,
		"candidates": candidates,
	}
	_cancel_held_move()
	var rows: Array[Dictionary] = []
	for candidate_index: int in candidates.size():
		var candidate: Dictionary = candidates[candidate_index]
		var candidate_items: Array[Item] = []
		for candidate_item: Variant in candidate.get("items", []):
			if candidate_item is Item:
				candidate_items.append(candidate_item)
		if candidate_items.is_empty():
			continue
		var representative: Item = candidate_items[0]
		var source: int = int(candidate.get(
				"source", ItemCandidates.CandidateSource.INVENTORY))
		var row: Dictionary = {}
		if source == ItemCandidates.CandidateSource.EQUIPPED:
			var slot_names: Array[String] = []
			for slot: AnatomyData in entity.get_item_slots(representative):
				slot_names.append(slot.name)
			row = HudItemRows.make_equipped_row(
					representative, " + ".join(slot_names), candidate_items)
		else:
			var total_weight: float = 0.0
			for candidate_item: Item in candidate_items:
				total_weight += HudItemRows.get_weight(candidate_item)
			row = HudItemRows.make_group_row({
				"item": representative,
				"items": candidate_items,
				"weight": total_weight,
			})
			if source == ItemCandidates.CandidateSource.GROUND:
				var suffix: String = String(row.get("suffix", ""))
				row["suffix"] = (
						(suffix + " (ground)") if not suffix.is_empty()
						else "(ground)")
		row["meta"] = StringName("scroll_target_%d" % candidate_index)
		rows.append(row)
	hud.show_choices(
			ScrollReading.panel_title(scroll_item.data as ScrollData), rows)


func _resolve_confirmation(choice: Variant = null) -> void:
	if choice == null:
		choice = hud.get_selected_choice()
	var accepted: bool = choice is bool and bool(choice)
	var kind: ConfirmationKind = _confirmation_kind
	var payload: Dictionary = _confirmation_payload.duplicate()
	if kind == ConfirmationKind.INTERACTION:
		var interaction_actor: Entity = payload.get("entity") as Entity
		if (not is_instance_valid(interaction_actor) or not turn_manager
				or not turn_manager.is_player_turn()
				or turn_manager.get_current_actor() != interaction_actor):
			return
	if (kind == ConfirmationKind.EQUIP_SLOT
			or kind == ConfirmationKind.SCROLL_TARGET):
		var equip_actor: Entity = payload.get("entity") as Entity
		if (not is_instance_valid(equip_actor) or not turn_manager
				or not turn_manager.actions
				or not turn_manager.is_player_turn()
				or turn_manager.get_current_actor() != equip_actor):
			return
	# Info is free and never refused: no turn, energy, reach or equip
	# check, and no action-layer validation. It only dismisses the menu
	# and opens the modal for a valid representative item.
	if kind == ConfirmationKind.ITEM_ACTION:
		var item_actor: Entity = payload.get("entity") as Entity
		var choosing_info: bool = (
				choice is StringName and StringName(choice) == &"info")
		if (not choosing_info
				and (not is_instance_valid(item_actor) or not turn_manager
						or not turn_manager.actions
						or not turn_manager.is_player_turn()
						or turn_manager.get_current_actor() != item_actor)):
			return
	if (kind == ConfirmationKind.ITEM_ACTION
			and choice is StringName and StringName(choice) == &"info"):
		var info_items: Array[Item] = payload.get("items", [])
		var info_representative: Item = null
		for info_item: Item in info_items:
			if is_instance_valid(info_item):
				info_representative = info_item
				break
		_dismiss_confirmation()
		if info_representative:
			_open_item_info(info_representative, info_items)
		return
	_dismiss_confirmation()
	if kind == ConfirmationKind.INTERACTION:
		if not choice is StringName:
			return
		var action_id: StringName = choice
		if action_id == &"cancel":
			return
		var entity: Entity = payload.get("entity") as Entity
		var target: Base = payload.get("target") as Base
		if (not is_instance_valid(entity) or not is_instance_valid(target)
				or not turn_manager or not turn_manager.actions):
			return
		if turn_manager.actions.interact_with_object(entity, target, action_id):
			turn_manager.on_player_action()
		return
	if kind == ConfirmationKind.EQUIP_SLOT:
		if not choice is AnatomyData:
			return
		var equip_entity: Entity = payload.get("entity") as Entity
		var equip_item: Item = payload.get("item") as Item
		if (not is_instance_valid(equip_entity)
				or not is_instance_valid(equip_item)
				or not equip_entity.inventory.has(equip_item)
				or not turn_manager or not turn_manager.actions):
			return
		turn_manager.actions.equip(
				equip_entity, equip_item, choice as AnatomyData)
		turn_manager.on_player_action()
		return
	if kind == ConfirmationKind.ITEM_ACTION:
		if not choice is StringName:
			return
		var item_action_id: StringName = choice
		if item_action_id == &"cancel":
			return
		var item_entity: Entity = payload.get("entity") as Entity
		var item_items: Array[Item] = payload.get("items", [])
		var representative: Item = null
		for menu_item: Item in item_items:
			if is_instance_valid(menu_item):
				representative = menu_item
				break
		if (not is_instance_valid(item_entity) or not representative
				or not turn_manager or not turn_manager.actions):
			return
		match item_action_id:
			&"take":
				if turn_manager.actions.take_stack(item_entity, item_items):
					turn_manager.on_player_action()
			&"take_one", &"take_half":
				var take_amount: int = ItemActions.stack_amount(
						representative, item_action_id)
				if (take_amount >= 1
						and turn_manager.actions.take_amount(
								item_entity, representative, take_amount)):
					turn_manager.on_player_action()
			&"drink":
				if turn_manager.actions.drink(item_entity, representative):
					turn_manager.on_player_action()
			&"read":
				if turn_manager.actions.read(item_entity, representative):
					turn_manager.on_player_action()
			&"equip":
				_request_equip(item_entity, representative)
			&"unequip":
				turn_manager.actions.equip(item_entity, representative)
				if turn_manager.actions.has_acted():
					turn_manager.on_player_action()
			&"drop":
				if turn_manager.actions.drop(item_entity, representative):
					turn_manager.on_player_action()
			&"drop_one", &"drop_half":
				var drop_amount: int = ItemActions.stack_amount(
						representative, item_action_id)
				if (drop_amount >= 1
						and turn_manager.actions.drop(
								item_entity, representative, drop_amount)):
					turn_manager.on_player_action()
			&"throw":
				var throw_source: StringName = payload.get("source", &"inventory")
				_enter_throw_mode(item_entity, representative, throw_source)
		return
	if kind == ConfirmationKind.SCROLL_TARGET:
		if not choice is StringName:
			return
		var choice_text: String = String(choice)
		if not choice_text.begins_with("scroll_target_"):
			return
		var target_candidates: Array = payload.get("candidates", [])
		var choice_index: int = choice_text.trim_prefix(
				"scroll_target_").to_int()
		if choice_index < 0 or choice_index >= target_candidates.size():
			return
		var target_candidate: Dictionary = target_candidates[choice_index]
		var target_entity: Entity = payload.get("entity") as Entity
		var target_scroll: Item = payload.get("scroll") as Item
		var target_items: Array[Item] = []
		for candidate_item: Variant in target_candidate.get("items", []):
			if candidate_item is Item:
				target_items.append(candidate_item)
		if (not is_instance_valid(target_entity)
				or not is_instance_valid(target_scroll)
				or target_items.is_empty()
				or not turn_manager or not turn_manager.actions):
			return
		if turn_manager.actions.apply_scroll_to_items(
				target_entity, target_scroll, target_items):
			turn_manager.on_player_action()
		return
	if kind == ConfirmationKind.ATTACK:
		if not accepted:
			return
		var attacker: Entity = payload.get("attacker") as Entity
		var target: Entity = payload.get("target") as Entity
		if (attacker != current_player_entity or not is_instance_valid(attacker)
				or not is_instance_valid(target) or target.is_dead):
			return
		if not turn_manager or not turn_manager.is_player_turn():
			return
		target.team = Helper.EntityTeam.FOE
		if turn_manager.actions.attack(attacker, target):
			turn_manager.on_player_action()
		return
	if kind == ConfirmationKind.HAZARD:
		if not accepted:
			return
		var entity: Entity = payload.get("entity") as Entity
		var direction: Vector2i = payload.get("direction") as Vector2i
		if (not is_instance_valid(entity) or entity.is_dead
				or not turn_manager or not turn_manager.actions):
			return
		if turn_manager.actions.bump(entity, direction, true):
			turn_manager.on_player_action()
		return
	if kind == ConfirmationKind.LOCK:
		if not accepted:
			return
		var entity: Entity = payload.get("entity") as Entity
		var target: Base = payload.get("target") as Base
		if (not is_instance_valid(entity) or not is_instance_valid(target)
				or not turn_manager or not turn_manager.actions):
			return
		if turn_manager.actions.unlock_object(entity, target):
			turn_manager.on_player_action()
		return
	if kind == ConfirmationKind.BREAK:
		if not accepted:
			return
		var entity: Entity = payload.get("entity") as Entity
		var target: Base = payload.get("target") as Base
		if (not is_instance_valid(entity) or not is_instance_valid(target)
				or not turn_manager or not turn_manager.actions):
			return
		if turn_manager.actions.break_object(entity, target):
			turn_manager.on_player_action()
		return
	if kind == ConfirmationKind.TERRAIN_BREAK:
		if not accepted:
			return
		var entity: Entity = payload.get("entity") as Entity
		var cell: Vector2i = payload.get("cell") as Vector2i
		if (not is_instance_valid(entity) or not turn_manager
				or not turn_manager.actions):
			return
		if turn_manager.actions.break_terrain(entity, cell):
			turn_manager.on_player_action()
		return
	if kind == ConfirmationKind.TELEPORT_PAD:
		if not accepted:
			return
		var pad_entity: Entity = payload.get("entity") as Entity
		var pad: TeleportPad = payload.get("pad") as TeleportPad
		if (not is_instance_valid(pad_entity) or pad_entity.is_dead
				or not is_instance_valid(pad)
				or not turn_manager or not turn_manager.actions):
			return
		if turn_manager.actions.use_teleport_pad(pad_entity, pad):
			turn_manager.on_player_action()
		return
	if kind != ConfirmationKind.STAIRS:
		return
	if accepted:
		var entity: Entity = payload.get("entity") as Entity
		var stairs: Stairs = payload.get("stairs") as Stairs
		if not is_instance_valid(entity) or not is_instance_valid(stairs):
			push_warning("Stair transition refused: the confirmed entity or stairs no longer exist.")
		elif not turn_manager or not turn_manager.actions:
			push_warning("Stair transition refused: the turn manager is unavailable.")
		elif turn_manager.actions.use_stairs(entity, stairs):
			turn_manager.on_player_action()
			return


func _stairs_at(entity: Entity) -> Stairs:
	var entity_level: Level = Level.of(entity)
	if not entity_level or not entity_level.board:
		return null
	for element: Base in entity_level.board.get_elements_at(
			entity_level.board.get_origin(entity)):
		if element is Stairs:
			return element as Stairs
	return null


func _update_inventory() -> void:
	if not current_player_entity:
		hud.set_inventory([])
		return
	var current: Item = current_player_entity.current_inventory_item
	if not current or not current_player_entity.inventory.has(current):
		current = null
		if not current_player_entity.inventory.is_empty():
			current = current_player_entity.inventory.front()
	current_player_entity.current_inventory_item = current
	hud.set_inventory(current_player_entity.inventory, current, current_player_entity)


## Pushes the active entity's sheet to the HUD. Stats can change outside the
## inventory flow (combat, levelling), so callers refresh it when that happens.
func _update_character() -> void:
	hud.set_character(current_player_entity)
	hud.set_grimoire(current_player_entity)
	if is_instance_valid(current_player_entity):
		hud.set_transient_effects(
				current_player_entity.get_active_transient_effects())
		hud.set_afflictions(current_player_entity.get_afflictions())
	else:
		hud.set_transient_effects([])
		hud.set_afflictions([])


func _update_ground() -> void:
	if not current_player_entity:
		hud.set_ground([])
		return
	var items: Array[Item] = []
	for t: Base in board.get_elements_at(board.get_origin(current_player_entity)):
		if t is Item and (
				(t as Item).data is ItemData or t is GlassFlask):
			var item: Item = t as Item
			items.append(item)
			if not item.mystic_changed.is_connected(after_item_change):
				item.mystic_changed.connect(after_item_change)
	hud.set_ground(items, current_player_entity)


func _on_inventory_changed(entity: Entity) -> void:
	if entity == current_player_entity:
		_update_inventory()
		_refresh_pending_interaction_choices(entity)
		_validate_ranged_mode()


## Journal note for a party member crossing an encumbrance band.
func _on_encumbrance_changed(level: Encumbrance.EncumbranceLevel, entity: Entity) -> void:
	Journal.encumbrance_changed(entity, level)


## Keeps the inventory footer up to date when the active entity's stats change,
## such as a future Strength buff changing the carry capacity.
func _connect_stats(entity: Entity) -> void:
	if _stats_entity == entity:
		return
	_disconnect_stats()
	if not is_instance_valid(entity):
		return
	_stats_entity = entity
	entity.stats_changed.connect(_on_active_stats_changed)
	entity.transient_effects_changed.connect(_on_active_transient_effects_changed)
	entity.afflictions_changed.connect(_on_active_afflictions_changed)


func _disconnect_stats() -> void:
	if is_instance_valid(_stats_entity):
		if _stats_entity.stats_changed.is_connected(_on_active_stats_changed):
			_stats_entity.stats_changed.disconnect(_on_active_stats_changed)
		if _stats_entity.transient_effects_changed.is_connected(
				_on_active_transient_effects_changed):
			_stats_entity.transient_effects_changed.disconnect(
					_on_active_transient_effects_changed)
		if _stats_entity.afflictions_changed.is_connected(
				_on_active_afflictions_changed):
			_stats_entity.afflictions_changed.disconnect(
					_on_active_afflictions_changed)
	_stats_entity = null


func _on_active_transient_effects_changed() -> void:
	if is_instance_valid(_stats_entity):
		hud.set_transient_effects(_stats_entity.get_active_transient_effects())


func _on_active_afflictions_changed() -> void:
	if is_instance_valid(_stats_entity):
		hud.set_afflictions(_stats_entity.get_afflictions())


func _on_active_stats_changed() -> void:
	_update_inventory()
	# Ground row labels judge the viewer's skills too ("(unskilled)"), so a
	# skill change must refresh them alongside the inventory rows.
	_update_ground()
	hud.set_grimoire(_stats_entity)
	_refresh_pending_interaction_choices(_stats_entity)


func _refresh_pending_interaction_choices(actor: Entity) -> void:
	if (not hud.has_confirmation()
			or _confirmation_kind != ConfirmationKind.INTERACTION):
		return
	var pending_actor: Entity = _confirmation_payload.get("entity") as Entity
	if (not is_instance_valid(actor) or actor != pending_actor
			or actor != current_player_entity):
		return
	var target: Base = _confirmation_payload.get("target") as Base
	if not is_instance_valid(target):
		_dismiss_confirmation()
		return
	var choices: Array[Dictionary] = target.get_interaction_choices(actor)
	if choices.is_empty():
		_dismiss_confirmation()
		return
	hud.show_choices(target.get_display_name(), choices)


func _on_inventory_selection_changed(item: Item) -> void:
	if not current_player_entity:
		return
	current_player_entity.current_inventory_item = item


func _on_inventory_item_activated(item: Item, button_index: int) -> void:
	# Right clicks open the item Action menu instead; this handler is the
	# Inventory double-left-click default action only.
	_cancel_held_move()
	if button_index != MOUSE_BUTTON_LEFT:
		return
	if (not is_instance_valid(current_player_entity)
			or not is_instance_valid(item)
			or not current_player_entity.inventory.has(item)
			or not turn_manager or not turn_manager.actions
			or not turn_manager.is_player_turn()
			or turn_manager.get_current_actor() != current_player_entity):
		return
	current_player_entity.current_inventory_item = item
	if item is GlassFlask:
		if turn_manager.actions.drink(current_player_entity, item):
			turn_manager.on_player_action()
		return
	if item.data is BookData or item.data is ScrollData:
		if turn_manager.actions.read(current_player_entity, item):
			turn_manager.on_player_action()
		return
	_request_equip(current_player_entity, item)


## Equips [param item] straight away when only one body slot can take it, or
## asks which compatible slot to use when several can. The chosen slot is
## applied by [method _resolve_confirmation].
func _request_equip(entity: Entity, item: Item) -> void:
	if (not is_instance_valid(entity) or not is_instance_valid(item)
			or not turn_manager or not turn_manager.actions):
		return
	var slot_choices: Array[AnatomyData] = entity.get_equip_slot_choices(item)
	if slot_choices.size() <= 1 or not hud:
		turn_manager.actions.equip(entity, item)
		turn_manager.on_player_action()
		return
	_confirmation_kind = ConfirmationKind.EQUIP_SLOT
	_confirmation_payload = {"entity": entity, "item": item}
	_cancel_held_move()
	var rows: Array[Dictionary] = []
	for slot: AnatomyData in slot_choices:
		rows.append(_make_equipment_slot_row(entity, slot))
	rows.append({"text": "Cancel", "meta": &"cancel", "dim": false})
	hud.show_choices(item.get_panel_name(), rows, false)


## A choice row naming [param slot] and whatever already occupies it.
func _make_equipment_slot_row(entity: Entity,
		slot: AnatomyData) -> Dictionary:
	var slot_name: String = slot.name
	if slot_name.is_empty():
		slot_name = String(slot.id)
	var subtitle: String = "Empty"
	var slot_items: Array[Item] = entity.get_equipped_items_in_slot(slot)
	if not slot_items.is_empty():
		subtitle = slot_items[0].get_panel_name()
		if slot_items.size() > 1:
			subtitle += " ×%d" % slot_items.size()
	return {"text": slot_name, "subtitle": subtitle, "meta": slot}


func _on_ground_items_activated(items: Array[Item]) -> void:
	_cancel_held_move()
	if (not is_instance_valid(current_player_entity)
			or not turn_manager or not turn_manager.is_player_turn()
			or turn_manager.get_current_actor() != current_player_entity):
		return
	if turn_manager.actions.take_stack(current_player_entity, items):
		turn_manager.on_player_action()


## Opens the Action panel for a right-clicked Ground or Inventory row. The
## choices come from [ItemActions] and are resolved by
## [method _resolve_confirmation] under [constant ConfirmationKind.ITEM_ACTION].
func _on_item_menu_requested(items: Array[Item], source: StringName) -> void:
	_cancel_held_move()
	var valid_items: Array[Item] = []
	for item: Item in items:
		if is_instance_valid(item):
			valid_items.append(item)
	var representative: Item = valid_items.front() if not valid_items.is_empty() else null
	var item_source: ItemActions.Source = (
			ItemActions.Source.GROUND if source == &"ground"
			else ItemActions.Source.INVENTORY)
	if (not is_instance_valid(current_player_entity)
			or not representative or not hud
			or not turn_manager or not turn_manager.actions
			or not turn_manager.is_player_turn()
			or turn_manager.get_current_actor() != current_player_entity):
		return
	if item_source == ItemActions.Source.INVENTORY:
		if not current_player_entity.inventory.has(representative):
			return
		current_player_entity.current_inventory_item = representative
	var choices: Array[Dictionary] = ItemActions.get_choices(
			current_player_entity, representative, item_source)
	if choices.is_empty():
		return
	_confirmation_kind = ConfirmationKind.ITEM_ACTION
	_confirmation_payload = {
		"entity": current_player_entity,
		"items": valid_items,
		"source": source,
	}
	hud.show_choices(representative.get_panel_name(), choices)


func _on_choice_activated(choice: Variant) -> void:
	_resolve_confirmation(choice)


## Opens the info modal for [param representative], the first item of the
## grouped stack [param items]; the stack's total quantity is shown.
## Cancels any held move or click-to-move and leaves aim mode, and spends
## no turn.
func _open_item_info(representative: Item, items: Array[Item]) -> void:
	_cancel_held_move()
	_exit_ranged_mode()
	if follow_camera:
		follow_camera.cancel_pan()
	if hud:
		hud.show_item_info(
				representative, HudItemRows.total_quantity(items))


## The info modal was dismissed by an outside click: swallow the second
## press of that click's double-click so it cannot reach the world.
func _on_info_dismissed_by_click() -> void:
	_suppress_left_double_click = true
	_suppress_right_double_click = true


## Every entity that reaches the board is watched for death, whether it came
## from the scene or was spawned at runtime.
func _on_element_registered(element: Base) -> void:
	if element is Entity:
		_connect_entity(element as Entity)


## Makes the visual lag behind the instant logical move. Elements without a
## polygon (doors, items, corpses) are left alone.
func _on_element_moved(element: Base, from_origin: Vector2i, _to_origin: Vector2i) -> void:
	if (not element or not element.polygon
			or Level.of(element) != active_level):
		return
	var animator: VisualAnimator = element.get_visual()
	if not animator:
		return
	animator.slide_from(Board.tile_to_world(from_origin, element.tile_size))


func _connect_entity(entity: Entity) -> void:
	if not is_instance_valid(entity) or entity.has_meta(&"death_connected"):
		return
	entity.set_meta(&"death_connected", true)
	entity.died.connect(func(source: Entity) -> void: _on_entity_died(entity, source))
	entity.leveled_up.connect(
			func(new_level: int) -> void: Journal.leveled_up(entity, new_level))


## Single death path: drop the loot, leave a corpse, update the party and the
## turn order, then remove the entity.
func _on_entity_died(entity: Entity, _source: Entity) -> void:
	if not is_instance_valid(entity) or entity.has_meta(&"death_handled"):
		return
	entity.set_meta(&"death_handled", true)
	var entity_level: Level = Level.of(entity)
	if entity == _stats_entity:
		_disconnect_stats()
	if turn_manager and turn_manager.actions:
		turn_manager.actions.drop_all_on_death(entity)
	var parent: Node = entity.get_parent()
	if parent:
		var cv: CorpseVisual = Helper.HUMANOID_CORPSE.instantiate()
		var corpse: Corpse = Corpse.create_from(entity)
		corpse.corpse_visual = cv
		cv.position = entity.position
		var level_decals: Node2D = entity_level.decals_node if entity_level else null
		var level_board: Board = entity_level.board if entity_level else board
		if not level_decals:
			parent.add_child(corpse)
			parent.add_child(cv)
		else:
			level_decals.add_child(corpse)
			level_decals.add_child(cv)
		if level_board:
			level_board.register(corpse)
	Journal.died(entity)
	var was_player: bool = entity == current_player_entity
	var next_player: Entity = null
	if was_player:
		for member: Entity in party:
			if is_instance_valid(member) and member != entity and not member.is_dead:
				next_player = member
				break
	party.erase(entity)
	if was_player:
		if next_player:
			_activate_level_for_player(next_player)
		else:
			no_player_left.emit()
			Journal.add("All is lost")
			_disable_input()
			current_player_entity = null
			if follow_camera:
				follow_camera.target = null
			hud.set_camera_detached(false)
			hud.set_character(null)
			hud.set_inventory([])
			hud.set_ground([])
			hud.set_transient_effects([])
			hud.set_afflictions([])
	if turn_manager:
		turn_manager.unregister_actor(entity)
	var died_entity_level: Level = Level.of(entity)
	var died_level_board: Board = died_entity_level.board if died_entity_level else board
	if died_level_board:
		died_level_board.unregister(entity)
	_refresh_live_levels()
	entity.queue_free()


func _disable_input() -> void:
	_input_disabled = true
	#set_process_unhandled_input(false)


func _dispel_fog_of_war() -> void:
	if fog_of_war:
		fog_of_war.mark_dirty()

func _take_item() -> void:
	if not current_player_entity:
		return
	var tiles_at: Array[Base] = board.get_elements_at(board.get_origin(current_player_entity))
	var selected_items: Array[Item] = hud.get_selected_ground_items()
	var items: Array[Item] = []
	for item: Item in selected_items:
		if tiles_at.has(item):
			items.append(item)
	if items.is_empty():
		for t: Base in tiles_at:
			if t is Item and (t as Item).data is ItemData:
				items.append(t as Item)
				break
	if items.is_empty():
		return
	turn_manager.actions.take_stack(current_player_entity, items)


## Switches the entity the player controls. Called by [TurnManager] when a
## playable actor's turn begins.
func set_active_player(entity: Entity) -> void:
	if not entity:
		return
	_exit_ranged_mode()
	var entity_level: Level = Level.of(entity)
	if entity_level:
		active_level = entity_level
		_update_level_visibility()
	current_player_entity = entity
	_connect_stats(entity)
	_update_inventory()
	_update_ground()
	_update_character()
	if fog_of_war:
		fog_of_war.mark_dirty()
		fog_of_war.refresh()
	AudioManager.set_listener_target(entity)


func transfer_entity(entity: Entity, target_level: Level, arrival: Stairs) -> bool:
	if (not is_instance_valid(entity) or entity.is_dead
			or not is_instance_valid(target_level) or not is_instance_valid(arrival)
			or not target_level.board or not target_level.entities_node):
		return _transfer_failure(
				"the entity, target level, arrival stairs, or target level nodes are unavailable.")
	var source_level: Level = Level.of(entity)
	if not source_level or not source_level.board or not source_level.entities_node:
		return _transfer_failure("the source level or its board/entity nodes are unavailable.")
	if Level.of(arrival) != target_level:
		return _transfer_failure("the arrival stairs do not belong to the requested target level.")
	var source_stairs: Stairs = _stairs_at(entity)
	var arrival_origin: Vector2i = target_level.board.get_origin(arrival)
	var arrival_result: Dictionary = _find_arrival_tile(
			target_level, entity, arrival_origin)
	if not arrival_result.get("found", false):
		return _transfer_failure(
				"no free walkable arrival tile in level %s." % target_level.name)
	var destination_origin: Vector2i = arrival_result["origin"]
	if entity.trapped_in:
		entity.trapped_in.release(entity)
	source_level.board.unregister(entity)
	source_level.entities_node.remove_child(entity)
	target_level.entities_node.add_child(entity)
	target_level.board.place(entity, destination_origin)
	if entity != current_player_entity:
		_refresh_live_levels()
		return true
	set_active_player(entity)
	_refresh_live_levels()
	var action: String = "descends"
	if source_stairs and source_stairs.direction == Helper.StairsDirection.UP:
		action = "climbs"
	var actor_name: String = (entity.display_name as StringName) if not entity.display_name.is_empty() else entity.name
	Journal.add("%s %s the stairs" % [actor_name, action])
	return true


func _transfer_failure(reason: String) -> bool:
	push_warning("Level transition failed: %s" % reason)
	return false


func _find_arrival_tile(level: Level, entity: Entity, origin: Vector2i) -> Dictionary:
	var bounds: Rect2i = Rect2i()
	var ground: TileMapLayer = level.get_node_or_null("Ground") as TileMapLayer
	if ground:
		bounds = ground.get_used_rect()
	if bounds.size == Vector2i.ZERO:
		var board_bounds: Rect2i = level.board.get_bounds()
		if board_bounds.size != Vector2i.ZERO:
			bounds = board_bounds.grow(4)
		else:
			bounds = Rect2i(origin - Vector2i.ONE, Vector2i.ONE * 3)
	var queue: Array[Vector2i] = [origin]
	var visited: Dictionary[Vector2i, bool] = {origin: true}
	while not queue.is_empty():
		var tile: Vector2i = queue.pop_front()
		if bounds.has_point(tile) and level.board.can_occupy(
				entity, tile, Helper.MoveMode.WALK):
			return {"found": true, "origin": tile}
		for direction: Vector2i in Board.NEIGHBOURS:
			var next_tile: Vector2i = tile + direction
			if visited.has(next_tile) or not bounds.has_point(next_tile):
				continue
			visited[next_tile] = true
			queue.append(next_tile)
	return {"found": false}


func _has_living_party_member(level: Level) -> bool:
	for member: Entity in party:
		if (is_instance_valid(member) and not member.is_dead
				and Level.of(member) == level):
			return true
	return false


func _refresh_live_levels() -> void:
	for level_value: Variant in levels.values():
		var level: Level = level_value as Level
		if not is_instance_valid(level):
			continue
		if is_level_live(level):
			if not level.is_inside_tree():
				add_child(level)
				level.ensure_references()
				level.setup(self)
		else:
			level.visible = false
			if level.get_parent() == self:
				remove_child(level)
	_update_level_visibility()
	if turn_manager and turn_manager.actions:
		turn_manager.refresh_live_actors()


func _update_level_visibility() -> void:
	for level_value: Variant in levels.values():
		var level: Level = level_value as Level
		if is_instance_valid(level):
			level.visible = is_level_live(level) and level == active_level


func _activate_level_for_player(entity: Entity) -> void:
	var target_level: Level = Level.of(entity)
	if not target_level:
		return
	if not target_level.is_inside_tree():
		add_child(target_level)
		target_level.ensure_references()
		target_level.setup(self)
	active_level = target_level
	set_active_player(entity)
	_refresh_live_levels()


## The brain attached to [param entity], if any.
func get_brain(entity: Entity) -> BrainComponent:
	if not entity:
		return null
	return entity.brain as BrainComponent


## Called by [EntityActions] after an element moved. Only the player reveals
## fog, so AI movement never uncovers the map.
func after_element_moved(element: Base) -> void:
	if element != current_player_entity:
		return
	_update_ground()
	_dispel_fog_of_war()


func after_item_change() -> void:
	_update_inventory()
	_update_ground()
