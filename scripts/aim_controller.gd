class_name AimController
extends Node2D

## Owns the aim mode extracted from [Universe]: ranged weapons, wands,
## spells and thrown items all aim through one generic session.
##
## A session ([method _begin_session]) carries a [enum Kind], the acting
## entity, the actual tiles that may be committed to, a direction
## resolver (direction -> tile or none, for keyboard/controller input)
## and a commit callable (tile -> performed). The existing kinds are
## configurations of that model; new aim types (jump, reach) only supply
## tiles, a resolver and a commit. Overlay pools, click handling,
## right-click cancel, double-click suppression (the shared flag lives
## on the universe, see below) and per-frame validation live here;
## Universe forwards input while active and finishes the turn when a
## commit performs (see [method Universe.finish_aim_action]).

enum Kind {
	RANGED,
	MAGIC_DIRECTION,
	MAGIC_CONFIRM,
	MAGIC_AREA,
	THROW,
	JUMP,
	REACH,
}

## Highlight color for jump predictions, distinct from the ranged red
## and throw orange pools.
const JUMP_OVERLAY_COLOR: Color = Color(0.55, 0.95, 0.55, 0.82)

## Highlight color for reach lines, distinct from the other pools.
const REACH_OVERLAY_COLOR: Color = Color(0.95, 0.85, 0.55, 0.82)

## Blast preview colors: affected cells, and the distinct centre cell.
const AREA_OVERLAY_COLOR: Color = Color(1.0, 0.7, 0.1, 0.8)
const AREA_CENTRE_OVERLAY_COLOR: Color = Color(1.0, 1.0, 0.65, 0.95)

## The eight aim directions, in overlay assignment order.
const DIRECTIONS: Array[Vector2i] = [
	Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT,
	Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(1, 1),
]

var _universe: Universe = null
var _active: bool = false
var _kind: Kind = Kind.RANGED
var _actor: Entity = null
var _source: MagicSource = null
var _valid_tiles: Dictionary[Vector2i, bool] = {}
var _resolver: Callable = Callable()
var _commit: Callable = Callable()
var _validator: Callable = Callable()
## Tile the interact key commits to (the caster's own tile for magic).
var _has_interact_tile: bool = false
var _interact_tile: Vector2i = Vector2i.ZERO
var _throw_item: Item = null
var _throw_source: StringName = &""
var _throw_traces: Dictionary[Vector2i, Array] = {}
## Directional/confirm highlights (nine: neighbours plus self), created
## in [_ready] as the scene _ready used to create them on the universe.
var _ranged_overlays: Array[MouseTileOverlay] = []
## Throw highlights, grown lazily up to every trace tile.
var _throw_overlays: Array[MouseTileOverlay] = []
## Jump prediction highlights (one per direction), created in [_ready].
var _jump_overlays: Array[MouseTileOverlay] = []
## Per-direction jump plans (see EntityActions.plan_jump), by direction.
var _jump_plans: Dictionary[Vector2i, Dictionary] = {}
## Reach line highlights, grown lazily like the throw pool.
var _reach_overlays: Array[MouseTileOverlay] = []
## Blast preview highlights, grown lazily up to the blast's cell count.
var _area_overlays: Array[MouseTileOverlay] = []


## Binds the controller to its universe. Called by [Universe._init] so
## the controller exists even where a test subclass skips _ready.
func setup(owner_universe: Universe) -> void:
	_universe = owner_universe


func _ready() -> void:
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
	for index: int in range(9):
		var jump_overlay: MouseTileOverlay = MouseTileOverlay.new()
		jump_overlay.name = "JumpTileOverlay%d" % index
		jump_overlay.z_index = 101
		jump_overlay.overlay_color = JUMP_OVERLAY_COLOR
		jump_overlay.visible = false
		add_child(jump_overlay)
		_jump_overlays.append(jump_overlay)


func _process(_delta: float) -> void:
	if not _active:
		return
	validate()
	_update_overlays()


func is_active() -> bool:
	return _active


func get_kind() -> Kind:
	return _kind


func get_actor() -> Entity:
	return _actor


## The actual tiles a commit may target, keyed by tile.
func get_valid_tiles() -> Dictionary[Vector2i, bool]:
	return _valid_tiles


