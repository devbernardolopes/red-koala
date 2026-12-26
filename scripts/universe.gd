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
	&"toggle_entity", &"toggle_grimoire", &"toggle_party",
	&"character_tab_previous", &"character_tab_next",
	&"use_stairs", &"action_menu", &"interact_target",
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
## Whether automated movement stops when a hostile that was not visible
## when the movement began comes into view: click-to-move paths and the
## repeated steps of a held direction key alike. Read on every step, so
## toggling it in the inspector during play takes effect on the next step.
@export var interrupt_movement_on_new_foe: bool = true
## Chance per world round for each burning cell to ignite each
## neighbouring flammable structure (phase 5b). Read live by
## [VolatileSystem] every tick, so playtesting can retune it.
@export_range(0.0, 1.0) var fire_spread_chance: float = 0.05
## Fire damage dice a burning structure takes each world round
## (material-scaled through the board); read live like the spread.
@export var fire_burn_dice_count: int = 1
@export var fire_burn_dice_sides: int = 6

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
	SELF_ACTION,
	JUMP_HAZARD,
	TERRAIN_ACTION,
	OBJECT_ACTION,
	SPELL_ACTION,
	ENTITY_ACTION,
	TILE_PICKER,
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
## Remaining tiles of the current TILE click-to-move route, planned once
## instead of re-running A* (and rebuilding path options) on every tile.
## Consumed in order while each next tile stays a legal neighbour step;
## cleared on cancel, on any failed/unexpected step, and whenever the
## cached route no longer connects. Blind movers reuse it too: validity
## for them is geometry only, never a peek at the real board, so planning
## still cannot leak unseen blockers (see [method _path_options_for]).
var _path_move_cached_path: Array[Vector2i] = []
var _path_move_cached_destination: Vector2i = Vector2i.ZERO
var _path_move_cache_valid: bool = false
var _mouse_tile_overlay: MouseTileOverlay = null
## The aim controller (see [AimController]): owns aim sessions, input,
## overlays and validation. Universe only forwards input to it while
## active and finishes the turn when a commit performs.
var aim_controller: AimController = null
var _suppress_left_double_click: bool = false
var _suppress_right_double_click: bool = false
var _mouse_tile_level: Level = null
var _mouse_tile: Vector2i = Vector2i.ZERO

@onready var canvas_modulate: CanvasModulate = $CanvasModulate
@onready var filters: CanvasLayer = $Filters
@onready var hud: Hud = $Hud
@onready var turn_manager: TurnManager = $TurnManager

signal player_entity_changed
signal party_changed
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
	aim_controller = AimController.new()
	aim_controller.name = "AimController"
	add_child(aim_controller)
	aim_controller.setup(self)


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
		existing.data = level_data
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
	level.data = level_data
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
	hud.spell_activated.connect(aim_controller.start_spell)
	hud.ground_items_activated.connect(_on_ground_items_activated)
	hud.item_menu_requested.connect(_on_item_menu_requested)
	hud.spell_menu_requested.connect(_on_spell_menu_requested)
	hud.character_entry_info_requested.connect(
			_on_character_entry_info_requested)
	hud.party_member_requested.connect(_on_party_member_requested)
	hud.party_panel.collapsed_changed.connect(_on_party_panel_collapsed_changed)
	hud.choice_activated.connect(_on_choice_activated)
	hud.outside_right_double_click.connect(_on_outside_right_double_click)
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
	for entity: Entity in party:
		# Setting the team fires the membership reconciliation, which marks
		# the entity playable and connects its party signals; the explicit
		# call afterwards covers members already authored as FRIEND (the
		# setter is a no-op for an unchanged value, so no signal fires).
		entity.team = Helper.EntityTeam.FRIEND
		_reconcile_party_membership(entity)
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
	turn_manager.actions.jump_hazard_confirmation_requested.connect(
			_on_jump_hazard_confirmation_requested)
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
	_update_mouse_tile_overlay()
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
	if (interrupt_movement_on_new_foe
			and _has_new_visible_hostile(actor, held_move.baseline_hostiles)):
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
		if aim_controller.is_active():
			aim_controller.cancel()
		else:
			aim_controller.start_ranged()
		get_viewport().set_input_as_handled()
		return
	if aim_controller.is_active():
		if aim_controller.handle_input(event):
			get_viewport().set_input_as_handled()
			return
	if event.is_action_pressed(&"reach_attack"):
		aim_controller.start_reach()
		get_viewport().set_input_as_handled()
		return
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
				# mode. Its first press opens the self (or underfoot
				# stairs/pad) panel, so those kinds must not swallow the
				# second press here. Other confirmation kinds keep their
				# usual behaviour. In the live game the HUD consumes the
				# press first and relays it through
				# _on_outside_right_double_click; this branch covers events
				# delivered here directly.
				var right_double_click_own_tile: bool = (
						mouse_event.button_index == MOUSE_BUTTON_RIGHT
						and mouse_event.double_click
						and _right_double_click_enters_ranged())
				if right_double_click_own_tile:
					_dismiss_confirmation()
					aim_controller.start_ranged()
				elif mouse_event.button_index == MOUSE_BUTTON_LEFT:
					_dismiss_confirmation()
				get_viewport().set_input_as_handled()
				return
			if mouse_event.button_index == MOUSE_BUTTON_LEFT:
				if _path_move_active:
					_cancel_held_move()
				elif not _try_instant_reach_strike(_world_tile_at_cursor()):
					_start_path_move(_world_tile_at_cursor())
			else:
				var clicked_tile: Vector2i = _world_tile_at_cursor()
				if (is_instance_valid(current_player_entity)
						and board
						and board.get_origin(current_player_entity) == clicked_tile):
					if mouse_event.double_click:
						aim_controller.start_ranged()
					else:
						_open_self_action_panel()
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
		# Enter (confirm) activates the selected row here, ahead of the
		# take handling below that the same key normally drives; E
		# (interact) keeps working as before.
		if (event.is_action_pressed(&"interact")
				or event.is_action_pressed(&"confirm")):
			_resolve_confirmation()
			get_viewport().set_input_as_handled()
			return
		if event.is_action_pressed(&"interact_target"):
			# Pressing the target key again toggles its panel closed
			# instead of dismissing below and reopening it.
			_dismiss_confirmation()
			get_viewport().set_input_as_handled()
			return
		# Directions select a row instead of dismissing the panel (or
		# moving the player); the HUD owns the row cycling.
		if _action_for_event(event) != &"":
			hud.handle_input(event)
			get_viewport().set_input_as_handled()
			return
		var keep_interaction_open: bool = (
				_confirmation_kind == ConfirmationKind.INTERACTION
				and event.is_action_pressed(&"toggle_inventory"))
		var underfoot_confirmation: bool = (
				_confirmation_kind == ConfirmationKind.STAIRS
				or _confirmation_kind == ConfirmationKind.TELEPORT_PAD)
		if underfoot_confirmation and event.is_action_pressed(&"use_stairs"):
			# Pressing the key again dismisses the panel instead of
			# reopening it below.
			_dismiss_confirmation()
			get_viewport().set_input_as_handled()
			return
		# Modal: any other gameplay interrupt is swallowed while the
		# panel is open. Dismissal is Escape, the Cancel row, an outside
		# click, or the toggles above.
		if _confirmation_swallows_gameplay(event) and not keep_interaction_open:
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
	if event.is_action_pressed(&"action_menu"):
		_open_self_action_panel()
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
				aim_controller.start_spell(selected_spell)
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
	# The keyboard equivalent of right-clicking something: open the
	# Action panel of the faced (or stood-on) door/wall without moving.
	# This is how a phasing player reaches those options, since bumping
	# through no longer prompts for them.
	if event.is_action_pressed(&"interact_target"):
		_open_target_interaction_panel()
		get_viewport().set_input_as_handled()
		return

	var move_action: StringName = _action_for_event(event)
	if move_action == &"":
		return
	# Capture the actor before acting: resolving the turn may switch the active
	# player, but the hold belongs to whoever performed this first step.
	var actor: Entity = current_player_entity
	# Baseline before the first step, so a foe revealed by that step counts
	# as new when the held repeats are checked in [_process_held_move].
	var baseline_hostiles: Array[Entity] = _visible_hostiles_for(actor)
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
		held_move.start(move_action, actor, baseline_hostiles)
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
	_path_move_cached_path.clear()
	_path_move_cache_valid = false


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
	if aim_controller.is_active():
		aim_controller.cancel()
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
	_path_move_take_identities.clear()
	_path_visible_hostiles.assign(_visible_hostiles_for(actor))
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


