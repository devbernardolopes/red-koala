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
	&"switch_player_entity", &"wait", &"take", &"drop", &"interact",
	&"toggle_inventory", &"toggle_ground", &"toggle_journal",
	&"toggle_entity", &"toggle_grimoire",
	&"character_tab_previous", &"character_tab_next",
]
const LEVELS_DIR: String = "res://resources/levels/"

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

var current_filter: Control = null
var filter_list: Array[Control] = []
var _input_disabled: bool = false
## Direction the player is holding down, if any. Driven from [method _process].
var held_move: HeldMove = null
## Entity whose [signal Entity.stats_changed] currently drives the inventory
## footer. Tracked so switching the active player reconnects exactly once.
var _stats_entity: Entity = null
var _attack_prompt_attacker: Entity = null
var _attack_prompt_target: Entity = null

@onready var canvas_modulate: CanvasModulate = $CanvasModulate
@onready var filters: CanvasLayer = $Filters
@onready var hud: Hud = $Hud
@onready var turn_manager: TurnManager = $TurnManager

signal player_entity_changed
signal no_player_left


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

var wall_proxies: Array[Wall]:
	get:
		return active_level.wall_proxies if active_level else []


func get_level(level_data: LevelData) -> Level:
	if not level_data:
		push_warning("Universe has no initial LevelData.")
		return null
	if levels.has(level_data.id):
		return levels[level_data.id]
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
	_next_level_slot += 1
	active_level = level
	levels[level_data.id] = level
	add_child(level)
	level.ensure_references()
	return level


func _ready() -> void:
	held_move = HeldMove.new()
	active_level = get_level(initial_level)
	if active_level:
		party = active_level.party_members.duplicate()
		current_player_entity = active_level.starting_player
	if not current_player_entity:
		push_warning("No player entity!")
	if not party or party.is_empty():
		push_warning("No player party!")
	follow_camera = Helper.find_control(self, "FollowCamera")
	if not follow_camera:
		push_warning("No FollowCamera!")
	hud.inventory_selection_changed.connect(_on_inventory_selection_changed)
	Journal.speaker = current_player_entity
	if board:
		board.element_registered.connect(_on_element_registered)
		board.element_moved.connect(_on_element_moved)
		active_level.load_elements()
	if fog_of_war:
		fog_of_war.setup(active_level)
	AudioManager.set_listener_target(current_player_entity)
	if fog_of_war:
		fog_of_war.visible = true
	if canvas_modulate:
		canvas_modulate.visible = true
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
	turn_manager.actions.attack_confirmation_requested.connect(
			_on_attack_confirmation_requested)
	# Let the scene finish becoming ready first: brains initialize their
	# behavior trees against the scene root when it is ready.
	turn_manager.start.call_deferred()
	for member: Entity in party:
		if is_instance_valid(member):
			Journal.entered_dungeon(member)


func _input(event: InputEvent) -> void:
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
	if not held_move or not held_move.active:
		return
	if hud and hud.has_attack_confirmation():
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
		# CPU actors are acting. Keep the hold and let the cooldown run down so
		# the same entity can continue as soon as its turn comes back.
		held_move.cooldown = maxf(0.0, held_move.cooldown - delta)
		return
	if turn_manager.get_current_actor() != actor:
		# The held actor ran out of energy and another party member is up. It
		# must never drive somebody else's turn.
		_cancel_held_move()
		return
	held_move.cooldown -= delta
	if held_move.cooldown > 0.0:
		return
	var dir: Vector2i = _direction_from_action(held_move.action)
	if dir == Vector2i.ZERO:
		_cancel_held_move()
		return
	# TODO: Cancel here when a new hostile comes into view (interrupt).
	turn_manager.actions.bump(actor, dir)
	# The action layer resets this flag when the turn resolves, so read it now.
	if not turn_manager.actions.has_acted():
		_cancel_held_move()
		return
	var killed: bool = turn_manager.actions.last_attack_killed
	turn_manager.on_player_action()
	if killed:
		# Do not auto-walk into the loot the kill just dropped.
		_cancel_held_move()
		return
	held_move.cooldown = HeldMove.REPEAT_INTERVAL