func get_throw_item() -> Item:
	return _throw_item


## Starts aiming the equipped ranged loadout or wand of the current
## player entity, as the [code]toggle_ranged[/code] key and a right
## double-click on the player's own tile do.
func start_ranged() -> void:
	if _active:
		return
	if not _universe or not _universe.can_start_aim():
		return
	var actor: Entity = _universe.current_player_entity
	var wand: Wand = Wands.resolve_wand(actor)
	if wand == null and not Ranged.can_use(actor):
		# Nothing to shoot or zap: a reach weapon still has its aim mode.
		if actor.get_melee_reach() > 1:
			start_reach()
			return
		Journal.add("There is nothing to shoot, throw or zap.")
		return
	if wand != null:
		_begin_wand_session(actor, wand)
		return
	_begin_session(actor, Kind.RANGED, null)


## Starts aiming one specific equipped [param wand] for [param entity],
## as the inventory Action menu's Zap choice does. Unlike
## [method start_ranged] the wand is never re-resolved, so zapping the
## right-clicked wand works even alongside a bow loadout or other wands.
func start_wand(entity: Entity, wand: Wand) -> void:
	if _active:
		return
	if not _universe or not _universe.can_start_aim():
		return
	if (not is_instance_valid(entity) or not is_instance_valid(wand)
			or entity != _universe.current_player_entity
			or not Wands.get_equipped_wands(entity).has(wand)):
		return
	_begin_wand_session(entity, wand)


## Begins the aim session for [param wand] wielded by [param actor]:
## area effects with charges aim a blast centre, DIRECTION effects aim
## a direction, and everything else (SELF and empty wands) confirms on
## the caster's tile only.
func _begin_wand_session(actor: Entity, wand: Wand) -> void:
	var effect: MysticEffectData = Wands.get_effect(wand)
	if effect == null:
		Journal.nothing_happened(actor)
		push_warning("Wand %s has no effect for its mystic modifier"
				% wand.get_display_name())
		return
	var source: MagicSource = MagicSource.from_wand(wand, effect)
	var kind: Kind = Kind.MAGIC_DIRECTION
	if (effect.get_target_kind() == Helper.SpellTarget.AREA
			and wand.has_charges()):
		kind = Kind.MAGIC_AREA
	elif (not wand.has_charges()
			or effect.get_target_kind() != Helper.SpellTarget.DIRECTION):
		# SELF and empty wands confirm on the caster's tile only.
		kind = Kind.MAGIC_CONFIRM
	_begin_session(actor, kind, source)


## Starts aiming the selected spell from the Grimoire. Direction spells
## get the 8-neighbour overlay plus the caster's own tile (self-target);
## area spells get point aiming with a blast preview; everything else
## confirms on the caster's tile only.
func start_spell(spell: SpellData) -> void:
	if not spell:
		return
	if _active:
		cancel()
	if not _universe or not _universe.can_start_aim():
		return
	var actor: Entity = _universe.current_player_entity
	if not Spells.knows(spell, actor):
		return
	if not Spells.can_afford(spell, actor):
		Journal.spell_no_mana(actor, spell)
		return
	var effect: SpellSkillLevel = Spells.get_effect(spell, actor)
	if effect == null:
		Journal.nothing_happened(actor)
		return
	var source: MagicSource = MagicSource.from_spell(spell, effect)
	var kind: Kind = Kind.MAGIC_CONFIRM
	if effect.get_target_kind() == Helper.SpellTarget.AREA:
		kind = Kind.MAGIC_AREA
	elif effect.get_target_kind() == Helper.SpellTarget.DIRECTION:
		kind = Kind.MAGIC_DIRECTION
	_begin_session(actor, kind, source)


## Starts aiming a throw of [param item] by [param entity], entered from
## the item Action menu's Throw choice. Validation runs first, with
## feedback, so refusals (CAN'T THROW, CAN'T REACH, TOO HEAVY) label
## immediately and aim never opens.
func start_throw(entity: Entity, item: Item, source: StringName) -> void:
	if _active:
		return
	if not _universe or not _universe.can_start_aim():
		return
	if (not is_instance_valid(entity) or not is_instance_valid(item)
			or not _universe.turn_manager
			or not _universe.turn_manager.actions):
		return
	if not _universe.turn_manager.actions.validate_throw(entity, item):
		return
	_begin_throw_session(entity, item, source)