## A left click on a visible hostile within reach (but not adjacent,
## where the usual bump/path behaviour stays) strikes it at once
## instead of walking. Returns whether the click was spent striking.
func _try_instant_reach_strike(tile: Vector2i) -> bool:
	if (not is_instance_valid(current_player_entity) or not board
			or not turn_manager or not turn_manager.actions
			or not turn_manager.is_player_turn()
			or turn_manager.get_current_actor() != current_player_entity):
		return false
	var hostile: Entity = _visible_entity_at(tile)
	if not hostile or not Helper.are_hostile(current_player_entity, hostile):
		return false
	if board.can_reach_adjacent_attack(current_player_entity, hostile):
		return false
	if not board.can_reach_attack(
			current_player_entity, hostile,
			current_player_entity.get_melee_reach()):
		return false
	if turn_manager.actions.strike_tile(current_player_entity, tile):
		turn_manager.on_player_action()
	return true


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
			or not turn_manager or not turn_manager.is_player_turn()
			or turn_manager.get_current_actor() != current_player_entity):
		return
	# The player's own tile (including a wall tile a phasing player stands
	# on) is handled by the self Action panel before this signal fires;
	# never let the terrain panel below take that click.
	if board and board.get_origin(current_player_entity) == tile:
		return
	var candidates: Array[Dictionary] = _tile_action_candidates(tile)
	if candidates.size() > 1:
		_open_tile_picker_panel(tile, candidates)
		return
	if candidates.size() == 1:
		_open_tile_candidate_action(tile, candidates[0])
		return
	# No candidate was rediscovered on the tile (a caller-supplied target
	# from a direct call): dispatch the legacy target as before.
	if is_instance_valid(target):
		if target is Entity:
			_open_tile_candidate_action(tile, {"kind": &"entity", "target": target})
			return
		if not target.get_interaction_choices(
				current_player_entity).is_empty():
			_open_tile_candidate_action(tile, {
				"kind": &"interaction", "target": target})
			return
		if target.max_hp > 0:
			_open_tile_candidate_action(tile, {"kind": &"object", "target": target})
			return
	_open_terrain_action_panel(tile)


## Every element on [param tile] a right-click can act on, in picker
## order: other visible entities, interaction targets (doors, signs),
## breakable objects, grouped stacks of visible ground items, and the
## structure terrain. Visibility follows the same predicates the
## single-target panels used: perception for entities, fog plus
## visible/not concealed for elements and items, lit structure terrain.
func _tile_action_candidates(tile: Vector2i) -> Array[Dictionary]:
	var candidates: Array[Dictionary] = []
	if (not board or not is_instance_valid(current_player_entity)
			or (fog_of_war and not fog_of_war.is_tile_visible(tile))):
		return candidates
	for entity: Entity in _visible_entities_at(tile):
		candidates.append({"kind": &"entity", "target": entity})
	for element: Base in board.get_elements_at(tile):
		if (not is_instance_valid(element)
				or element == current_player_entity
				or element is Entity or element is Item
				or not element.visible or element.concealed):
			continue
		if element is Door and (element as Door).is_concealed_by_wall():
			continue
		if not element.get_interaction_choices(
				current_player_entity).is_empty():
			candidates.append({"kind": &"interaction", "target": element})
			continue
		if element.max_hp > 0 and (element.pushable or not element.walkable):
			candidates.append({"kind": &"object", "target": element})
	var visible_items: Array[Item] = _visible_items_at(tile)
	visible_items.sort_custom(HudItemRows.sort_items_by_name)
	for group: Dictionary in HudItemRows.group_items(
			visible_items, [], false):
		candidates.append({
			"kind": &"item",
			"items": group.get("items", []),
			"representative": group.get("item"),
		})
	if _visible_structure_terrain_at(tile):
		candidates.append({"kind": &"terrain"})
	return candidates


## Opens the Action panel for the one right-click candidate [param
## candidate] on [param tile], revalidating it (still valid, still on
## the tile, still visible) before dispatching to the panel or approach
## that candidate has always had. Used both for a lone candidate and
## when a picker entry is chosen; costs nothing itself.
func _open_tile_candidate_action(tile: Vector2i, candidate: Dictionary) -> void:
	if (not is_instance_valid(current_player_entity) or not board):
		return
	match StringName(candidate.get("kind", &"")):
		&"entity":
			var entity_target: Base = candidate.get("target") as Base
			if (entity_target is Entity
					and _visible_entities_at(tile).has(entity_target as Entity)):
				_open_entity_action_panel(entity_target as Entity)
		&"item":
			var candidate_items: Array[Item] = []
			for item_value: Variant in candidate.get("items", []):
				if (item_value is Item and is_instance_valid(item_value)
						and board.get_elements_at(tile).has(item_value as Item)):
					candidate_items.append(item_value as Item)
			if not candidate_items.is_empty():
				_open_ground_item_action_panel(tile, candidate_items)
		&"interaction":
			var interaction_target: Base = candidate.get("target") as Base
			if (not is_instance_valid(interaction_target)
					or not board.get_elements_at(tile).has(interaction_target)
					or interaction_target.get_interaction_choices(
							current_player_entity).is_empty()):
				return
			# A sign already in the player's lit field of view is read (or
			# inspected) in place, without walking to it: only the
			# distance-safe choices are offered here. Adjacent signs fall
			# through to the normal approach flow, which prompts on
			# arrival with Break included.
			if (interaction_target is Sign
					and not board.is_footprints_adjacent(
							current_player_entity, interaction_target)):
				var clicked_sign: Sign = interaction_target as Sign
				if clicked_sign.is_visible_to(current_player_entity):
					var sign_choices: Array[Dictionary] = []
					if clicked_sign.can_read(current_player_entity):
						sign_choices.append({
							"text": "Read", "meta": Sign.ACTION_READ})
					sign_choices.append({
						"text": "Info", "meta": Sign.ACTION_INFO})
					_cancel_held_move()
					_confirmation_kind = ConfirmationKind.INTERACTION
					_confirmation_payload = {
						"entity": current_player_entity,
						"target": interaction_target,
					}
					hud.show_choices(
							clicked_sign.get_display_name(), sign_choices)
				return
			_start_path_move(tile, interaction_target)
		&"object":
			var object_target: Base = candidate.get("target") as Base
			if (is_instance_valid(object_target)
					and board.get_elements_at(tile).has(object_target)
					and object_target.max_hp > 0):
				_open_object_action_panel(tile, object_target)
		&"terrain":
			_open_terrain_action_panel(tile)