func _unhandled_input(event: InputEvent) -> void:
	if _input_disabled:
		return
	# Any direction (which starts its own hold below) or turn/HUD action ends
	# the current hold before it is handled.
	if _hold_interrupted_by(event):
		_cancel_held_move()
	if hud.has_attack_confirmation():
		if event.is_action_pressed(&"interact"):
			_resolve_attack_confirmation()
			get_viewport().set_input_as_handled()
			return
		var prompt_move_action: StringName = _action_for_event(event)
		if prompt_move_action != &"" and not Input.is_action_pressed(&"inventory_modifier"):
			hud.dismiss_attack_confirmation()
		elif (event.is_action_pressed(&"switch_player_entity")
				or event.is_action_pressed(&"wait")
				or event.is_action_pressed(&"take")
				or event.is_action_pressed(&"drop")):
			hud.dismiss_attack_confirmation()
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
	# The contextual interact action equips or unequips inventory items.
	if event.is_action_pressed("interact"):
		var item: Item = current_player_entity.current_inventory_item
		if not item:
			return
		turn_manager.actions.equip(current_player_entity, item)
		turn_manager.on_player_action()
		get_viewport().set_input_as_handled()
		return
	
	var move_action: StringName = _action_for_event(event)
	if move_action == &"":
		return
	# Capture the actor before acting: resolving the turn may switch the active
	# player, but the hold belongs to whoever performed this first step.
	var actor: Entity = current_player_entity
	turn_manager.actions.bump(actor, _direction_from_action(move_action))
	if hud.has_attack_confirmation():
		get_viewport().set_input_as_handled()
		return
	# Read the flag before resolving the turn, which resets it.
	if not turn_manager.actions.has_acted():
		return
	var killed: bool = turn_manager.actions.last_attack_killed
	turn_manager.on_player_action()
	if not killed:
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


func _on_attack_confirmation_requested(attacker: Entity, target: Entity) -> void:
	if attacker != current_player_entity or not is_instance_valid(target):
		return
	_attack_prompt_attacker = attacker
	_attack_prompt_target = target
	_cancel_held_move()
	hud.show_attack_confirmation()


func _resolve_attack_confirmation() -> void:
	var accepted: bool = hud.get_attack_confirmation()
	hud.dismiss_attack_confirmation()
	var attacker: Entity = _attack_prompt_attacker
	var target: Entity = _attack_prompt_target
	_attack_prompt_attacker = null
	_attack_prompt_target = null
	if not accepted:
		return
	if (attacker != current_player_entity or not is_instance_valid(attacker)
			or not is_instance_valid(target) or target.is_dead):
		return
	if not turn_manager or not turn_manager.is_player_turn():
		return
	target.team = Helper.EntityTeam.FOE
	if turn_manager.actions.attack(attacker, target):
		turn_manager.on_player_action()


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


func _update_ground() -> void:
	if not current_player_entity:
		hud.set_ground([])
		return
	var items: Array[Item] = []
	for t: Base in board.get_elements_at(board.get_origin(current_player_entity)):
		if t is Item and (t as Item).data is ItemData:
			var item: Item = t as Item
			items.append(item)
			if not item.mystic_changed.is_connected(after_item_change):
				item.mystic_changed.connect(after_item_change)
	hud.set_ground(items)


func _on_inventory_changed(entity: Entity) -> void:
	if entity == current_player_entity:
		_update_inventory()
		_update_character()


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


func _disconnect_stats() -> void:
	if is_instance_valid(_stats_entity):
		if _stats_entity.stats_changed.is_connected(_on_active_stats_changed):
			_stats_entity.stats_changed.disconnect(_on_active_stats_changed)
	_stats_entity = null


func _on_active_stats_changed() -> void:
	_update_inventory()


func _on_inventory_selection_changed(item: Item) -> void:
	if not current_player_entity:
		return
	current_player_entity.current_inventory_item = item


## Every entity that reaches the board is watched for death, whether it came
## from the scene or was spawned at runtime.
func _on_element_registered(element: Base) -> void:
	if element is Entity:
		_connect_entity(element as Entity)


## Makes the visual lag behind the instant logical move. Elements without a
## polygon (doors, items, corpses) are left alone.
func _on_element_moved(element: Base, from_origin: Vector2i, _to_origin: Vector2i) -> void:
	if not element or not element.polygon:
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
			set_active_player(next_player)
		else:
			no_player_left.emit()
			Journal.add("All is lost")
			_disable_input()
			current_player_entity = null
			if follow_camera:
				follow_camera.target = null
			hud.set_character(null)
			hud.set_inventory([])
			hud.set_ground([])
	if turn_manager:
		turn_manager.unregister_actor(entity)
	var died_entity_level: Level = Level.of(entity)
	var died_level_board: Board = died_entity_level.board if died_entity_level else board
	if died_level_board:
		died_level_board.unregister(entity)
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
	var item: Item = hud.get_selected_ground_item()
	if not item or not tiles_at.has(item):
		item = null
		for t: Base in tiles_at:
			if t is Item and (t as Item).data is ItemData:
				item = t as Item
				break
	if not item:
		return
	turn_manager.actions.take(current_player_entity, item)


## Switches the entity the player controls. Called by [TurnManager] when a
## playable actor's turn begins.
func set_active_player(entity: Entity) -> void:
	if not entity:
		return
	current_player_entity = entity
	_connect_stats(entity)
	_update_inventory()
	_update_ground()
	_update_character()
	_dispel_fog_of_war()
	AudioManager.set_listener_target(entity)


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
	_update_ground()