## Starts aiming a jump for the current player entity. Entering (and
## cancelling) costs nothing; the jump itself is committed through
## [method EntityActions.jump].
func start_jump() -> bool:
	if _active:
		return false
	if not _universe or not _universe.can_start_aim():
		return false
	var actor: Entity = _universe.current_player_entity
	if not actor.can_jump():
		return false
	if (not _universe.turn_manager
			or not _universe.turn_manager.actions):
		return false
	_begin_session(actor, Kind.JUMP, null)
	return true


## Starts aiming a reach strike for the current player entity, when
## its melee weapon reaches beyond one tile. Entering (and cancelling)
## costs nothing; commits go through [method EntityActions.strike_tile].
func start_reach() -> bool:
	if _active:
		return false
	if not _universe or not _universe.can_start_aim():
		return false
	var actor: Entity = _universe.current_player_entity
	if actor.get_melee_reach() <= 1:
		return false
	if (not _universe.turn_manager
			or not _universe.turn_manager.actions):
		return false
	_begin_session(actor, Kind.REACH, null)
	return true


## Ends the session without spending a turn, hiding every overlay.
func cancel() -> void:
	_active = false
	_actor = null
	_kind = Kind.RANGED
	_source = null
	_throw_item = null
	_throw_source = &""
	_throw_traces.clear()
	_jump_plans.clear()
	_valid_tiles.clear()
	_resolver = Callable()
	_commit = Callable()
	_validator = Callable()
	_has_interact_tile = false
	if _universe:
		_universe.set_left_double_click_suppressed(false)
	for ranged_overlay: MouseTileOverlay in _ranged_overlays:
		if is_instance_valid(ranged_overlay):
			ranged_overlay.visible = false
	for throw_overlay: MouseTileOverlay in _throw_overlays:
		if is_instance_valid(throw_overlay):
			throw_overlay.visible = false
	for jump_overlay: MouseTileOverlay in _jump_overlays:
		if is_instance_valid(jump_overlay):
			jump_overlay.visible = false
	for reach_overlay: MouseTileOverlay in _reach_overlays:
		if is_instance_valid(reach_overlay):
			reach_overlay.visible = false
	for area_overlay: MouseTileOverlay in _area_overlays:
		if is_instance_valid(area_overlay):
			area_overlay.visible = false


## Handles one input event while active. Returns true when the event was
## consumed by aiming; command actions (wait, take, ...) cancel aim and
## return false so the universe processes them normally, as before.
func handle_input(event: InputEvent) -> bool:
	if not _active:
		return false
	if _universe.hud and _universe.hud.has_confirmation():
		cancel()
	if event is InputEventMouseButton:
		var mouse_event: InputEventMouseButton = event as InputEventMouseButton
		if mouse_event.pressed:
			if mouse_event.button_index == MOUSE_BUTTON_RIGHT:
				cancel()
				return true
			if mouse_event.button_index == MOUSE_BUTTON_LEFT:
				if (mouse_event.double_click
						and _universe.is_left_double_click_suppressed()):
					_universe.set_left_double_click_suppressed(false)
					return true
				handle_click(_universe._world_tile_at_cursor())
				return true
	var direction_action: StringName = _action_for_event(event)
	if direction_action != &"":
		var direction: Vector2i = _direction_from_action(direction_action)
		fire_direction(direction)
		return true
	if _has_interact_tile and event.is_action_pressed(&"interact"):
		_perform_commit(_interact_tile, true)
		return true
	if _command_pressed(event):
		cancel()
		return false
	return false