## Opens the picker Action panel listing every candidate on [param
## tile]: choosing one opens that element's own panel (see
## [_open_tile_candidate_action]), resolved under
## [constant ConfirmationKind.TILE_PICKER] with row metas
## "tile_pick_<index>" into the payload's candidate list. Opening
## cancels any held or click-to-move movement and costs nothing.
func _open_tile_picker_panel(tile: Vector2i,
		candidates: Array[Dictionary]) -> void:
	if (not is_instance_valid(current_player_entity) or not turn_manager
			or not turn_manager.is_player_turn()
			or turn_manager.get_current_actor() != current_player_entity
			or not board or candidates.is_empty()):
		return
	_cancel_held_move()
	var rows: Array[Dictionary] = []
	for candidate_index: int in candidates.size():
		var candidate: Dictionary = candidates[candidate_index]
		var meta: StringName = StringName("tile_pick_%d" % candidate_index)
		match StringName(candidate.get("kind", &"")):
			&"entity":
				var picked_entity: Base = candidate.get("target") as Base
				rows.append({
					"text": (
						picked_entity.get_display_name()
						if is_instance_valid(picked_entity) else "?"),
					"subtitle": "Entity",
					"meta": meta,
				})
			&"item":
				var picked_items: Array[Item] = candidate.get("items", [])
				var picked_representative: Item = (
						candidate.get("representative") as Item)
				if (not is_instance_valid(picked_representative)
						and not picked_items.is_empty()):
					picked_representative = picked_items[0]
				if is_instance_valid(picked_representative):
					var item_row: Dictionary = HudItemRows.make_group_row({
						"item": picked_representative,
						"items": picked_items,
						"weight": 0.0,
					}, current_player_entity)
					item_row["meta"] = meta
					rows.append(item_row)
			&"interaction", &"object":
				var picked_target: Base = candidate.get("target") as Base
				rows.append({
					"text": (
						picked_target.get_display_name()
						if is_instance_valid(picked_target) else "?"),
					"subtitle": "Object",
					"meta": meta,
				})
			&"terrain":
				var terrain: TerrainData = _visible_structure_terrain_at(tile)
				rows.append({
					"text": terrain.name if terrain else "Terrain",
					"subtitle": "Terrain",
					"meta": meta,
				})
	if rows.is_empty():
		return
	var structure: TerrainData = _visible_structure_terrain_at(tile)
	_confirmation_kind = ConfirmationKind.TILE_PICKER
	_confirmation_payload = {
		"entity": current_player_entity,
		"cell": tile,
		"candidates": candidates,
	}
	hud.show_choices(structure.name if structure else "Tile", rows)


## Opens the Action panel for the other [param target] entity: Info
## always, free like every Info (see [method _resolve_confirmation]).
## Resolved under [constant ConfirmationKind.ENTITY_ACTION]. Opening
## costs nothing.
func _open_entity_action_panel(target: Entity) -> void:
	if (not is_instance_valid(current_player_entity) or not turn_manager
			or not turn_manager.actions or not turn_manager.is_player_turn()
			or turn_manager.get_current_actor() != current_player_entity
			or not is_instance_valid(target) or target == current_player_entity):
		return
	_cancel_held_move()
	_confirmation_kind = ConfirmationKind.ENTITY_ACTION
	_confirmation_payload = {
		"entity": current_player_entity,
		"target": target,
	}
	hud.show_choices(target.get_display_name(), [
		{"text": "Info", "meta": &"info"},
	])


## Opens the Action panel for ground [param items] picked by a tile
## right-click. Items lying on the player's own tile get the full
## Ground-Panel choices; anywhere else (the usual case, since the own
## tile opens the self panel) only the distance-safe Info is offered —
## Take/Drink/Read/Throw require the item on the actor's tile and
## would silently refuse from afar (see [EntityActions.take_stack]).
## Resolved under [constant ConfirmationKind.ITEM_ACTION] either way.
func _open_ground_item_action_panel(tile: Vector2i, items: Array[Item]) -> void:
	if (not is_instance_valid(current_player_entity) or not board
			or items.is_empty()):
		return
	var valid_items: Array[Item] = []
	for item: Item in items:
		if is_instance_valid(item):
			valid_items.append(item)
	if valid_items.is_empty():
		return
	if board.get_origin(current_player_entity) == tile:
		_on_item_menu_requested(valid_items, &"ground")
		return
	if (not turn_manager or not turn_manager.is_player_turn()
			or turn_manager.get_current_actor() != current_player_entity):
		return
	_cancel_held_move()
	_confirmation_kind = ConfirmationKind.ITEM_ACTION
	_confirmation_payload = {
		"entity": current_player_entity,
		"items": valid_items,
		"source": &"ground",
	}
	hud.show_choices(valid_items[0].get_panel_name(), [
		{"text": "Info", "meta": &"info"},
	])


func _visible_entities_at(tile: Vector2i) -> Array[Entity]:
	var entities: Array[Entity] = []
	if (not board or not is_instance_valid(current_player_entity)
			or (fog_of_war and not fog_of_war.is_tile_visible(tile))):
		return entities
	for element: Base in board.get_elements_at(tile):
		if (not element is Entity or element == current_player_entity
				or not is_instance_valid(element)):
			continue
		var entity: Entity = element as Entity
		# Concealment hides non-party entities from the player even on
		# lit tiles (the same rule FogOfWar presents with).
		if entity.concealed and not party.has(entity):
			continue
		if (turn_manager and turn_manager.perception
				and turn_manager.perception.can_see(current_player_entity, entity)):
			entities.append(entity)
	return entities


func _visible_entity_at(tile: Vector2i) -> Entity:
	var entities: Array[Entity] = _visible_entities_at(tile)
	return entities.front() if not entities.is_empty() else null


## The structure terrain on [param tile] (a wall, a tree, ...) when the
## tile is visible to the player, otherwise null.
func _visible_structure_terrain_at(tile: Vector2i) -> TerrainData:
	if not board or (fog_of_war and not fog_of_war.is_tile_visible(tile)):
		return null
	return board.get_structure(tile)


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


## Opens the self Action panel for the current player entity: its own
## actions (see [SelfActions]), resolved under
## [constant ConfirmationKind.SELF_ACTION]. Used by a right-click on the
## player's own tile and by the [code]action_menu[/code] key. Opening
## cancels any held or click-to-move movement and costs nothing.
func _open_self_action_panel() -> void:
	if (not is_instance_valid(current_player_entity) or not turn_manager
			or not turn_manager.actions or not turn_manager.is_player_turn()
			or turn_manager.get_current_actor() != current_player_entity):
		return
	_cancel_held_move()
	var stairs: Stairs = _stairs_at(current_player_entity)
	var pad: TeleportPad = null
	if not stairs and board:
		pad = _usable_teleport_pad_at(board.get_origin(current_player_entity))
	var choices: Array[Dictionary] = SelfActions.get_choices(
			current_player_entity, {"stairs": stairs, "pad": pad})
	if choices.is_empty():
		return
	_confirmation_kind = ConfirmationKind.SELF_ACTION
	_confirmation_payload = {
		"entity": current_player_entity,
		"choices": choices,
		"stairs": stairs,
		"pad": pad,
	}
	hud.show_choices(current_player_entity.get_display_name(), choices)