## Commits at [param clicked_tile] when it is a valid aim tile;
## anywhere else cancels aim for free and suppresses the follow-up
## double-click.
func handle_click(clicked_tile: Vector2i) -> void:
	if (not _active or not is_instance_valid(_actor)
			or not _universe or not _universe.board):
		cancel()
		return
	# Jump clicks resolve by direction: the adjacent tile or the
	# predicted landing tile of a planned direction both commit it.
	if _kind == Kind.JUMP:
		var jump_dir: Vector2i = _jump_direction_for_tile(clicked_tile)
		var jump_plan: Dictionary = _jump_plans.get(jump_dir, {})
		if (jump_dir != Vector2i.ZERO and not jump_plan.is_empty()
				and bool(jump_plan.get("valid", false))):
			_perform_commit(clicked_tile, false)
		else:
			cancel()
			_universe.set_left_double_click_suppressed(true)
		return
	if _valid_tiles.has(clicked_tile):
		var confirm_style: bool = (
				_kind == Kind.MAGIC_CONFIRM
				or ((_kind == Kind.MAGIC_DIRECTION
						or _kind == Kind.MAGIC_AREA)
						and clicked_tile == _actor_origin()))
		_perform_commit(clicked_tile, confirm_style)
	else:
		cancel()
		_universe.set_left_double_click_suppressed(true)


## Commits along [param direction] through the session's resolver (the
## keyboard/controller aim path).
func fire_direction(direction: Vector2i) -> void:
	if (not _active or not is_instance_valid(_actor)
			or not _universe or not _universe.turn_manager
			or not _universe.turn_manager.actions):
		return
	if _resolver.is_null():
		return
	var resolved: Array = _resolver.call(direction)
	if resolved.is_empty() or not bool(resolved[0]):
		return
	var resolved_tile: Vector2i = resolved[1]
	_perform_commit(resolved_tile, false)


## Ends the session when the aim is no longer usable: the actor died,
## changed, left the active level, it is no longer their turn, or the
## kind-specific validator (loadout, throw item, wand, mana) fails.
func validate() -> void:
	if not _active:
		return
	var aim_valid: bool = false
	if is_instance_valid(_actor) and not _validator.is_null():
		aim_valid = bool(_validator.call())
	if (not is_instance_valid(_actor)
			or _actor.is_dead
			or _actor != _universe.current_player_entity
			or not _universe.turn_manager
			or not _universe.turn_manager.is_player_turn()
			or _universe.turn_manager.get_current_actor() != _actor
			or not aim_valid
			or (_universe.active_level
					and Level.of(_actor) != _universe.active_level)):
		cancel()


## Resolves [param direction] to [tile, valid] through the resolver.
func resolve_direction(direction: Vector2i) -> Array:
	if not _active or _resolver.is_null():
		return [false, Vector2i.ZERO]
	return _resolver.call(direction)


func _begin_session(actor: Entity, kind: Kind, source: MagicSource,
		throw_item: Item = null, throw_source: StringName = &"") -> void:
	_universe.cancel_held_move()
	_active = true
	_actor = actor
	_kind = kind
	_source = source
	_throw_item = throw_item
	_throw_source = throw_source
	_valid_tiles.clear()
	_throw_traces.clear()
	_commit = Callable(self, "_commit_by_kind")
	_validator = Callable(self, "_aim_valid")
	_resolver = Callable(self, "_resolve_none")
	var origin: Vector2i = _universe.board.get_origin(actor)
	_has_interact_tile = (
			kind == Kind.MAGIC_CONFIRM or kind == Kind.MAGIC_DIRECTION
			or kind == Kind.MAGIC_AREA)
	_interact_tile = origin
	match kind:
		Kind.RANGED:
			_fill_adjacent_tiles(origin, false)
			_resolver = Callable(self, "_resolve_adjacent")
		Kind.MAGIC_DIRECTION:
			_fill_adjacent_tiles(origin, true)
			_resolver = Callable(self, "_resolve_adjacent")
		Kind.MAGIC_CONFIRM:
			_valid_tiles[origin] = true
		Kind.MAGIC_AREA:
			_fill_area_tiles(actor, source.effect.max_range if source else 0)
			_resolver = Callable(self, "_resolve_area_direction")
		Kind.THROW:
			_fill_throw_tiles(actor, throw_item)
			_resolver = Callable(self, "_resolve_throw")
		Kind.JUMP:
			_fill_jump_tiles(actor)
			_resolver = Callable(self, "_resolve_jump")
		Kind.REACH:
			_fill_reach_tiles(actor)
			_resolver = Callable(self, "_resolve_reach")
	_update_overlays()


func _begin_throw_session(entity: Entity, item: Item,
		source: StringName) -> void:
	_begin_session(entity, Kind.THROW, null, item, source)


## Whether [param tile] holds a breakable structure terrain or a damageable
## object a shot or effect can stop at and damage, worth aiming at even
## though the tile itself is projectile-solid.
func _is_breakable_structure(board: Board, tile: Vector2i) -> bool:
	if not board:
		return false
	return (board.is_breakable_structure(tile)
			or board.get_damageable_object_at(tile) != null)


## Adjacent actual tiles a direction may commit to, projectile-solid
## rules applied, in [constant DIRECTIONS] order (origin last when
## [param include_origin]). A breakable structure tile stays valid even
## though it is solid, so it can be targeted (including adjacent ones);
## the diagonal corner rule still applies to it.
func _fill_adjacent_tiles(origin: Vector2i, include_origin: bool) -> void:
	var board: Board = _universe.board
	if not board:
		return
	for direction: Vector2i in DIRECTIONS:
		var tile: Vector2i = origin + direction
		if (board.is_projectile_solid(tile)
				and not _is_breakable_structure(board, tile)):
			continue
		if direction.x != 0 and direction.y != 0:
			if (board.is_projectile_solid(origin + Vector2i(direction.x, 0))
					or board.is_projectile_solid(
							origin + Vector2i(0, direction.y))):
				continue
		_valid_tiles[tile] = true
	if include_origin:
		_valid_tiles[origin] = true


## Fills the throw traces for the eight directions from [param origin]:
## every tile of each projectile trace (stopping at blockers and at the
## first living entity) becomes a valid tile, and every direction
## resolves through its trace.
func _fill_throw_tiles(entity: Entity, item: Item) -> void:
	var board: Board = _universe.board
	var origin: Vector2i = board.get_origin(entity)
	for direction: Vector2i in DIRECTIONS:
		var trace: Dictionary = board.trace_projectile(
				origin, direction, Throwing.get_range(entity, item), entity)
		var path: Array = trace.get("path", [])
		_throw_traces[direction] = path
		for tile_value: Variant in path:
			var tile: Vector2i = tile_value
			if tile != origin:
				_valid_tiles[tile] = true
		# The blocking cell itself is clickable when a thrown weapon
		# would stop at (and damage) a breakable structure there; tiles
		# short of it stay valid and reach nothing past the throw's own
		# trace, so aiming short never hits the wall.
		if trace.has("blocked"):
			var blocked_cell: Vector2i = trace.get("blocked", Vector2i.ZERO)
			if _is_breakable_structure(board, blocked_cell):
				_valid_tiles[blocked_cell] = true


## Adjacent-tile resolver for ranged and directional-magic sessions.
func _resolve_adjacent(direction: Vector2i) -> Array:
	var tile: Vector2i = _actor_origin() + direction
	return [_valid_tiles.has(tile), tile]


## Throw resolver: the last tile of the direction's trace, or the
## adjacent tile when the trace is blocked at the first step.
func _resolve_throw(direction: Vector2i) -> Array:
	var origin: Vector2i = _actor_origin()
	var path: Array = _throw_traces.get(direction, [])
	if path.is_empty():
		return [false, Vector2i.ZERO]
	var tile: Vector2i = origin + direction
	if path.size() > 1:
		tile = path.back()
	return [true, tile]


func _resolve_none(_direction: Vector2i) -> Array:
	return [false, Vector2i.ZERO]


## Plans every direction's jump and marks each valid direction's
## predicted landing tile.
func _fill_jump_tiles(actor: Entity) -> void:
	var actions: EntityActions = _universe.turn_manager.actions
	for direction: Vector2i in DIRECTIONS:
		var plan: Dictionary = actions.plan_jump(actor, direction)
		_jump_plans[direction] = plan
		if bool(plan.get("valid", false)):
			var predicted: Vector2i = plan.get("predicted_landing")
			_valid_tiles[predicted] = true