## Opens the Action panel for what the current player faces (or stands
## on): the keyboard/controller equivalent of right-clicking it, forced
## through the same prompt resolution a bump uses. This is how a
## phasing player reaches door/wall options, since bumping through
## phasable elements no longer prompts for them. Costs nothing; no
## promptable target means nothing happens.
func _open_target_interaction_panel() -> void:
	if (not is_instance_valid(current_player_entity) or not turn_manager
			or not turn_manager.actions or not turn_manager.is_player_turn()
			or turn_manager.get_current_actor() != current_player_entity
			or not board or aim_controller.is_active()):
		return
	_cancel_held_move()
	var actor: Entity = current_player_entity
	var origin: Vector2i = board.get_origin(actor)
	var facing_tile: Vector2i = origin + Helper.direction_from_facing(actor.facing)
	for tile: Vector2i in [facing_tile, origin]:
		if turn_manager.actions.prompt_interaction_at(actor, tile, true):
			return
		# An already-damaged structure is struck directly, as a bump
		# would strike it, instead of prompting again.
		var terrain: TerrainData = board.get_terrain(tile)
		if (terrain and terrain.breakable and terrain.max_hp > 0
				and board.get_terrain_damage(tile) > 0):
			if (turn_manager.actions.break_terrain(actor, tile)
					and turn_manager.actions.has_acted()):
				turn_manager.on_player_action()
			return
		# The same for an already-damaged choice-less object.
		var damaged_object: Base = board.get_damageable_object_at(tile)
		if damaged_object and not damaged_object.is_intact():
			if (turn_manager.actions.break_object(actor, damaged_object)
					and turn_manager.actions.has_acted()):
				turn_manager.on_player_action()
			return


## Opens the Action panel for the structure terrain on [param tile] (a
## wall tile, say): Break when the terrain is breakable and the player
## can strike it from where it stands (next to it, or within a reach
## weapon's clear line), and Info always. Resolved under
## [constant ConfirmationKind.TERRAIN_ACTION]; the reach check runs
## again at resolution (see [method _actor_can_break_structure_at]).
## Opening cancels any held or click-to-move movement and costs
## nothing; a wall tile the player itself stands on (phasing) never
## reaches here, because right-clicking the player's own tile opens
## the self panel instead.
func _open_terrain_action_panel(tile: Vector2i) -> void:
	if (not is_instance_valid(current_player_entity) or not turn_manager
			or not turn_manager.actions or not turn_manager.is_player_turn()
			or turn_manager.get_current_actor() != current_player_entity
			or not board):
		return
	if board.get_origin(current_player_entity) == tile:
		return
	var terrain: TerrainData = _visible_structure_terrain_at(tile)
	if not terrain:
		return
	_cancel_held_move()
	var choices: Array[Dictionary] = []
	if (terrain.breakable and terrain.max_hp > 0
			and _actor_can_break_structure_at(current_player_entity, tile)):
		choices.append({"text": "Break", "meta": &"break"})
	choices.append({"text": "Info", "meta": &"info"})
	_confirmation_kind = ConfirmationKind.TERRAIN_ACTION
	_confirmation_payload = {
		"entity": current_player_entity,
		"cell": tile,
	}
	hud.show_choices(terrain.name, choices)


## Opens the Action panel for the breakable object [param target] (a chest,
## a crate, ...): Break when the player can strike it from where they stand
## (next to it, or within a reach weapon's clear line — the same check the
## terrain panel uses, re-run at resolution), and Info always. Resolved
## under [constant ConfirmationKind.OBJECT_ACTION]. Opening cancels any
## held or click-to-move movement and costs nothing.
func _open_object_action_panel(tile: Vector2i, target: Base) -> void:
	if (not is_instance_valid(current_player_entity) or not turn_manager
			or not turn_manager.actions or not turn_manager.is_player_turn()
			or turn_manager.get_current_actor() != current_player_entity
			or not board or not is_instance_valid(target)):
		return
	_cancel_held_move()
	var choices: Array[Dictionary] = []
	if (target.is_breakable()
			and _actor_can_break_structure_at(current_player_entity, tile)):
		choices.append({"text": "Break", "meta": &"break"})
	choices.append({"text": "Info", "meta": &"info"})
	_confirmation_kind = ConfirmationKind.OBJECT_ACTION
	_confirmation_payload = {
		"entity": current_player_entity,
		"target": target,
	}
	hud.show_choices(target.get_display_name(), choices)


## Whether [param actor]'s footprint touches [param tile] without
## standing on it: the reach from which a bump (and its break prompt) can
## strike the tile.
func _actor_adjacent_to_tile(actor: Entity, tile: Vector2i) -> bool:
	if not is_instance_valid(actor) or not board:
		return false
	var origin: Vector2i = board.get_origin(actor)
	if Board.footprints_overlap(origin, actor.tile_size, tile, 1):
		return false
	return (Board.footprint_gap(origin, actor.tile_size, tile, 1)
			== Vector2i.ZERO)


## Whether [param actor] can break the structure on [param tile] from
## where it stands, for the terrain Action panel: next to the tile (the
## historical bump reach), or within its melee reach on a clear line
## whose target may be the breakable structure itself (see
## [method Board.reach_line_clear]). Checked both when the panel's
## Break choice is built and when it is resolved, so a stale panel
## cannot strike from out of reach. The strike itself goes through
## [method EntityActions.break_terrain] and does not move the actor.
func _actor_can_break_structure_at(actor: Entity, tile: Vector2i) -> bool:
	if not is_instance_valid(actor) or not board:
		return false
	if _actor_adjacent_to_tile(actor, tile):
		return true
	var origin: Vector2i = board.get_origin(actor)
	return board.reach_line_clear(
			origin, tile, actor.get_melee_reach(), true)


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
	if (interrupt_movement_on_new_foe
			and _has_new_visible_hostile(actor, _path_visible_hostiles)):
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
	# A right-click approach deliberately interrupts with the target's
	# panel; ordinary travel (including into a phasable door/wall for a
	# phasing mover) must not.
	var force_interaction_prompts: bool = (
			_path_move_kind == PathMoveKind.INTERACTION)
	# At reach (but not adjacent) the finishing action is a deliberate
	# reach strike at the target, not a bump step toward it.
	var reach_strike_attempted: bool = false
	if (finish_action and _path_move_kind == PathMoveKind.BUMP
			and _path_move_target is Entity
			and not board.can_reach_adjacent_attack(actor, _path_move_target)
			and board.can_reach_attack(
					actor, _path_move_target, actor.get_melee_reach())):
		reach_strike_attempted = true
		turn_manager.actions.strike_tile(
				actor, board.get_origin(_path_move_target))
	if not reach_strike_attempted:
		turn_manager.actions.bump(
				actor, direction, false, allow_interaction_prompts,
				force_interaction_prompts, force_interaction_prompts)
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
			# The bump just taught this route a blocker: replan afresh.
			_path_move_cached_path.clear()
			_path_move_cache_valid = false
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
		var reach_now: bool = board.can_reach_adjacent_attack(
				actor, _path_move_target)
		if (not reach_now and _path_move_kind == PathMoveKind.BUMP
				and _path_move_target is Entity):
			reach_now = board.can_reach_attack(
					actor, _path_move_target, actor.get_melee_reach())
		if reach_now:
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
	return _next_cached_tile_direction(actor, origin)