## Jump resolver: a direction's predicted landing tile.
func _resolve_jump(direction: Vector2i) -> Array:
	var plan: Dictionary = _jump_plans.get(direction, {})
	if plan.is_empty() or not bool(plan.get("valid", false)):
		return [false, Vector2i.ZERO]
	var predicted: Vector2i = plan.get("predicted_landing")
	return [true, predicted]


## Every tile on the 8 lines within reach whose line from the actor is
## clear (see [method Board.reach_line_clear]). A breakable structure
## tile is a valid target even though it is solid, and it ends its
## line: nothing beyond it is marked.
func _fill_reach_tiles(actor: Entity) -> void:
	var board: Board = _universe.board
	var origin: Vector2i = board.get_origin(actor)
	var reach: int = actor.get_melee_reach()
	for direction: Vector2i in DIRECTIONS:
		for distance: int in range(1, reach + 1):
			var tile: Vector2i = origin + direction * distance
			if board.reach_line_clear(origin, tile, reach, true):
				_valid_tiles[tile] = true
				if _is_breakable_structure(board, tile):
					break


## Reach resolver: the nearest visible hostile on the line within
## reach (a hostile nearer than a structure keeps priority), else the
## first breakable structure on the line, which ends it, else the
## farthest clear tile on the line.
func _resolve_reach(direction: Vector2i) -> Array:
	var board: Board = _universe.board
	var origin: Vector2i = _actor_origin()
	var reach: int = _actor.get_melee_reach()
	for distance: int in range(1, reach + 1):
		var tile: Vector2i = origin + direction * distance
		if not board.reach_line_clear(origin, tile, reach, true):
			break
		var hostile: Entity = _universe._visible_entity_at(tile)
		if hostile and Helper.are_hostile(_actor, hostile):
			return [true, tile]
		if _is_breakable_structure(board, tile):
			return [true, tile]
	for distance: int in range(reach, 0, -1):
		var tile: Vector2i = origin + direction * distance
		if board.reach_line_clear(origin, tile, reach, true):
			return [true, tile]
	return [false, Vector2i.ZERO]


## Every tile within Chebyshev [param max_range] of [param actor]'s origin
## with a clear line of sight from it: the valid blast centres for an area
## effect. The caster's own tile, entity-occupied tiles and sight-blocking
## tiles (a wall face to detonate against) are all valid centres.
func _fill_area_tiles(actor: Entity, max_range: int) -> void:
	var board: Board = _universe.board
	if not board:
		return
	var origin: Vector2i = board.get_origin(actor)
	var resolved_range: int = maxi(max_range, 0)
	for dx: int in range(-resolved_range, resolved_range + 1):
		for dy: int in range(-resolved_range, resolved_range + 1):
			var tile: Vector2i = origin + Vector2i(dx, dy)
			if board.has_line_of_sight(origin, tile):
				_valid_tiles[tile] = true


## Area-direction resolver (keyboard aim): the blast centre is where a
## projectile trace in [param direction] stops — the blocking cell when
## the trace stops at a solid cell, else its landing tile at full range.
## A trace blocked on the very first step (no travelled path) refuses, so
## a direction key never centres a blast on the caster's own wall by
## accident; the interact key still centres on the caster deliberately.
func _resolve_area_direction(direction: Vector2i) -> Array:
	if not _source or not _source.effect or not _universe or not _universe.board:
		return [false, Vector2i.ZERO]
	var origin: Vector2i = _actor_origin()
	var trace: Dictionary = _universe.board.trace_projectile(
			origin, direction, _source.effect.max_range, _actor)
	var path: Array = trace.get("path", [])
	if trace.has("blocked"):
		if path.size() <= 1:
			return [false, Vector2i.ZERO]
		return [true, trace.get("blocked", Vector2i.ZERO)]
	if path.size() <= 1:
		return [false, Vector2i.ZERO]
	return [true, trace.get("landing", Vector2i.ZERO)]


## The jump direction [param tile] belongs to (its adjacent or target
## tile), or ZERO when the tile is neither.
func _jump_direction_for_tile(tile: Vector2i) -> Vector2i:
	var delta: Vector2i = tile - _actor_origin()
	for direction: Vector2i in DIRECTIONS:
		if delta == direction or delta == direction * 2:
			return direction
	return Vector2i.ZERO