## The next step of a TILE click-to-move: follow the cached route while it
## still connects (each tile a legal neighbour step from the actor; for
## non-blind actors also still steppable on the real board, since a tile
## revealed blocked since planning must replan rather than bump), and
## replan with [method _find_known_path] only once it stops connecting.
func _next_cached_tile_direction(actor: Entity,
		origin: Vector2i) -> Vector2i:
	if (_path_move_cache_valid
			and _path_move_cached_destination == _path_move_destination
			and not _path_move_cached_path.is_empty()):
		var step: Vector2i = _path_move_cached_path.front() - origin
		if (step != Vector2i.ZERO and absi(step.x) <= 1 and absi(step.y) <= 1
				and (_is_blind_actor(actor)
						or board.can_step(actor, step, actor.get_move_mode()))):
			_path_move_cached_path.pop_front()
			return step
		_path_move_cached_path.clear()
		_path_move_cache_valid = false
	var path: Array[Vector2i] = _find_known_path(actor, _path_move_destination)
	if path.is_empty():
		return Vector2i.ZERO
	var direction: Vector2i = path.front() - origin
	_path_move_cached_path = path
	_path_move_cached_destination = _path_move_destination
	_path_move_cache_valid = true
	_path_move_cached_path.pop_front()
	return direction


## Hostiles [param actor] can currently see, or an empty array when there
## is no perception to ask.
func _visible_hostiles_for(actor: Entity) -> Array[Entity]:
	var result: Array[Entity] = []
	if (not is_instance_valid(actor) or not turn_manager
			or not turn_manager.perception):
		return result
	return turn_manager.perception.visible_hostiles(actor)


## Whether a hostile is visible to [param actor] that is not among
## [param baseline_hostiles], the hostiles seen when a movement began.
func _has_new_visible_hostile(actor: Entity,
		baseline_hostiles: Array[Entity]) -> bool:
	for hostile: Entity in _visible_hostiles_for(actor):
		if not baseline_hostiles.has(hostile):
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
	# Party-visible tiles come from the fog's own lit set (the same source
	# [_visible_tiles_for] and the remembered blockers use) instead of a
	# fresh per-actor [method Perception.visible_tiles] trace: path
	# options are rebuilt per plan, and the trace cost a line-of-sight
	# walk per FOV tile on every click-to-move step.
	for tile: Vector2i in fog_of_war.get_visible_tiles():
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


## Whether an aim session may start for the current player entity:
## their turn, no open panel or modal, and a board.
func can_start_aim() -> bool:
	if hud and (hud.has_confirmation() or hud.has_info_panel()):
		return false
	return (is_instance_valid(current_player_entity)
			and turn_manager != null and turn_manager.is_player_turn()
			and turn_manager.get_current_actor() == current_player_entity
			and board != null)


## Whether aim mode is currently active (see [AimController]).
func is_aim_active() -> bool:
	return aim_controller != null and aim_controller.is_active()


## Spends the player turn after a successful aim commit, leaves aim
## mode and rebuilds the panels that action may have changed. Called by
## [AimController] when a commit performs.
func finish_aim_action() -> void:
	turn_manager.on_player_action()
	aim_controller.cancel()
	_update_inventory()
	_update_ground()
	_update_character()


## Cancels any held move or click-to-move path; for [AimController],
## which starts sessions through this universe's held-move state.
func cancel_held_move() -> void:
	_cancel_held_move()


## The shared left double-click suppression flag, read and written by
## [AimController] (aim clicks) and this universe (world/info clicks).
func is_left_double_click_suppressed() -> bool:
	return _suppress_left_double_click


func set_left_double_click_suppressed(value: bool) -> void:
	_suppress_left_double_click = value


## Whether [param event] is a gameplay interrupt the open confirmation
## panel must swallow (see the confirmation block in
## [method _unhandled_input]). Directional input is handled there as
## row selection and never reaches this check.
func _confirmation_swallows_gameplay(event: InputEvent) -> bool:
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
	if aim_controller.is_active():
		aim_controller.cancel()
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