## The per-kind commit bound at session start. Returns whether the
## action performed; turn spending is the universe's finish step.
func _commit_by_kind(tile: Vector2i) -> bool:
	if (not is_instance_valid(_actor) or not _universe.turn_manager
			or not _universe.turn_manager.actions):
		return false
	var actions: EntityActions = _universe.turn_manager.actions
	match _kind:
		Kind.RANGED:
			return actions.fire_ranged(_actor, _direction_to_tile(tile))
		Kind.MAGIC_DIRECTION, Kind.MAGIC_CONFIRM:
			var direction: Vector2i = (
					Vector2i.ZERO if tile == _actor_origin()
					else _direction_to_tile(tile))
			if _source and _source.kind == MagicSource.Kind.WAND:
				return actions.zap_wand(_actor, _source.wand, direction)
			if _source and _source.kind == MagicSource.Kind.SPELL:
				return actions.cast_spell(_actor, _source.spell, direction)
			return false
		Kind.MAGIC_AREA:
			if _source and _source.kind == MagicSource.Kind.WAND:
				return actions.zap_wand_at(_actor, _source.wand, tile)
			if _source and _source.kind == MagicSource.Kind.SPELL:
				return actions.cast_spell_at(_actor, _source.spell, tile)
			return false
		Kind.THROW:
			if not is_instance_valid(_throw_item):
				return false
			return actions.throw_item(_actor, _throw_item, tile)
		Kind.JUMP:
			return actions.jump(_actor, _direction_to_tile(tile))
		Kind.REACH:
			return actions.strike_tile(_actor, tile)
	return false


## Runs the commit at [param tile]; on success the universe finishes the
## turn and leaves aim. Confirm-style commits (magic at self) keep the
## historical trailing double-click suppression after finishing.
func _perform_commit(tile: Vector2i, confirm_style: bool) -> void:
	var performed: bool = bool(_commit.call(tile))
	if performed:
		_universe.finish_aim_action()
	if confirm_style:
		_universe.set_left_double_click_suppressed(true)


## The kind-specific validity check behind [method validate].
func _aim_valid() -> bool:
	match _kind:
		Kind.RANGED:
			return Ranged.can_use(_actor)
		Kind.JUMP:
			return _actor.can_jump()
		Kind.REACH:
			return _actor.get_melee_reach() > 1
		Kind.THROW:
			return (is_instance_valid(_throw_item)
					and _universe.turn_manager
					and _universe.turn_manager.actions
					and _universe.turn_manager.actions.validate_throw(
							_actor, _throw_item, false))
		_:
			if _source == null:
				return false
			if _source.kind == MagicSource.Kind.WAND:
				return (is_instance_valid(_source.wand)
						and Wands.get_equipped_wands(_actor).has(_source.wand))
			if _source.kind == MagicSource.Kind.SPELL:
				return (Spells.knows(_source.spell, _actor)
						and Spells.can_afford(_source.spell, _actor))
	return false


func _update_overlays() -> void:
	for ranged_overlay: MouseTileOverlay in _ranged_overlays:
		if is_instance_valid(ranged_overlay):
			ranged_overlay.visible = false
	for throw_overlay: MouseTileOverlay in _throw_overlays:
		if is_instance_valid(throw_overlay):
			throw_overlay.visible = false
	for jump_overlay: MouseTileOverlay in _jump_overlays:
		if is_instance_valid(jump_overlay):
			jump_overlay.visible = false
	for reach_overlay: MouseTileOverlay in _reach_overlays:
		if is_instance_valid(reach_overlay):
			reach_overlay.visible = false
	for area_overlay: MouseTileOverlay in _area_overlays:
		if is_instance_valid(area_overlay):
			area_overlay.visible = false
	if (not _active or not is_instance_valid(_actor)
			or not _universe or not _universe.board
			or not _universe.active_level):
		return
	if _kind == Kind.THROW:
		_update_overlay_pool(_valid_tiles.keys(), _throw_overlays,
				Callable(self, "_grow_throw_overlay"))
		return
	if _kind == Kind.JUMP:
		_update_overlay_pool(_valid_tiles.keys(), _jump_overlays, Callable())
		return
	if _kind == Kind.REACH:
		_update_overlay_pool(_valid_tiles.keys(), _reach_overlays,
				Callable(self, "_grow_reach_overlay"))
		return
	if _kind == Kind.MAGIC_AREA:
		_update_area_preview()
		return
	_update_overlay_pool(_valid_tiles.keys(), _ranged_overlays, Callable())