## A jump whose predicted landing is hazardous asks first. Aim (when the
## leap came from jump aim) ends here; accepting performs the jump with
## the prompt suppressed. See [method EntityActions.jump].
func _on_jump_hazard_confirmation_requested(entity: Entity,
		direction: Vector2i, title: String) -> void:
	if entity != current_player_entity:
		return
	aim_controller.cancel()
	_confirmation_kind = ConfirmationKind.JUMP_HAZARD
	_confirmation_payload = {
		"entity": entity,
		"direction": direction,
	}
	_cancel_held_move()
	hud.show_choices(title, [
		{"text": "Leap", "meta": true},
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
		# Info is free like item/terrain Info (see below): only the modal
		# opens, so it needs no turn check. Every other choice does.
		var choosing_interaction_info: bool = (
				choice is StringName and StringName(choice) == &"info")
		if (not choosing_interaction_info
				and (not is_instance_valid(interaction_actor) or not turn_manager
				or not turn_manager.is_player_turn()
				or turn_manager.get_current_actor() != interaction_actor)):
			return
	if (kind == ConfirmationKind.EQUIP_SLOT
			or kind == ConfirmationKind.SCROLL_TARGET):
		var equip_actor: Entity = payload.get("entity") as Entity
		if (not is_instance_valid(equip_actor) or not turn_manager
				or not turn_manager.actions
				or not turn_manager.is_player_turn()
				or turn_manager.get_current_actor() != equip_actor):
			return
	# A dimmed self-action or spell-action row refuses without closing
	# the panel or spending the turn: floating label plus journal line only.
	if (kind == ConfirmationKind.SELF_ACTION
			or kind == ConfirmationKind.SPELL_ACTION) and choice is StringName:
		var self_actor: Entity = payload.get("entity") as Entity
		var self_choices: Array = payload.get("choices", [])
		for row_value: Variant in self_choices:
			if not row_value is Dictionary:
				continue
			var row: Dictionary = row_value as Dictionary
			if (row.get("meta") == choice and bool(row.get("dim", false))
					and is_instance_valid(self_actor)):
				var refusal_text: String = String(row.get("refusal", "CAN'T"))
				self_actor.show_floating_label(refusal_text)
				Journal.add(refusal_text)
				return
	if kind == ConfirmationKind.SELF_ACTION:
		var self_actor: Entity = payload.get("entity") as Entity
		if (not is_instance_valid(self_actor) or not turn_manager
				or not turn_manager.actions
				or not turn_manager.is_player_turn()
				or turn_manager.get_current_actor() != self_actor):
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
	if kind == ConfirmationKind.SPELL_ACTION:
		var spell_actor: Entity = payload.get("entity") as Entity
		var choosing_spell_info: bool = (
				choice is StringName and StringName(choice) == &"info")
		if (not choosing_spell_info
				and (not is_instance_valid(spell_actor) or not turn_manager
				or not turn_manager.is_player_turn()
				or turn_manager.get_current_actor() != spell_actor)):
			return
	if kind == ConfirmationKind.TERRAIN_ACTION:
		var terrain_actor: Entity = payload.get("entity") as Entity
		var choosing_terrain_info: bool = (
				choice is StringName and StringName(choice) == &"info")
		if (not choosing_terrain_info
				and (not is_instance_valid(terrain_actor) or not turn_manager
						or not turn_manager.actions
						or not turn_manager.is_player_turn()
						or turn_manager.get_current_actor() != terrain_actor)):
			return
	if kind == ConfirmationKind.OBJECT_ACTION:
		var object_actor: Entity = payload.get("entity") as Entity
		var choosing_object_info: bool = (
				choice is StringName and StringName(choice) == &"info")
		if (not choosing_object_info
				and (not is_instance_valid(object_actor) or not turn_manager
				or not turn_manager.actions
				or not turn_manager.is_player_turn()
				or turn_manager.get_current_actor() != object_actor)):
			return
	if kind == ConfirmationKind.ENTITY_ACTION:
		var entity_actor: Entity = payload.get("entity") as Entity
		var choosing_entity_info: bool = (
				choice is StringName and StringName(choice) == &"info")
		if (not choosing_entity_info
				and (not is_instance_valid(entity_actor) or not turn_manager
				or not turn_manager.actions
				or not turn_manager.is_player_turn()
				or turn_manager.get_current_actor() != entity_actor)):
			return
	# Choosing a tile-picker entry costs nothing itself (the panel it
	# opens revalidates turn and reach), so only a stale actor refuses;
	# Cancel always dismisses.
	if kind == ConfirmationKind.TILE_PICKER:
		var picker_actor: Entity = payload.get("entity") as Entity
		var choosing_cancel: bool = (
				choice is StringName and StringName(choice) == &"cancel")
		if (not choosing_cancel
				and (not is_instance_valid(picker_actor) or not turn_manager
						or not turn_manager.is_player_turn()
						or turn_manager.get_current_actor() != picker_actor)):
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
	# Spell Info is free like item Info: it only dismisses the menu and
	# opens the modal for the spell.
	if (kind == ConfirmationKind.SPELL_ACTION
			and choice is StringName and StringName(choice) == &"info"):
		var spell_info_spell: SpellData = payload.get("spell") as SpellData
		var spell_info_actor: Entity = payload.get("entity") as Entity
		_dismiss_confirmation()
		if spell_info_spell:
			_open_spell_info(spell_info_spell, spell_info_actor)
		return
	# Terrain Info is free like item Info: it only dismisses the menu and
	# opens the modal for the structure still standing on the cell.
	if (kind == ConfirmationKind.TERRAIN_ACTION
			and choice is StringName and StringName(choice) == &"info"):
		var terrain_info_cell: Vector2i = payload.get("cell", Vector2i.ZERO)
		_dismiss_confirmation()
		_open_terrain_info(terrain_info_cell)
		return
	# Object Info is free the same way, whether it came from the object
	# Action panel or a door's interaction choices: dismiss the menu and
	# open the modal for the object.
	if ((kind == ConfirmationKind.OBJECT_ACTION
			or kind == ConfirmationKind.INTERACTION)
			and choice is StringName and StringName(choice) == &"info"):
		var object_info_target: Base = payload.get("target") as Base
		_dismiss_confirmation()
		if is_instance_valid(object_info_target):
			_open_object_info(object_info_target)
		return
	# Entity Info is free the same way: dismiss the menu and open the
	# modal for the entity still standing there.
	if (kind == ConfirmationKind.ENTITY_ACTION
			and choice is StringName and StringName(choice) == &"info"):
		var entity_info_target: Base = payload.get("target") as Base
		_dismiss_confirmation()
		if entity_info_target is Entity and is_instance_valid(entity_info_target):
			_open_entity_info(entity_info_target as Entity)
		return
	# Reading a sign is free like Info (no turn, no XP): dismiss the menu
	# and open its message modal, revalidating at resolution that the
	# sign still stands, the reader can still read it, and it is still
	# in their lit field of view.
	if (kind == ConfirmationKind.INTERACTION
			and choice is StringName and StringName(choice) == &"read"):
		var read_target: Base = payload.get("target") as Base
		var read_actor: Entity = payload.get("entity") as Entity
		_dismiss_confirmation()
		if read_target is Sign and is_instance_valid(read_actor):
			var read_sign: Sign = read_target as Sign
			if (read_sign.can_read(read_actor)
					and read_sign.is_visible_to(read_actor)):
				_open_sign_info(read_sign)
		return
	_dismiss_confirmation()
	if kind == ConfirmationKind.TILE_PICKER:
		if not choice is StringName:
			return
		var pick_text: String = String(choice)
		if pick_text == &"cancel" or not pick_text.begins_with("tile_pick_"):
			return
		var pick_candidates: Array = payload.get("candidates", [])
		var pick_index: int = pick_text.trim_prefix("tile_pick_").to_int()
		if pick_index < 0 or pick_index >= pick_candidates.size():
			return
		var pick_candidate: Dictionary = pick_candidates[pick_index]
		var pick_cell: Vector2i = payload.get("cell", Vector2i.ZERO)
		_open_tile_candidate_action(pick_cell, pick_candidate)
		return
	if kind == ConfirmationKind.SPELL_ACTION:
		if not choice is StringName:
			return
		if StringName(choice) == &"cancel":
			return
		var spell_action_spell: SpellData = payload.get("spell") as SpellData
		var spell_action_actor: Entity = payload.get("entity") as Entity
		if (not spell_action_spell or not is_instance_valid(spell_action_actor)
				or not aim_controller):
			return
		if StringName(choice) == &"cast":
			aim_controller.start_spell(spell_action_spell)
		return
	if kind == ConfirmationKind.TERRAIN_ACTION:
		if not choice is StringName:
			return
		var terrain_action_id: StringName = choice
		if terrain_action_id == &"cancel":
			return
		var terrain_entity: Entity = payload.get("entity") as Entity
		var terrain_cell: Vector2i = payload.get("cell", Vector2i.ZERO)
		if (not is_instance_valid(terrain_entity) or not turn_manager
				or not turn_manager.actions):
			return
		if (terrain_action_id == &"break"
				and _actor_can_break_structure_at(
						terrain_entity, terrain_cell)
				and turn_manager.actions.break_terrain(
						terrain_entity, terrain_cell)):
			turn_manager.on_player_action()
		return
	if kind == ConfirmationKind.OBJECT_ACTION:
		if not choice is StringName:
			return
		var object_action_id: StringName = choice
		if object_action_id == &"cancel":
			return
		var object_entity: Entity = payload.get("entity") as Entity
		var object_target: Base = payload.get("target") as Base
		if (not is_instance_valid(object_entity) or not is_instance_valid(object_target)
				or not turn_manager or not turn_manager.actions or not board):
			return
		if (object_action_id == &"break"
				and _actor_can_break_structure_at(
						object_entity, board.get_origin(object_target))
				and turn_manager.actions.break_object(
						object_entity, object_target)):
			turn_manager.on_player_action()
		return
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
				aim_controller.start_throw(
						item_entity, representative, throw_source)
			&"zap":
				if representative is Wand and aim_controller:
					aim_controller.start_wand(
							item_entity, representative as Wand)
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
	if kind == ConfirmationKind.JUMP_HAZARD:
		if not accepted:
			return
		var jump_entity: Entity = payload.get("entity") as Entity
		var jump_direction: Vector2i = payload.get("direction") as Vector2i
		if (not is_instance_valid(jump_entity) or jump_entity.is_dead
				or not turn_manager or not turn_manager.actions):
			return
		if turn_manager.actions.jump(jump_entity, jump_direction, true):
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
	if kind == ConfirmationKind.SELF_ACTION:
		if not choice is StringName:
			return
		var self_choice_id: StringName = choice
		if self_choice_id == &"cancel":
			return
		var self_entity: Entity = payload.get("entity") as Entity
		var self_stairs: Stairs = payload.get("stairs") as Stairs
		var self_pad: TeleportPad = payload.get("pad") as TeleportPad
		if (not is_instance_valid(self_entity) or not turn_manager
				or not turn_manager.actions):
			return
		match self_choice_id:
			# Waiting goes through request_wait, which spends the turn
			# itself; the stairs/pad choices execute directly (the panel
			# choice is the confirmation, so no second prompt). Jump
			# only enters aim mode here, for free.
			&"wait":
				turn_manager.request_wait()
			&"jump":
				aim_controller.start_jump()
			&"strike":
				aim_controller.start_reach()
			&"use_stairs":
				if (is_instance_valid(self_stairs)
						and turn_manager.actions.use_stairs(
								self_entity, self_stairs)):
					turn_manager.on_player_action()
			&"use_teleport_pad":
				if (is_instance_valid(self_pad)
						and turn_manager.actions.use_teleport_pad(
								self_entity, self_pad)):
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
	if party.has(entity):
		# Equipment changes alter the member's Party panel preview.
		_update_party()
	if entity == current_player_entity:
		_update_inventory()
		_refresh_pending_interaction_choices(entity)
		aim_controller.validate()


## Journal note for a party member crossing an encumbrance band.
func _on_encumbrance_changed(level: Encumbrance.EncumbranceLevel, entity: Entity) -> void:
	Journal.encumbrance_changed(entity, level)


## Reconciles party membership with [param entity]'s team: a living FRIEND
## is a party member, anyone else is not. This is the single join/leave path
## (authored seeds, recruitment, defection); death routes through
## [method _remove_party_member] as well.
func _reconcile_party_membership(entity: Entity) -> void:
	if not is_instance_valid(entity):
		return
	if entity.is_dead or entity.team != Helper.EntityTeam.FRIEND:
		if party.has(entity) or entity.has_meta(&"party_joined"):
			_remove_party_member(entity)
		return
	if not party.has(entity):
		party.append(entity)
	if not entity.has_meta(&"party_joined"):
		entity.set_meta(&"party_joined", true)
		entity.is_playable = true
		if not entity.inventory_changed.is_connected(
				_on_inventory_changed.bind(entity)):
			entity.inventory_changed.connect(_on_inventory_changed.bind(entity))
		if not entity.encumbrance_changed.is_connected(
				_on_encumbrance_changed.bind(entity)):
			entity.encumbrance_changed.connect(
					_on_encumbrance_changed.bind(entity))
		_connect_entity(entity)
	if not is_instance_valid(current_player_entity):
		# Joining an empty party (recruitment after a wipe) resumes control
		# with the new member so the game is not left input-dead.
		_input_disabled = false
		set_active_player(entity)
	party_changed.emit()
	_update_party()


## Removes [param entity] from the party: it stops being playable, its party
## signals disconnect, and control passes to the next member when it held it
## (or the game-over path runs when nobody is left).
func _remove_party_member(entity: Entity) -> void:
	if not is_instance_valid(entity):
		return
	if not party.has(entity) and not entity.has_meta(&"party_joined"):
		return
	var was_controlled: bool = entity == current_player_entity
	var next_player: Entity = null
	if was_controlled:
		# Party membership is the source of truth (reconciliation removes
		# members the moment their team changes), so no team re-check here.
		for member: Entity in party:
			if (member != entity and is_instance_valid(member)
					and not member.is_dead):
				next_player = member
				break
	party.erase(entity)
	if entity.has_meta(&"party_joined"):
		entity.remove_meta(&"party_joined")
	entity.is_playable = false
	if entity.inventory_changed.is_connected(_on_inventory_changed.bind(entity)):
		entity.inventory_changed.disconnect(_on_inventory_changed.bind(entity))
	if entity.encumbrance_changed.is_connected(
			_on_encumbrance_changed.bind(entity)):
		entity.encumbrance_changed.disconnect(
				_on_encumbrance_changed.bind(entity))
	if entity == _stats_entity:
		_disconnect_stats()
	# Hand control over before cancelling a held turn: cancelling resumes
	# the turn loop, which must already see the next controlled member or
	# it would defer everybody forever looking for a prompt that (from its
	# point of view) belongs to the member that just left.
	if was_controlled:
		if next_player:
			_activate_level_for_player(next_player)
		else:
			_handle_no_player_left()
	if turn_manager:
		turn_manager.on_party_membership_removed(entity)
	party_changed.emit()
	_update_party()


func _handle_no_player_left() -> void:
	no_player_left.emit()
	Journal.add("All is lost")
	_disable_input()
	current_player_entity = null
	if follow_camera:
		follow_camera.target = null
	if is_instance_valid(hud):
		hud.set_camera_detached(false)
		hud.set_character(null)
		hud.set_inventory([])
		hud.set_ground([])
		hud.set_transient_effects([])
		hud.set_afflictions([])


## Pushes the current party (with per-member switch eligibility) to the HUD.
func _update_party() -> void:
	if not is_instance_valid(hud):
		return
	var members: Array[Entity] = []
	for member: Entity in party:
		if is_instance_valid(member) and not member.is_dead:
			members.append(member)
	var eligible: Array[Entity] = []
	if is_instance_valid(turn_manager):
		for member: Entity in members:
			if turn_manager.can_control_now(member):
				eligible.append(member)
	hud.set_party(members, current_player_entity, eligible)


## The Party panel asks to take control of [param entity]; the turn manager
## decides whether the switch is legal right now (player prompt, member able
## to act this pass). Anything it refuses is a silent no-op.
func _on_party_member_requested(entity: Entity) -> void:
	if not is_instance_valid(entity) or entity == current_player_entity:
		return
	if turn_manager:
		turn_manager.select_party_member(entity)


func _on_party_panel_collapsed_changed(is_collapsed: bool) -> void:
	if not is_collapsed:
		_update_party()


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
	# A sign panel opened at a distance must not regain its Break choice
	# on refresh: breaking still requires walking up to it.
	if target is Sign and board and not board.is_footprints_adjacent(actor, target):
		var filtered_choices: Array[Dictionary] = []
		for choice: Dictionary in choices:
			if choice.get("meta") != Sign.ACTION_BREAK:
				filtered_choices.append(choice)
		choices = filtered_choices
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


## Opens the Action panel for a right-clicked Grimoire row: Cast (dimmed
## with a NO MANA refusal while the spell is unaffordable, like the
## self-action panel's dimmed rows) and Info. Cast enters the same aim
## session as double-clicking the row; Info is free and resolves without
## a turn check (see [method _resolve_confirmation]).
func _on_spell_menu_requested(spell: SpellData) -> void:
	_cancel_held_move()
	if (not spell or not is_instance_valid(current_player_entity)
			or not hud or not turn_manager
			or not turn_manager.is_player_turn()
			or turn_manager.get_current_actor() != current_player_entity):
		return
	var can_afford: bool = Spells.can_afford(spell, current_player_entity)
	var cast_row: Dictionary = {
		"text": "Cast", "meta": &"cast", "dim": not can_afford}
	if not can_afford:
		cast_row["refusal"] = "NO MANA"
	var choices: Array[Dictionary] = [
		cast_row,
		{"text": "Info", "meta": &"info", "dim": false},
	]
	_confirmation_kind = ConfirmationKind.SPELL_ACTION
	_confirmation_payload = {
		"entity": current_player_entity,
		"spell": spell,
		"choices": choices,
	}
	hud.show_choices(_spell_panel_name(spell), choices)


## Display name of [param spell] for panel titles, matching the
## Grimoire rows (see Hud.set_grimoire).
func _spell_panel_name(spell: SpellData) -> String:
	if not spell:
		return "Spell"
	if not spell.name.is_empty():
		return spell.name
	return String(spell.id).replace("_", " ").capitalize()


func _on_choice_activated(choice: Variant) -> void:
	_resolve_confirmation(choice)


## Whether a right double-click on the player's own tile should dismiss
## the open self/underfoot panel into ranged aim instead of cancelling
## it: the panel kinds a right-click on the own tile opens.
func _right_double_click_enters_ranged() -> bool:
	return ((_confirmation_kind == ConfirmationKind.SELF_ACTION
			or _confirmation_kind == ConfirmationKind.STAIRS
			or _confirmation_kind == ConfirmationKind.TELEPORT_PAD)
			and is_instance_valid(current_player_entity)
			and board
			and board.get_origin(current_player_entity)
					== _world_tile_at_cursor())


## A right double-click outside the open Action panel, relayed by the
## HUD (which consumes the press before _unhandled_input can see it).
## On the player's own tile under a self/underfoot panel it dismisses
## into ranged aim (start_ranged journals "nothing to shoot" when the
## actor has no ranged option); anywhere else it is the usual cancel.
func _on_outside_right_double_click() -> void:
	if _right_double_click_enters_ranged():
		_dismiss_confirmation()
		aim_controller.start_ranged()
	else:
		_resolve_confirmation(&"cancel")


## Opens the info modal for [param representative], the first item of the
## grouped stack [param items]; the stack's total quantity is shown.
## Cancels any held move or click-to-move and leaves aim mode, and spends
## no turn.
func _open_item_info(representative: Item, items: Array[Item]) -> void:
	_cancel_held_move()
	aim_controller.cancel()
	if follow_camera:
		follow_camera.cancel_pan()
	if hud:
		hud.show_item_info(
				representative, HudItemRows.total_quantity(items))


## Opens the info modal for [param spell] as [param viewer] would cast
## it. Cancels any held move or click-to-move and leaves aim mode, and
## spends no turn.
func _open_spell_info(spell: SpellData, viewer: Entity = null) -> void:
	_cancel_held_move()
	if aim_controller:
		aim_controller.cancel()
	if follow_camera:
		follow_camera.cancel_pan()
	if hud:
		hud.show_spell_info(spell, viewer)


## Opens the info modal for a right-clicked Character Skills or
## Properties entry (see [method HudCharacterPanel.entry_at]). Cancels
## any held move or click-to-move and leaves aim mode, and spends no
## turn, whichever entity the sheet is showing.
func _on_character_entry_info_requested(entry: Dictionary) -> void:
	_cancel_held_move()
	if aim_controller:
		aim_controller.cancel()
	if follow_camera:
		follow_camera.cancel_pan()
	if not hud:
		return
	match String(entry.get("kind", "")):
		"skill":
			var info_skill: SkillData = entry.get("skill") as SkillData
			if info_skill:
				hud.show_skill_info(
						info_skill, entry.get("entity") as Entity)
		"property":
			var info_property: PropertyData = (
					entry.get("property") as PropertyData)
			if info_property:
				hud.show_property_info(
						info_property, entry.get("sources", []))


## Opens the info modal for the structure standing on [param cell],
## previewing its tile. Cancels any held move or click-to-move and leaves
## aim mode, and spends no turn.
func _open_terrain_info(cell: Vector2i) -> void:
	if not board:
		return
	var terrain: TerrainData = board.get_structure(cell)
	if not terrain:
		return
	_cancel_held_move()
	aim_controller.cancel()
	if follow_camera:
		follow_camera.cancel_pan()
	var tile_set: TileSet = null
	if active_level:
		active_level.ensure_references()
		if active_level.walls_node:
			tile_set = active_level.walls_node.tile_set
	if hud:
		var resolved: Dictionary = board.resolve_structure_tile(cell)
		var shown_source_id: int = -1
		var shown_coords: Vector2i = Vector2i.ZERO
		if not bool(resolved.get("keep_variant", true)):
			shown_source_id = int(resolved.get("source_id", -1))
			shown_coords = resolved.get("atlas_coords", Vector2i.ZERO)
		hud.show_terrain_info(
				terrain, board.get_terrain_damage(cell), tile_set,
				shown_source_id, shown_coords)


## Opens the info modal for [param target_entity] with its essential
## current state. Cancels any held move or click-to-move and leaves aim
## mode, and spends no turn.
func _open_entity_info(target_entity: Entity) -> void:
	if not is_instance_valid(target_entity):
		return
	_cancel_held_move()
	aim_controller.cancel()
	if follow_camera:
		follow_camera.cancel_pan()
	if hud:
		hud.show_entity_info(target_entity)


## Opens the info modal for the breakable object [param target_object].
## Cancels any held move or click-to-move and leaves aim mode, and spends
## no turn.
func _open_object_info(target_object: Base) -> void:
	if not is_instance_valid(target_object):
		return
	_cancel_held_move()
	aim_controller.cancel()
	if follow_camera:
		follow_camera.cancel_pan()
	if hud:
		hud.show_object_info(target_object)


## Opens the modal showing [param _sign]'s carved message. Cancels any held
## move or click-to-move and leaves aim mode, and spends no turn.
func _open_sign_info(_sign: Sign) -> void:
	if not is_instance_valid(_sign):
		return
	_cancel_held_move()
	aim_controller.cancel()
	if follow_camera:
		follow_camera.cancel_pan()
	if hud:
		hud.show_sign_info(_sign)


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
	if not is_instance_valid(entity):
		return
	if not entity.has_meta(&"team_connected"):
		entity.set_meta(&"team_connected", true)
		entity.team_changed.connect(
				func(_previous: Helper.EntityTeam, _new: Helper.EntityTeam) -> void:
					_reconcile_party_membership(entity))
	if entity.has_meta(&"death_connected"):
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
	_remove_party_member(entity)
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
	aim_controller.cancel()
	var entity_level: Level = Level.of(entity)
	if entity_level:
		active_level = entity_level
		_update_level_visibility()
	current_player_entity = entity
	_connect_stats(entity)
	_update_inventory()
	_update_ground()
	_update_character()
	_update_party()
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
		_update_party()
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