## Shows the blast a commit at the hovered tile would resolve: exactly
## [method Board.area_cells] for that centre, first cell (the centre, BFS
## order) tinted distinctly. No preview while the cursor rests on no
## valid centre.
func _update_area_preview() -> void:
	if not _source or not _source.effect:
		return
	var centre: Vector2i = _universe._world_tile_at_cursor()
	if not _valid_tiles.has(centre):
		return
	var effect: MagicEffectData = _source.effect
	var cells: Array[Vector2i] = _universe.board.area_cells(
			centre, effect.area_radius, effect.area_shape)
	_update_overlay_pool(cells, _area_overlays,
			Callable(self, "_grow_area_overlay"))
	for index: int in range(_area_overlays.size()):
		var overlay: MouseTileOverlay = _area_overlays[index]
		if is_instance_valid(overlay):
			overlay.overlay_color = (
					AREA_CENTRE_OVERLAY_COLOR if index == 0
					else AREA_OVERLAY_COLOR)


## Shows [param tiles] through [param pool], growing the pool through
## [param grow_callable] by one overlay at a time when it runs out.
func _update_overlay_pool(tiles: Array, pool: Array[MouseTileOverlay],
		grow_callable: Callable) -> void:
	var index: int = 0
	for tile_value: Variant in tiles:
		while index >= pool.size():
			if grow_callable.is_null():
				break
			grow_callable.call()
			if index >= pool.size():
				break
		if index >= pool.size():
			break
		var tile: Vector2i = tile_value
		var overlay: MouseTileOverlay = pool[index]
		var tile_center: Vector2 = _universe.active_level.to_global(
				Board.tile_to_world(tile))
		overlay.position = to_local(tile_center)
		overlay.visible = true
		index += 1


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


func _grow_reach_overlay() -> void:
	var reach_overlay: MouseTileOverlay = MouseTileOverlay.new()
	reach_overlay.name = "ReachTileOverlay%d" % _reach_overlays.size()
	reach_overlay.z_index = 101
	reach_overlay.overlay_color = REACH_OVERLAY_COLOR
	reach_overlay.visible = false
	add_child(reach_overlay)
	_reach_overlays.append(reach_overlay)


## Grows the blast preview pool by one, capped at the current effect's
## blast cell count (a circle fits inside its bounding square).
func _grow_area_overlay() -> void:
	var cap: int = 1
	if _source and _source.effect:
		var side: int = 2 * maxi(_source.effect.area_radius, 0) + 1
		cap = side * side
	if _area_overlays.size() >= cap:
		return
	var area_overlay: MouseTileOverlay = MouseTileOverlay.new()
	area_overlay.name = "AreaTileOverlay%d" % _area_overlays.size()
	area_overlay.z_index = 101
	area_overlay.overlay_color = AREA_OVERLAY_COLOR
	area_overlay.visible = false
	add_child(area_overlay)
	_area_overlays.append(area_overlay)


func _command_pressed(event: InputEvent) -> bool:
	for action: StringName in [
			&"wait", &"take", &"drop", &"interact", &"read",
			&"use_stairs", &"switch_player_entity", &"action_menu",
			&"reach_attack",
	]:
		if event.is_action_pressed(action):
			return true
	return false


func _actor_origin() -> Vector2i:
	if not is_instance_valid(_actor) or not _universe or not _universe.board:
		return Vector2i.ZERO
	return _universe.board.get_origin(_actor)


func _direction_to_tile(tile: Vector2i) -> Vector2i:
	var delta: Vector2i = tile - _actor_origin()
	return Vector2i(
			int(delta.x > 0) - int(delta.x < 0),
			int(delta.y > 0) - int(delta.y < 0))


## The direction action [param event] presses, or an empty name.
func _action_for_event(event: InputEvent) -> StringName:
	for action: StringName in Universe.MOVE_ACTIONS:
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
