class_name EntityActions
extends Node

## The only place that mutates the world on behalf of an entity.
##
## Both player input and AI brains go through this node, so AI cannot perform
## actions the player could not, and every action spends its own energy cost.
## [method begin_turn] arms exactly one action: after the first successful
## action every further call fails until [method end_turn] is used. This is
## what stops a behavior tree from moving twice in a single turn.

## Skill experience gained in a spell's school per successful cast.
const SPELL_CAST_SKILL_XP: int = 2

## Energy a successful jump costs. Energy is an int and ACTION_COST is 1
## (an actor holds at most 20), so the design cost of 1.5 is represented
## as 2 here; retune during playtesting.
const JUMP_ENERGY_COST: int = 2

const GLASS_SHARDS_SCENE: PackedScene = preload(
		"res://scenes/decals/glass_shards.tscn")
const SPILLED_LIQUID_SCENE: PackedScene = preload(
		"res://scenes/decals/spilled_liquid.tscn")

var board: Board = null
## Kept untyped to avoid a dependency cycle with the universe script.
var universe = null
var perception: Perception = null
## Chance (0..1) that a confused entity's movement attempt is replaced by
## a random alternative. A member so tests can force 0.0 / 1.0.
var confusion_chance: float = 0.25
## Chance (0..1) that a stunned entity's action attempt is lost (the action
## is spent and nothing happens). A member so tests can force 0.0 / 1.0.
var stun_chance: float = 0.25
## Chance (0..1) that a fumbling entity drops its equipped weapon instead of
## attacking, rolled once per attack action. A member so tests can force
## 0.0 / 1.0.
var fumble_chance: float = 0.25
## Randomness for the stun and confusion chance rolls and the alternative
## pick. A member so tests can seed it or count rolls through it.
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
## Set only while [method bump] (or a confused redirect) drives its inner
## [method move] call, so that call does not roll for confusion again.
var _move_from_bump: bool = false
## Whether the stun roll already happened this turn. Continuations of the
## attempt that rolled — [method bump]'s inner move/attack, a confused
## redirect's inner move/attack, and the universe's confirmation callbacks
## re-entering the action layer — see this set and never roll again.
## Reset in [method begin_turn].
var _stun_rolled: bool = false
## Depth counter suppressing the stun roll for excluded follow-ups that
## call covered entry points without a preceding primary roll: the queued
## auto-take/auto-equip actions in [method perform_pending_auto_slot_action].
var _stun_roll_suppressed: int = 0
## Whether the most recent move/bump attempt was replaced by a confused
## redirect or lost to a stun. Reset in [method begin_turn]; the universe
## reads it before resolving the turn so held-key and click-to-move routes
## cancel after a redirect instead of continuing along a stale direction.
var last_move_redirected: bool = false
## Whether the most recent refused step taught a blind playable mover a new
## terrain/static blocker by touch. Reset in [method begin_turn] and at the
## start of each [method bump]; click-to-move reads it to tell a learnable
## wall (replan around it) from a dynamic refusal such as an entity, which
## replanning from memory cannot route around and cancels as before.
var last_move_learned_blocker: bool = false

## Energy spent by the most recent action. Actions may override this when
## variable costs are introduced.
var last_cost: int = TurnManager.ACTION_COST
## Whether the most recent attack killed its target. Reset in [method begin_turn]
## so callers that repeat an action can stop before walking into the loot.
var last_attack_killed: bool = false
## The most recent successful throw: {item, hit, landing, direction}. Reset
## in [method begin_turn]; landing hooks (such as flask breakage) read it.
var last_throw: Dictionary = {}
## Projectile impacts committed but not yet landed (see [_defer_impact]).
## The turn manager holds the next actor while any are pending.
var _pending_impacts: int = 0
var _pending_impact_entries: Array[Dictionary] = []

var _actor: Entity = null
var _acted: bool = false

## UI requests stay out of this world-mutation layer. The universe decides how
## to present the confirmation and calls [method attack] after acceptance.
signal attack_confirmation_requested(attacker: Entity, target: Entity)
signal scroll_target_requested(entity: Entity, scroll_item: Item,
		candidates: Array[Dictionary])
signal stairs_confirmation_requested(entity: Entity, stairs: Stairs)
signal teleport_pad_confirmation_requested(entity: Entity, pad: TeleportPad)
signal hazard_confirmation_requested(entity: Entity, direction: Vector2i,
		terrain_name: String)
signal jump_hazard_confirmation_requested(entity: Entity,
		direction: Vector2i, title: String)
signal lock_confirmation_requested(entity: Entity, target: Base)
signal break_confirmation_requested(entity: Entity, target: Base)
signal terrain_break_confirmation_requested(entity: Entity, cell: Vector2i)
signal interaction_choices_requested(
		entity: Entity, target: Base, choices: Array[Dictionary])
## Emitted when the last pending projectile impact lands, so the turn
## manager can resume advancing actors.
signal impacts_settled


func begin_turn(actor: Entity) -> void:
	_actor = actor
	var actor_level: Level = Level.of(actor)
	board = actor_level.board if actor_level else null
	_acted = false
	_move_from_bump = false
	_stun_rolled = false
	_stun_roll_suppressed = 0
	last_cost = TurnManager.ACTION_COST
	last_attack_killed = false
	last_move_redirected = false
	last_move_learned_blocker = false
	last_throw = {}


## Ends the current action opportunity. Returns whether anything happened, so
## the turn manager knows whether to spend energy or keep waiting for input.
func end_turn() -> bool:
	var acted: bool = _acted
	_actor = null
	_acted = false
	return acted


func has_acted() -> bool:
	return _acted


func request_stairs_confirmation(entity: Entity, stairs: Stairs) -> void:
	if not is_instance_valid(entity) or not is_instance_valid(stairs):
		return
	if entity.is_playable and _board_for(entity):
		stairs_confirmation_requested.emit(entity, stairs)


func request_teleport_pad_confirmation(entity: Entity, pad: TeleportPad) -> void:
	if not is_instance_valid(entity) or not is_instance_valid(pad):
		return
	if entity.is_playable and _board_for(entity):
		teleport_pad_confirmation_requested.emit(entity, pad)


func unlock_object(entity: Entity, target: Base) -> bool:
	if not _can_act(entity) or not is_instance_valid(target):
		return false
	if not target.is_locked():
		return false
	if _stun_blocks(entity):
		return true
	if not target.attempt_unlock(entity):
		_acted = true
		return false
	_acted = true
	return true


func interact_with_object(
		entity: Entity, target: Base, action_id: StringName) -> bool:
	if not _can_act(entity) or not is_instance_valid(target):
		return false
	var resolved_board: Board = _board_for(entity)
	# Reading/inspecting a sign is the one interaction allowed at a
	# distance: while any sign cell is in the reader's lit field of view,
	# adjacency is waived (the sign revalidates visibility and literacy
	# when the choice resolves). Everything else still requires contact.
	var is_sign_read_or_info: bool = target is Sign and (
			action_id == Sign.ACTION_READ or action_id == Sign.ACTION_INFO)
	var distance_visible: bool = is_sign_read_or_info and (
			target as Sign).is_visible_to(entity)
	if (not resolved_board
			or not resolved_board.get_all_elements().has(target)
			or (not resolved_board.is_footprints_adjacent(entity, target)
			and not distance_visible)):
		return false
	# Blinking is an action-layer move, not door state: route it here so the
	# acted flag and the blocked outcome are owned in one place.
	if target is Door and action_id == Door.ACTION_BLINK:
		return blink(entity, target as Door)
	for choice: Dictionary in target.get_interaction_choices(entity):
		if choice.get("meta") != action_id:
			continue
		if _stun_blocks(entity):
			return true
		if not target.perform_interaction(entity, action_id):
			return false
		# Reading a sign is free (an Info-style panel, mostly opened by
		# the Universe): it never spends the action, at any distance.
		_acted = not is_sign_read_or_info
		return true
	return false


## Blinks [param entity] through [param door] to the tile immediately past
## the door's footprint. A landing that fails occupancy still spends the
## action and shows BLOCKED; anything invalid before that (no blinking
## property, an open/broken/wall-concealed door, a door larger than the
## entity, or no orthogonal adjacency) refuses for free. Returns true when
## the attempt resolved either way, so interaction routing treats a blocked
## blink as performed. No mana and no dice are involved.
func blink(entity: Entity, door: Door) -> bool:
	if not _can_act(entity) or not is_instance_valid(door):
		return false
	var resolved_board: Board = _board_for(entity)
	if (not resolved_board or not resolved_board.get_all_elements().has(door)
			or not door.can_blink_through(entity)):
		return false
	var direction: Vector2i = door.get_blink_direction(entity)
	if direction == Vector2i.ZERO:
		return false
	var entity_origin: Vector2i = resolved_board.get_origin(entity)
	var door_origin: Vector2i = resolved_board.get_origin(door)
	var dest_origin: Vector2i = entity_origin
	match direction:
		Vector2i.RIGHT:
			dest_origin.x = door_origin.x + door.tile_size
		Vector2i.LEFT:
			dest_origin.x = door_origin.x - entity.tile_size
		Vector2i.DOWN:
			dest_origin.y = door_origin.y + door.tile_size
		Vector2i.UP:
			dest_origin.y = door_origin.y - entity.tile_size
	entity.face(direction)
	if _paralysis_blocks(entity):
		return false
	if _stun_blocks(entity):
		return true
	if not resolved_board.can_occupy(
			entity, dest_origin, entity.get_move_mode()):
		entity.show_floating_label("BLOCKED")
		Journal.blink_blocked(entity, door)
		_acted = true
		return true
	_move_element_to(entity, dest_origin)
	_auto_take(entity)
	Journal.blinked(entity, door)
	_acted = true
	return true


func break_object(entity: Entity, target: Base) -> bool:
	if not _can_act(entity) or not is_instance_valid(target):
		return false
	if not target.is_breakable():
		return false
	if _paralysis_blocks(entity):
		return false
	if _stun_blocks(entity):
		return true
	return _strike_object(entity, target)


func break_terrain(entity: Entity, cell: Vector2i) -> bool:
	if not _can_act(entity) or not entity:
		return false
	var resolved_board: Board = _board_for(entity)
	if not resolved_board:
		return false
	var terrain: TerrainData = resolved_board.get_terrain(cell)
	if not terrain or not terrain.breakable or terrain.max_hp <= 0:
		return false
	if _paralysis_blocks(entity):
		return false
	if _stun_blocks(entity):
		return true
	return _strike_terrain(entity, cell, resolved_board, terrain)


## One landed strike's damage from [param profile]: its dice plus the
## ability, skill and weapon modifiers [method Combat.resolve_attack]
## adds, floored at zero. No attack roll ever contributes.
func _roll_profile_damage(entity: Entity, profile: AttackProfile) -> int:
	var damage: int = Dice.roll(profile.damage_dice, profile.damage_sides)
	damage += (entity.get_ability_modifier(profile.ability)
			+ entity.get_skill_bonus(profile.skill) + profile.damage_bonus)
	return maxi(damage, 0)


## The damage kind id of [param profile]: its damage element when it has
## one, otherwise its damage type.
func _profile_damage_kind(profile: AttackProfile) -> StringName:
	if profile and profile.damage_element:
		return profile.damage_element.id
	return profile.damage_type if profile else &"physical"


## The damage kind id of a fired/thrown [param item]: its element
## override first, then its weapon data's element, else its damage type.
func _item_damage_kind(item: Item, weapon_data: WeaponData) -> StringName:
	if item and item.damage_element_override:
		return item.damage_element_override.id
	if weapon_data and weapon_data.damage_element:
		return weapon_data.damage_element.id
	if weapon_data and weapon_data.damage_type:
		return weapon_data.damage_type.id
	return &"physical"


## Applies [param amount] damage of kind [param kind_id] to the terrain
## at [param cell] through the board (material scaling, stages, drops),
## journalling the dealt amount (or no effect) and the break. Returns
## whether the terrain was destroyed. The one apply-and-journal path
## every damage source (melee, ranged, thrown, magic) shares.
func _apply_terrain_damage(entity: Entity, cell: Vector2i,
		resolved_board: Board, terrain: TerrainData, amount: int,
		kind_id: StringName) -> bool:
	var outcome: Dictionary = resolved_board.damage_terrain_typed(
			cell, amount, kind_id)
	var dealt: int = int(outcome.get("dealt", 0))
	if dealt > 0:
		Journal.terrain_hit(entity, terrain.name, dealt)
	else:
		Journal.terrain_no_effect(entity, terrain.name)
	var destroyed: bool = bool(outcome.get("destroyed", false))
	if destroyed:
		Journal.terrain_broken(entity, terrain.name)
	return destroyed


## Applies [param amount] damage of kind [param kind_id] to [param target]
## through [method Base.damage_object_typed] (material scaling), journalling
## the dealt amount (or no effect). The broken line is journalled by the
## object's own destruction hook. Returns whether it was destroyed. The one
## apply-and-journal path for objects that terrain damage mirrors.
func _apply_object_damage(entity: Entity, target: Base, amount: int,
		kind_id: StringName) -> bool:
	var outcome: Dictionary = target.damage_object_typed(amount, kind_id, entity)
	var dealt: int = int(outcome.get("dealt", 0))
	if dealt > 0:
		Journal.object_hit(entity, target.get_display_name(), dealt)
	else:
		Journal.object_no_effect(entity, target.get_display_name())
	return bool(outcome.get("destroyed", false))


## The profile a terrain strike at [param required_reach] from
## [param entity] uses. Adjacent strikes keep the ordinary melee choice
## ([method Combat.attack_profile]: first equipped weapon, else a
## weighted natural attack, else unarmed). Beyond adjacent contact the
## damage must come from an equipped weapon whose reach covers the
## distance — never a natural attack or a shorter weapon reached past —
## so the first equipped melee weapon covering the distance wins, or
## null when none does.
func _terrain_strike_profile(entity: Entity,
		required_reach: int) -> AttackProfile:
	if required_reach <= 1:
		return Combat.attack_profile(entity, null, _rng)
	for item: Item in entity.get_equipped_items():
		if not is_instance_valid(item) or not (item.data is WeaponData):
			continue
		var weapon_data: WeaponData = item.data as WeaponData
		# Launcher-required projectiles are not wielded melee (see
		# [method Combat.first_equipped_weapon], whose pick this extends).
		if weapon_data.ranged and weapon_data.requires_weapon:
			continue
		if maxi(1, weapon_data.reach) >= required_reach:
			return Combat.weapon_profile(item, entity)
	return null


## Strikes breakable terrain at [param cell] with [param entity]'s melee
## profile: one fumble roll per action (as attacks), the attack lunge,
## then every strike of the profile hits automatically, rolling its
## damage dice plus ability, skill and weapon modifiers — no attack
## roll, armor class, critical or skill XP. The damage kind is the
## profile's damage element when it has one, otherwise its damage type;
## the board scales it by the terrain's material. Beyond adjacent
## contact the profile is the first equipped weapon covering the
## distance (see [method _terrain_strike_profile]); with none, nothing
## is spent and false is returned. Gates (paralysis,
## stun, confusion) are the caller's; [method break_terrain] and the
## damaged-terrain branch of [method bump] both reach here after theirs,
## as does the terrain branch of [method strike_tile].
func _strike_terrain(entity: Entity, cell: Vector2i, resolved_board: Board,
		terrain: TerrainData) -> bool:
	var origin: Vector2i = resolved_board.get_origin(entity)
	var required_reach: int = Board.footprint_distance(
			origin, entity.tile_size, cell, 1) + 1
	var profile: AttackProfile = _terrain_strike_profile(
			entity, required_reach)
	if profile == null:
		return false
	if _fumble_blocks(entity, profile.weapon):
		return true
	entity.face(cell - origin)
	var animator: VisualAnimator = entity.get_visual()
	if (animator and universe
			and Level.of(entity) == Level.of(universe.current_player_entity)):
		animator.play_attack(Vector2(cell - origin))
	var kind_id: StringName = _profile_damage_kind(profile)
	var destroyed: bool = false
	for _strike_index: int in range(maxi(1, profile.strikes)):
		destroyed = _apply_terrain_damage(entity, cell, resolved_board,
				terrain, _roll_profile_damage(entity, profile), kind_id)
		if destroyed:
			break
	last_attack_killed = destroyed
	_acted = true
	last_cost = TurnManager.ACTION_COST
	return true


## Strikes the breakable object [param target] with [param entity]'s melee
## profile, exactly as [method _strike_terrain] strikes terrain: one fumble
## roll, the attack lunge, then every strike hits automatically for its
## rolled damage (kind from the profile), stopping when the object breaks.
## Beyond adjacent contact the profile must come from an equipped weapon
## whose reach covers the distance (see [method _terrain_strike_profile]);
## with none, nothing is spent and false is returned. Gates (paralysis,
## stun) are the caller's, as for terrain.
func _strike_object(entity: Entity, target: Base) -> bool:
	var resolved_board: Board = _board_for(entity)
	if (not resolved_board or not is_instance_valid(target)
			or not target.is_breakable()
			or not resolved_board.get_all_elements().has(target)):
		return false
	var origin: Vector2i = resolved_board.get_origin(entity)
	var target_origin: Vector2i = resolved_board.get_origin(target)
	var required_reach: int = Board.footprint_distance(
			origin, entity.tile_size, target_origin, target.tile_size) + 1
	var profile: AttackProfile = _terrain_strike_profile(
			entity, required_reach)
	if profile == null:
		return false
	if _fumble_blocks(entity, profile.weapon):
		return true
	entity.face(target_origin - origin)
	var animator: VisualAnimator = entity.get_visual()
	if (animator and universe
			and Level.of(entity) == Level.of(universe.current_player_entity)):
		animator.play_attack(Vector2(target_origin - origin))
	var kind_id: StringName = _profile_damage_kind(profile)
	var destroyed: bool = false
	for _strike_index: int in range(maxi(1, profile.strikes)):
		destroyed = _apply_object_damage(entity, target,
				_roll_profile_damage(entity, profile), kind_id)
		if destroyed:
			break
	last_attack_killed = destroyed
	_acted = true
	last_cost = TurnManager.ACTION_COST
	return true


func _board_for(node: Node) -> Board:
	var node_level: Level = Level.of(node)
	return node_level.board if node_level else board


func _is_standing_on_harmful_terrain(entity: Entity, _board: Board) -> bool:
	var origin: Vector2i = _board.get_origin(entity)
	for cell: Vector2i in Board.footprint_cells(origin, entity.tile_size):
		var terrain: TerrainData = _board.get_terrain(cell)
		if not terrain:
			continue
		for effect: TerrainEffect in terrain.effects:
			if effect and effect.is_harmful_to(entity):
				return true
	return false


## The first known (not concealed) hole in the destination footprint at
## [param dest_origin] that would trap [param entity], or null. Drives the
## fall confirmation prompt shared with harmful terrain.
func _known_trap_hole_at(resolved_board: Board, entity: Entity,
		dest_origin: Vector2i) -> Hole:
	for cell: Vector2i in Board.footprint_cells(dest_origin, entity.tile_size):
		for element: Base in resolved_board.get_elements_at(cell):
			if element is Hole:
				var hole: Hole = element as Hole
				if not hole.concealed and hole.would_trap(entity):
					return hole
	return null


## Steps one tile. Moving into a pushable element pushes it when possible.
func move(entity: Entity, direction: Vector2i) -> bool:
	if not _can_act(entity):
		return false
	var resolved_board: Board = _board_for(entity)
	if not resolved_board:
		return false
	var dir: Vector2i = Vector2i(int(direction.x > 0) - int(direction.x < 0),
			int(direction.y > 0) - int(direction.y < 0))
	if dir == Vector2i.ZERO:
		return false
	entity.face(dir)
	# Paralysis refuses first, for free: a paralyzed entity never steps,
	# pushes a crate or climbs out of a hole, and neither the stun roll nor
	# confusion ever happens. Flagged inner moves from bump already passed
	# bump's own gate, so this only fires for direct move() callers.
	if _paralysis_blocks(entity):
		return false
	# Stun rolls next, once per attempt: a trigger spends the action and
	# confusion never rolls. Flagged inner moves (from bump or a confused
	# redirect) already rolled for this attempt and skip both rolls.
	if not _move_from_bump and _stun_blocks(entity):
		return true
	# Confusion rolls once per attempt: here for direct move() callers (CPU
	# tasks), in bump() for player-facing attempts (which then drive their
	# inner move flagged, so it cannot roll twice).
	if not _move_from_bump and _attempt_confused_redirect(
			entity, resolved_board, dir):
		return _acted
	if Encumbrance.blocks_movement(entity.encumbrance_level):
		if entity.is_playable:
			Journal.too_heavy(entity)
		return false
	var mode: Helper.MoveMode = entity.get_move_mode()
	var move_to: Vector2i = resolved_board.get_origin(entity) + dir
	# Diagonal movement must not cut corners, exactly like Board.can_step and
	# the A* search. A diagonal push also needs both orthogonal tiles clear.
	if dir.x != 0 and dir.y != 0:
		var origin: Vector2i = resolved_board.get_origin(entity)
		if (not resolved_board.can_occupy(entity, origin + Vector2i(dir.x, 0), mode)
				or not resolved_board.can_occupy(entity, origin + Vector2i(0, dir.y), mode)):
			var learned_horizontal: bool = _remember_touched_blockers_for_blind(
					entity, origin + Vector2i(dir.x, 0))
			var learned_vertical: bool = _remember_touched_blockers_for_blind(
					entity, origin + Vector2i(0, dir.y))
			last_move_learned_blocker = learned_horizontal or learned_vertical
			return false
	# Only single-tile movers push for now; multi-tile pushing needs its own
	# rules and there are no multi-tile player characters.
	if entity.tile_size == 1:
		for element: Base in resolved_board.get_elements_at(move_to):
			if element.walkable:
				continue
			if element.pushable:
				# A direction blocked for the push itself is no attempt at
				# all; only a push that can happen needs the escape roll.
				if _is_push_blocked(resolved_board, element, dir, move_to):
					last_move_learned_blocker = (
							_remember_touched_blockers_for_blind(entity, move_to))
					return false
				if _hole_escape_failed(entity):
					return true
				return _push(entity, element, dir, move_to)
			if resolved_board.resolve_move_mode(move_to, mode) != Helper.MoveMode.PHASE:
				last_move_learned_blocker = (
						_remember_touched_blockers_for_blind(entity, move_to))
				return false
			break
	if not resolved_board.can_occupy(entity, move_to, mode):
		last_move_learned_blocker = (
				_remember_touched_blockers_for_blind(entity, move_to))
		return false
	if _hole_escape_failed(entity):
		return true
	_move_element(entity, dir)
	_schedule_auto_slot_actions(entity)
	_auto_take(entity)
	_acted = true
	return true


## Plans a jump of [param entity] in [param direction] without changing
## anything: [code]valid[/code] (the first leg is passable: the middle
## tile is standable and diagonal corners are clear), [code]middle[/code]
## and [code]target[/code] tiles, the real [code]landing[/code] tile and
## whether it is the target, plus [code]predicted_landing[/code] from
## player knowledge alone (see [_predicted_jump_landing]). Validity is
## geometric only; [method Entity.can_jump] refusals are [method jump]'s
## gate, not this plan's.
func plan_jump(entity: Entity, direction: Vector2i) -> Dictionary:
	var plan: Dictionary = {
		"valid": false,
		"middle": Vector2i.ZERO,
		"target": Vector2i.ZERO,
		"landing": Vector2i.ZERO,
		"lands_on_target": false,
		"predicted_landing": Vector2i.ZERO,
	}
	if not is_instance_valid(entity):
		return plan
	var resolved_board: Board = _board_for(entity)
	if not resolved_board:
		return plan
	var dir: Vector2i = Vector2i(int(direction.x > 0) - int(direction.x < 0),
			int(direction.y > 0) - int(direction.y < 0))
	if dir == Vector2i.ZERO:
		return plan
	var origin: Vector2i = resolved_board.get_origin(entity)
	var middle: Vector2i = origin + dir
	var target: Vector2i = origin + dir * 2
	plan["middle"] = middle
	plan["target"] = target
	if not _jump_first_leg_open(entity, resolved_board, dir, origin, middle):
		return plan
	plan["valid"] = true
	var lands_on_target: bool = _jump_second_leg_open(
			entity, resolved_board, dir, middle, target)
	plan["lands_on_target"] = lands_on_target
	plan["landing"] = target if lands_on_target else middle
	plan["predicted_landing"] = _predicted_jump_landing(
			entity, resolved_board, dir, origin, middle, target)
	return plan


## Leaps in [param direction] over the adjacent tile: lands on the tile
## after it when that landing is open, otherwise on the middle tile.
## The middle tile is passed over (leaping over a creature, crate or
## closed door is only allowed when the middle itself is standable);
## nothing triggers on it, exactly as a blink: only the landing tile
## runs the normal step follow-ups. Hard refusals ([method
## Entity.can_jump]) and a blocked middle spend nothing; confusion rolls
## once like [method bump] and may replace the jump. A playable jumper
## whose predicted landing is hazardous prompts first (see
## [signal jump_hazard_confirmation_requested]) unless [param
## allow_hazard] or it already stands on harmful terrain.
func jump(entity: Entity, direction: Vector2i,
		allow_hazard: bool = false) -> bool:
	if not _can_act(entity):
		return false
	var resolved_board: Board = _board_for(entity)
	if not resolved_board:
		return false
	var dir: Vector2i = Vector2i(int(direction.x > 0) - int(direction.x < 0),
			int(direction.y > 0) - int(direction.y < 0))
	if dir == Vector2i.ZERO:
		return false
	entity.face(dir)
	if not entity.can_jump():
		var reason: String = entity.get_jump_refusal()
		entity.show_floating_label(reason)
		Journal.jump_refused(entity, reason)
		return false
	if _attempt_confused_redirect(entity, resolved_board, dir):
		return _acted
	var plan: Dictionary = plan_jump(entity, dir)
	if not bool(plan.get("valid", false)):
		return false
	if (entity.is_playable and not allow_hazard
			and not _is_standing_on_harmful_terrain(entity, resolved_board)):
		var hazard_title: String = _jump_hazard_title(
				entity, resolved_board, plan.get("predicted_landing"))
		if not hazard_title.is_empty():
			jump_hazard_confirmation_requested.emit(entity, dir, hazard_title)
			if universe:
				universe._cancel_held_move()
			return false
	var landing: Vector2i = plan.get("landing")
	var lands_on_target: bool = bool(plan.get("lands_on_target", false))
	_move_element_to(entity, landing)
	_schedule_auto_slot_actions(entity)
	_auto_take(entity)
	_acted = true
	last_cost = JUMP_ENERGY_COST
	entity.show_floating_label("FELL SHORT" if not lands_on_target else "LEAP!")
	Journal.jumped(entity, not lands_on_target)
	return true


## Whether the first jump leg can be taken: the middle tile is
## standable under WALK and, for diagonals, both orthogonal corner
## tiles are too (the no-corner-cutting rule from [method move]).
func _jump_first_leg_open(entity: Entity, resolved_board: Board,
		dir: Vector2i, origin: Vector2i, middle: Vector2i) -> bool:
	if not resolved_board.can_occupy(entity, middle, Helper.MoveMode.WALK):
		return false
	if dir.x != 0 and dir.y != 0:
		if (not resolved_board.can_occupy(
					entity, origin + Vector2i(dir.x, 0), Helper.MoveMode.WALK)
				or not resolved_board.can_occupy(
					entity, origin + Vector2i(0, dir.y), Helper.MoveMode.WALK)):
			return false
	return true


## Whether the second leg (middle to target) can be completed: the
## target is standable under WALK and, for diagonals, both of its
## corner tiles are too. Failure means landing on the middle instead.
func _jump_second_leg_open(entity: Entity, resolved_board: Board,
		dir: Vector2i, middle: Vector2i, target: Vector2i) -> bool:
	if not resolved_board.can_occupy(entity, target, Helper.MoveMode.WALK):
		return false
	# The target also needs floor under every footprint cell; leaping
	# over floorless void to land there is a fall short, not a landing.
	for cell: Vector2i in Board.footprint_cells(target, entity.tile_size):
		if resolved_board.get_terrain(cell) == null:
			return false
	if dir.x != 0 and dir.y != 0:
		if (not resolved_board.can_occupy(
					entity, middle + Vector2i(dir.x, 0), Helper.MoveMode.WALK)
				or not resolved_board.can_occupy(
					entity, middle + Vector2i(0, dir.y), Helper.MoveMode.WALK)):
			return false
	return true


## The landing tile [param entity] expects, from its own knowledge: an
## unknown target is assumed enterable, a known-blocked target (or a
## known-blocked second-leg corner) predicts the middle. Explored but
## not visible tiles judge by remembered blocked modes; visible tiles
## (and no fog at all) judge by the real board, creatures included.
func _predicted_jump_landing(entity: Entity, resolved_board: Board,
		dir: Vector2i, origin: Vector2i, middle: Vector2i,
		target: Vector2i) -> Vector2i:
	if _jump_known_blocked(entity, resolved_board, target):
		return middle
	if dir.x != 0 and dir.y != 0:
		var corner_a: Vector2i = origin + Vector2i(dir.x * 2, dir.y)
		var corner_b: Vector2i = origin + Vector2i(dir.x, dir.y * 2)
		if (_jump_known_blocked(entity, resolved_board, corner_a)
				or _jump_known_blocked(entity, resolved_board, corner_b)):
			return middle
	return target


## Whether [param entity] knows the footprint at [param dest_origin] to
## be blocked for a WALK landing, per [_predicted_jump_landing].
func _jump_known_blocked(entity: Entity, resolved_board: Board,
		dest_origin: Vector2i) -> bool:
	var entity_level: Level = Level.of(entity)
	var fog_of_war: FogOfWar = (
			entity_level.fog_of_war if entity_level else null)
	for cell: Vector2i in Board.footprint_cells(dest_origin, entity.tile_size):
		if fog_of_war and not fog_of_war.is_tile_visible(cell):
			if not fog_of_war.is_tile_explored(cell):
				continue
			var modes: int = fog_of_war.get_known_blocked_modes().get(cell, 0)
			if (modes & (1 << int(Helper.MoveMode.WALK))) != 0:
				return true
			continue
		if resolved_board.get_terrain(cell) == null:
			return true
		if resolved_board.is_tile_blocked(cell, entity, Helper.MoveMode.WALK):
			return true
	return false


## The confirmation title for a predicted hazardous landing at
## [param predicted_origin] (harmful terrain name, or the hole prompt
## line), or an empty string when the predicted landing is safe.
func _jump_hazard_title(entity: Entity, resolved_board: Board,
		predicted_origin: Vector2i) -> String:
	# The prompt only fires on knowledge: a predicted landing resting
	# on unknown tiles cannot be known hazardous.
	var entity_level: Level = Level.of(entity)
	var fog_of_war: FogOfWar = (
			entity_level.fog_of_war if entity_level else null)
	if fog_of_war:
		for cell: Vector2i in Board.footprint_cells(
				predicted_origin, entity.tile_size):
			if (not fog_of_war.is_tile_visible(cell)
					and not fog_of_war.is_tile_explored(cell)):
				return ""
	for cell: Vector2i in Board.footprint_cells(
			predicted_origin, entity.tile_size):
		var terrain: TerrainData = resolved_board.get_terrain(cell)
		if not terrain:
			continue
		for effect: TerrainEffect in terrain.effects:
			if effect and effect.is_harmful_to(entity):
				return terrain.name
	if _known_trap_hole_at(resolved_board, entity, predicted_origin):
		return "Fall into the hole?"
	return ""


## Learns the blockers on [param destination_origin] by touch for a blind
## playable [param entity], recording them in its level's fog memory only.
## This is the shared hook for every refused step: keyboard bumps, held-key
## repeats and click-to-move steps all reach [method move] through
## [method bump], so both input methods end up with the same knowledge.
func _remember_touched_blockers_for_blind(entity: Entity,
		destination_origin: Vector2i) -> bool:
	if not entity.is_playable or not entity.has_property_id(&"blindness"):
		return false
	var learned: bool = false
	for cell: Vector2i in Board.footprint_cells(destination_origin, entity.tile_size):
		if _remember_touched_blocker_for_blind(entity, cell):
			learned = true
	return learned


## Returns whether [param tile]'s remembered modes now block [param entity]'s
## own move mode. A tile blocked only by a dynamic entity records no such bit
## (entities are never remembered), so it reports false.
func _remember_touched_blocker_for_blind(entity: Entity, tile: Vector2i) -> bool:
	var entity_level: Level = Level.of(entity)
	if not entity_level or not entity_level.fog_of_war:
		return false
	var fog_of_war: FogOfWar = entity_level.fog_of_war
	if fog_of_war.is_tile_visible(tile):
		return false
	fog_of_war.remember_touched_blocker(tile)
	var modes: int = fog_of_war.get_known_blocked_modes().get(tile, 0)
	return (modes & (1 << int(entity.get_move_mode()))) != 0


## Refuses a body-moving or attacking attempt by a paralyzed [param entity]:
## PARALYZED label, a journal line for playable entities, and held-key /
## click-to-move cancelled like a confused redirect or a lost stun roll, but
## nothing is spent — [member _acted] stays false, so callers return as a
## zero-cost refusal and the actor still owes an action (for example wait).
## Returns whether the attempt was refused. No-op without the `paralysis`
## property. Gate order for any attempt: hard refusals, this check, the stun
## roll, then the fumble roll.
func _paralysis_blocks(entity: Entity) -> bool:
	if not entity.is_paralyzed():
		return false
	last_move_redirected = true
	entity.show_floating_label("PARALYZED")
	Journal.paralyzed(entity)
	if entity.is_playable and universe:
		universe._cancel_held_move()
	return true


## Rolls once per attempt for a stunned [param entity]: on the
## [member stun_chance] hit the attempt is lost — STUNNED label, journal line
## for playable entities, held-key/click-to-move cancelled like a confused
## redirect — but still spends the action. Returns whether the attempt was
## lost, so callers return as a spent action without side effects. No-op
## (no roll consumed) without the `stunned` property, when the roll is
## suppressed for excluded follow-ups, or when this turn already rolled
## (continuations of the same attempt never roll again).
func _stun_blocks(entity: Entity) -> bool:
	if _stun_roll_suppressed > 0 or _stun_rolled:
		return false
	if not entity.has_property_id(&"stunned"):
		return false
	_stun_rolled = true
	if _rng.randf() >= stun_chance:
		return false
	last_move_redirected = true
	entity.show_floating_label("STUNNED")
	Journal.stunned(entity)
	if entity.is_playable and universe:
		universe._cancel_held_move()
	_acted = true
	last_cost = TurnManager.ACTION_COST
	return true


## Rolls once per attack action for a fumbling [param entity] attacking with
## [param weapon]: on the [member fumble_chance] hit the weapon is unequipped
## and dropped on the entity's tile through the shared drop path, the attack
## is voided and the action is spent — FUMBLING label, a journal line for
## playable entities, and held-key/click-to-move cancelled. A cursed weapon
## cannot be dropped: it stays equipped, the journal says it is stuck to the
## hand, and the attack is still voided. Returns whether the attack was
## voided, so callers return as a spent action. No-op (no roll consumed)
## without the `fumbling` property, or when [param weapon] is not an equipped
## item (natural attacks never fumble). Callers roll this once per attack
## action, after hard refusals, paralysis and the stun roll, and before any
## strike, ammo split or removal — never per strike.
func _fumble_blocks(entity: Entity, weapon: Item) -> bool:
	if not entity.has_property_id(&"fumbling"):
		return false
	if not is_instance_valid(weapon) or not weapon.is_equipped:
		return false
	if _rng.randf() >= fumble_chance:
		return false
	last_move_redirected = true
	entity.show_floating_label("FUMBLING")
	if entity.is_playable and universe:
		universe._cancel_held_move()
	_acted = true
	last_cost = TurnManager.ACTION_COST
	if weapon.mystic_modifier == Helper.MysticModifier.CURSED:
		Journal.fumbled_stuck(entity, weapon)
		return true
	var entity_level: Level = Level.of(entity)
	var entity_board: Board = _board_for(entity)
	var fumble_origin: Vector2i = (
			entity_board.get_origin(entity) if entity_board else Vector2i.ZERO)
	# The shared drop path's steps (unequip and leave the inventory through
	# [method Entity.drop], then land on the tile through [_place_item]),
	# with the fumble line standing in for the usual dropped line.
	if (entity.drop(weapon)
			and _place_item(weapon, entity_level, fumble_origin)):
		_after_item_change()
		Journal.fumbled(entity, weapon)
	else:
		Journal.fumbled_stuck(entity, weapon)
	return true


## Rolls once for a confused movement attempt in direction [param dir] and,
## on a hit with at least one alternative, replaces the attempt: a random
## step candidate is stepped (through [method bump]'s flagged inner move,
## so no prompts fire and no second roll happens) or a random attack
## candidate is attacked, any team. Returns whether the attempt was
## replaced, regardless of whether the replacement then spent the action;
## callers return [member _acted] in that case. With no candidates the
## original attempt proceeds untouched and unlabelled.
func _attempt_confused_redirect(entity: Entity, resolved_board: Board,
		dir: Vector2i) -> bool:
	if not entity.has_property_id(&"confusion"):
		return false
	if _rng.randf() >= confusion_chance:
		return false
	var step_candidates: Array[Vector2i] = _confused_step_candidates(
			entity, resolved_board, dir)
	var attack_candidates: Array[Entity] = _confused_attack_candidates(
			entity, resolved_board, dir)
	var total: int = step_candidates.size() + attack_candidates.size()
	if total == 0:
		return false
	var pick: int = _rng.randi_range(0, total - 1)
	last_move_redirected = true
	entity.show_floating_label("CONFUSED")
	Journal.stumbled(entity)
	if entity.is_playable and universe:
		universe._cancel_held_move()
	if pick < step_candidates.size():
		_move_from_bump_flagged(entity, step_candidates[pick])
	else:
		attack(entity, attack_candidates[pick - step_candidates.size()])
	return true


## Every direction other than the attempted one whose step would physically
## succeed under [method move]'s rules, including teleport pads, hazards,
## holes and pushable blocks.
func _confused_step_candidates(entity: Entity, resolved_board: Board,
		dir: Vector2i) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for candidate_dir: Vector2i in Board.NEIGHBOURS:
		if candidate_dir == dir:
			continue
		if _can_confused_step(entity, resolved_board, candidate_dir):
			result.append(candidate_dir)
	return result


## Whether one step in [param dir] would physically succeed, mirroring
## [method move]: diagonal corner checks, then a pushable non-walkable
## element only when the push itself is not blocked, otherwise occupancy
## under the entity's move mode.
func _can_confused_step(entity: Entity, resolved_board: Board,
		dir: Vector2i) -> bool:
	var mode: Helper.MoveMode = entity.get_move_mode()
	var origin: Vector2i = resolved_board.get_origin(entity)
	var move_to: Vector2i = origin + dir
	if dir.x != 0 and dir.y != 0:
		if (not resolved_board.can_occupy(
					entity, origin + Vector2i(dir.x, 0), mode)
				or not resolved_board.can_occupy(
					entity, origin + Vector2i(0, dir.y), mode)):
			return false
	if entity.tile_size == 1:
		for element: Base in resolved_board.get_elements_at(move_to):
			if element.walkable:
				continue
			if element.pushable:
				return not _is_push_blocked(
						resolved_board, element, dir, move_to)
			if resolved_board.resolve_move_mode(move_to, mode) != Helper.MoveMode.PHASE:
				return false
			break
	return resolved_board.can_occupy(entity, move_to, mode)


## Every distinct living entity in an adjacent tile (never the one in the
## attempted direction) that [param entity] can currently see and can reach
## with an adjacent attack, any team. Sight alone decides: invisibility,
## see-invisible and blindness are all perception's business; touch-sense
## is not consulted here.
func _confused_attack_candidates(entity: Entity, resolved_board: Board,
		dir: Vector2i) -> Array[Entity]:
	var result: Array[Entity] = []
	if not perception:
		return result
	var origin: Vector2i = resolved_board.get_origin(entity)
	var attempted_tile: Vector2i = origin + dir
	for step_dir: Vector2i in Board.NEIGHBOURS:
		for element: Base in resolved_board.get_elements_at(origin + step_dir):
			if not element is Entity:
				continue
			var target: Entity = element as Entity
			if (not is_instance_valid(target) or target == entity
					or target.is_dead or result.has(target)):
				continue
			if Board.footprint_cells(
					resolved_board.get_origin(target),
					target.tile_size).has(attempted_tile):
				continue
			if not perception.can_see(entity, target):
				continue
			if not resolved_board.can_reach_adjacent_attack(entity, target):
				continue
			result.append(target)
	return result


## [method move] with the bump flag set for exactly that call, so a
## confused redirect's step (and bump's own step) cannot roll twice. The
## flag is cleared here on the way out, whichever path move() took.
func _move_from_bump_flagged(entity: Entity, dir: Vector2i) -> bool:
	_move_from_bump = true
	var result: bool = move(entity, dir)
	_move_from_bump = false
	return result


## Takes an item or selected stack from the tile the entity is standing on.
func take(entity: Entity, item: Item) -> bool:
	var items: Array[Item] = [item]
	return take_stack(entity, items)


## Drinks from a full flask in the entity's inventory or on its current tile.
func drink(entity: Entity, item: Item) -> bool:
	if not _can_act(entity) or not item is GlassFlask:
		return false
	var resolved_board: Board = _board_for(entity)
	var on_ground: bool = resolved_board.get_elements_at(
			resolved_board.get_origin(entity)).has(item)
	if not entity.inventory.has(item) and not on_ground:
		return false
	if (on_ground and not entity.inventory.has(item)
			and not entity.can_reach_ground()):
		return _refuse_ground_reach(entity)
	if (not item.data is ConsumableData
			or (item as GlassFlask).liquid_amount != 100):
		return false
	if _stun_blocks(entity):
		return true
	if not entity.drink(item):
		return false
	AudioManager.play(Helper.SLIME_000)
	_acted = true
	_after_item_change()
	return true


## Reads a book or scroll from the entity's inventory or current tile.
## Books are consumed on a successful read, like scrolls whose effect
## resolves; a scroll that cannot be read is left untouched and costs no
## turn, exactly like a refused book.
func read(entity: Entity, item: Item) -> bool:
	if (not _can_act(entity) or not is_instance_valid(item)
			or not item.data
			or not (item.data is BookData or item.data is ScrollData)):
		return false
	var resolved_board: Board = _board_for(entity)
	var in_inventory: bool = entity.inventory.has(item)
	var on_ground: bool = resolved_board.get_elements_at(
			resolved_board.get_origin(entity)).has(item)
	if not in_inventory and not on_ground:
		return false
	if on_ground and not in_inventory and not entity.can_reach_ground():
		return _refuse_ground_reach(entity)
	if item.data is ScrollData:
		return _read_scroll(entity, item, resolved_board, in_inventory)
	# Book refusals (blindness, confusion, literacy, eyes) report and refuse
	# before the stun roll; [method Entity.read] rechecks purely on commit.
	if entity.check_and_report_read_block(item):
		return false
	if _stun_blocks(entity):
		return true
	if not entity.read(item):
		return false
	return _finish_read(entity, item, resolved_board, in_inventory)


## Reads [param item] as a scroll by behaviour. The standard read gates
## (blank paper, blindness, literacy, eyes, and for calm MAGIC scrolls a
## pickable SELF effect) run first with today's feedback and no XP; each
## behaviour then resolves on its own path, and Literacy XP commits only
## on a resolved read, together with consuming the scroll and spending
## the turn. Refusals keep the scroll and spend nothing.
func _read_scroll(entity: Entity, item: Item, resolved_board: Board,
		in_inventory: bool) -> bool:
	if entity.check_and_report_read_block(item):
		return false
	var scroll: ScrollData = item.data as ScrollData
	var confused: bool = entity.has_property_id(&"confusion")
	match scroll.behavior:
		ScrollData.Behavior.MAGIC:
			var effect_list: Array[MysticEffectData] = (
					scroll.confused_effects if confused else scroll.effects)
			var effect: MysticEffectData = MysticEffectData.pick(
					effect_list, item.mystic_modifier)
			if not effect or effect.get_kind() == MagicEffectData.Kind.NONE:
				if not confused:
					return false
				if _stun_blocks(entity):
					return true
				entity.commit_read(item)
				Journal.nothing_happened(entity)
				return _finish_read(
						entity, item, resolved_board, in_inventory)
			if not _is_resolvable_scroll_effect(
					entity, scroll, effect, resolved_board):
				Journal.nothing_happened(entity)
				return false
			if _stun_blocks(entity):
				return true
			entity.commit_read(item)
			_resolve_scroll_effect(entity, scroll, effect, resolved_board)
			return _finish_read(
					entity, item, resolved_board, in_inventory)
		ScrollData.Behavior.ENCHANTMENT:
			if confused:
				if _stun_blocks(entity):
					return true
				entity.commit_read(item)
				ScrollReading.confused_enchantment(entity)
				return _finish_read(
						entity, item, resolved_board, in_inventory)
			if not entity.is_playable:
				return false
			var outcome: ScrollOutcomeData = scroll.get_outcome(
					item.mystic_modifier, false)
			if (not outcome
					or outcome.target_mode
							!= ScrollOutcomeData.TargetMode.PANEL):
				Journal.nothing_happened(entity)
				return false
			var candidates: Array[Dictionary] = Enchanting.collect_candidates(
					entity, resolved_board)
			if candidates.is_empty():
				Journal.nothing_to_enchant(entity)
				return false
			if _stun_blocks(entity):
				return true
			scroll_target_requested.emit(entity, item, candidates)
			return false
		ScrollData.Behavior.CHARGING:
			if confused:
				return _read_confused_charging(
						entity, item, scroll, resolved_board, in_inventory)
			var outcome: ScrollOutcomeData = scroll.get_outcome(
					item.mystic_modifier, false)
			if not outcome:
				Journal.nothing_happened(entity)
				return false
			match outcome.target_mode:
				ScrollOutcomeData.TargetMode.RANDOM:
					return _read_random_charging(
							entity, item, resolved_board, in_inventory,
							outcome)
				ScrollOutcomeData.TargetMode.PANEL:
					if not entity.is_playable:
						return false
					var candidates: Array[Dictionary] = (
							ItemCandidates.collect(
									entity, resolved_board,
									Callable(ScrollReading,
											&"is_charge_candidate")))
					if candidates.is_empty():
						Journal.nothing_to_charge(entity)
						return false
					if _stun_blocks(entity):
						return true
					scroll_target_requested.emit(entity, item, candidates)
					return false
				_:
					Journal.nothing_happened(entity)
					return false
		ScrollData.Behavior.REMOVE_CURSE:
			if confused:
				return _read_confused_remove_curse(
						entity, item, scroll, resolved_board, in_inventory)
			var outcome: ScrollOutcomeData = scroll.get_outcome(
					item.mystic_modifier, false)
			if (not outcome
					or outcome.target_mode
							!= ScrollOutcomeData.TargetMode.PANEL):
				Journal.nothing_happened(entity)
				return false
			if not entity.is_playable:
				return false
			var candidates: Array[Dictionary] = ItemCandidates.collect(
					entity, resolved_board,
					ScrollReading.modifier_candidate_filter(
							outcome.result_modifier, item))
			if candidates.is_empty():
				Journal.nothing_to_target(entity)
				return false
			if _stun_blocks(entity):
				return true
			scroll_target_requested.emit(entity, item, candidates)
			return false
		_:
			ScrollReading.stub_refusal(entity, item)
			return false


## The confused Remove Curse read: commits first, then curses one uniformly
## picked candidate entry (the item stays unknown; the Journal line is
## generic). With no candidates it still consumes the scroll for one action.
func _read_confused_remove_curse(entity: Entity, item: Item,
		scroll: ScrollData, resolved_board: Board,
		in_inventory: bool) -> bool:
	var outcome: ScrollOutcomeData = scroll.get_outcome(
			item.mystic_modifier, true)
	if not outcome:
		Journal.nothing_happened(entity)
		return false
	var candidates: Array[Dictionary] = ItemCandidates.collect(
			entity, resolved_board,
			ScrollReading.modifier_candidate_filter(
					outcome.result_modifier, item))
	if _stun_blocks(entity):
		return true
	entity.commit_read(item)
	if candidates.is_empty():
		Journal.nothing_happened(entity)
	else:
		var entry: Dictionary = ItemCandidates.pick_random(candidates, _rng)
		var affected_items: Array[Item] = []
		for entry_item: Variant in entry.get("items", []):
			if entry_item is Item:
				affected_items.append(entry_item)
		ScrollReading.set_items_mystic_modifier(
				entity, affected_items, outcome.result_modifier, false)
		Journal.malevolent_aura(entity)
	return _finish_read(entity, item, resolved_board, in_inventory)


## The confused Charging read: restores the rolled mana (the amount actually
## restored is journalled, zero when already full) and consumes the scroll.
## Commits first, so the read line precedes the result.
func _read_confused_charging(entity: Entity, item: Item,
		scroll: ScrollData, resolved_board: Board,
		in_inventory: bool) -> bool:
	var outcome: ScrollOutcomeData = scroll.get_outcome(
			item.mystic_modifier, true)
	if not outcome:
		Journal.nothing_happened(entity)
		return false
	if _stun_blocks(entity):
		return true
	var amount: int = ScrollReading.roll_outcome_amount(outcome, _rng)
	entity.commit_read(item)
	var restored: int = entity.restore_mana(amount)
	Journal.restored_mana(entity, restored)
	return _finish_read(entity, item, resolved_board, in_inventory)


## The calm RANDOM Charging read (cursed): charges one uniformly picked
## candidate entry below its maximum and consumes the scroll. No candidate
## journals and refuses without committing.
func _read_random_charging(entity: Entity, item: Item,
		resolved_board: Board, in_inventory: bool,
		outcome: ScrollOutcomeData) -> bool:
	var candidates: Array[Dictionary] = ItemCandidates.collect(
			entity, resolved_board,
			Callable(ScrollReading, &"is_charge_candidate"))
	if candidates.is_empty():
		Journal.nothing_to_charge(entity)
		return false
	var entry: Dictionary = ItemCandidates.pick_random(candidates, _rng)
	var charged_items: Array[Item] = []
	for entry_item: Variant in entry.get("items", []):
		if entry_item is Item:
			charged_items.append(entry_item)
	if charged_items.is_empty():
		Journal.nothing_to_charge(entity)
		return false
	if _stun_blocks(entity):
		return true
	var amount: int = ScrollReading.roll_outcome_amount(outcome, _rng)
	entity.commit_read(item)
	var added: int = _charge_items(
			charged_items, amount, outcome.fill_to_max)
	Journal.charged(entity, charged_items[0], added)
	return _finish_read(entity, item, resolved_board, in_inventory)


## Adds [param amount] charges to every item in [param items] (or fills each
## to its maximum when [param fill_to_max] is set). Returns the total added.
func _charge_items(items: Array[Item], amount: int,
		fill_to_max: bool) -> int:
	var total_added: int = 0
	for item: Item in items:
		var wanted: int = amount
		if fill_to_max:
			wanted = item.get_max_charges() - item.get_charges()
		total_added += item.add_charges(wanted)
	return total_added


## Whether [param effect] can resolve for a scroll read, which has no aim
## direction. Validation only: nothing resolves or commits here, and a
## failure writes no Journal line (the caller reports it), so a refused
## read neither announces nor reveals nor exercises Literacy.
func _is_resolvable_scroll_effect(entity: Entity, scroll: ScrollData,
		effect: MysticEffectData, resolved_board: Board) -> bool:
	var source: MagicSource = MagicSource.from_scroll(scroll, effect)
	match effect.get_kind():
		MagicEffectData.Kind.HEALING:
			return true
		MagicEffectData.Kind.TELEPORT:
			return _is_valid_magic_teleport(
					entity, source, Vector2i.ZERO, resolved_board, false)
		MagicEffectData.Kind.DAMAGE:
			return _is_valid_magic_damage(
					entity, source, Vector2i.ZERO, resolved_board, false)
		MagicEffectData.Kind.TRANSIENT:
			# Scrolls have no aim, so only a SELF transient can resolve.
			return effect.get_target_kind() == Helper.SpellTarget.SELF
	return false


## Resolves one validated scroll effect through the shared magic resolver.
## Callers commit the read (announce and Literacy) before calling this, so
## the read line precedes these result lines.
func _resolve_scroll_effect(entity: Entity, scroll: ScrollData,
		effect: MysticEffectData, resolved_board: Board) -> void:
	var source: MagicSource = MagicSource.from_scroll(scroll, effect)
	match effect.get_kind():
		MagicEffectData.Kind.HEALING:
			_resolve_magic_healing(entity, source)
		MagicEffectData.Kind.TELEPORT:
			_resolve_magic_teleport(
					entity, source, Vector2i.ZERO, resolved_board)
		MagicEffectData.Kind.DAMAGE:
			_resolve_magic_damage(
					entity, source, Vector2i.ZERO, resolved_board)
		MagicEffectData.Kind.TRANSIENT:
			if effect.get_target_kind() == Helper.SpellTarget.SELF:
				_resolve_magic_transient(
						entity, source, Vector2i.ZERO, resolved_board)


## The shared tail of a committed read (book or scroll): play the flip,
## consume the item from inventory or the tile, spend the turn.
func _finish_read(entity: Entity, item: Item, resolved_board: Board,
		in_inventory: bool) -> bool:
	AudioManager.play(Helper.BOOK_FLIP_1)
	if item.quantity > 1:
		# One stacked copy read; the rest stay carried (or on the tile).
		item.quantity -= 1
		_acted = true
		_after_item_change()
		return true
	if in_inventory:
		if not entity.drop(item, true):
			return false
	else:
		resolved_board.unregister(item)
	item.queue_free()
	_acted = true
	_after_item_change()
	return true


## Commits a targeted scroll read whose selection the player already made:
## revalidates the scroll (still carried, or on the tile and reachable),
## then dispatches by the scroll's behaviour to its resolver, which
## revalidates the chosen items, commits the read (announce and Literacy
## XP, so the read line precedes the result), resolves and consumes the
## scroll. Behaviours without a resolver yet refuse.
func apply_scroll_to_items(entity: Entity, scroll_item: Item,
		items: Array[Item]) -> bool:
	if not _can_act(entity):
		return false
	var resolved_board: Board = _board_for(entity)
	if (not resolved_board or not is_instance_valid(scroll_item)
			or not scroll_item.data is ScrollData):
		return false
	var in_inventory: bool = entity.inventory.has(scroll_item)
	var on_ground: bool = resolved_board.get_elements_at(
			resolved_board.get_origin(entity)).has(scroll_item)
	if not in_inventory and not on_ground:
		return false
	if on_ground and not in_inventory and not entity.can_reach_ground():
		return false
	var scroll_data: ScrollData = scroll_item.data as ScrollData
	match scroll_data.behavior:
		ScrollData.Behavior.ENCHANTMENT:
			return _apply_enchantment_to_items(
					entity, scroll_item, scroll_data, items,
					resolved_board, in_inventory)
		ScrollData.Behavior.CHARGING:
			return _apply_charging_to_items(
					entity, scroll_item, scroll_data, items,
					resolved_board, in_inventory)
		ScrollData.Behavior.REMOVE_CURSE:
			return _apply_remove_curse_to_items(
					entity, scroll_item, scroll_data, items,
					resolved_board, in_inventory)
	return false


## The Enchantment resolver for [method apply_scroll_to_items]: rolls the
## authored outcome's amount once for the whole entry, enchants it through
## [Enchanting.apply] and consumes the scroll. A scroll with no matching
## PANEL outcome journals and refuses before committing. The holder may die
## from an explosion; the scroll is still consumed and the action spent.
func _apply_enchantment_to_items(entity: Entity, scroll_item: Item,
		scroll_data: ScrollData, items: Array[Item], resolved_board: Board,
		in_inventory: bool) -> bool:
	var outcome: ScrollOutcomeData = scroll_data.get_outcome(
			scroll_item.mystic_modifier, false)
	if (not outcome
			or outcome.target_mode != ScrollOutcomeData.TargetMode.PANEL):
		Journal.nothing_happened(entity)
		return false
	var valid_items: Array[Item] = []
	for item: Item in items:
		if Enchanting.is_eligible(item):
			valid_items.append(item)
	if valid_items.is_empty():
		return false
	var delta: int = ScrollReading.roll_outcome_amount(outcome, _rng)
	entity.commit_read(scroll_item)
	Enchanting.apply(entity, valid_items, delta, _rng)
	return _finish_read(entity, scroll_item, resolved_board, in_inventory)


## The Charging resolver for [method apply_scroll_to_items]: rolls the
## authored outcome's amount once (or fills to the maximum), charges the
## whole entry and consumes the scroll. A scroll with no matching PANEL
## outcome journals and refuses before committing.
func _apply_charging_to_items(entity: Entity, scroll_item: Item,
		scroll_data: ScrollData, items: Array[Item], resolved_board: Board,
		in_inventory: bool) -> bool:
	var outcome: ScrollOutcomeData = scroll_data.get_outcome(
			scroll_item.mystic_modifier, false)
	if (not outcome
			or outcome.target_mode != ScrollOutcomeData.TargetMode.PANEL):
		Journal.nothing_happened(entity)
		return false
	var valid_items: Array[Item] = []
	for item: Item in items:
		if ScrollReading.is_charge_candidate(item):
			valid_items.append(item)
	if valid_items.is_empty():
		return false
	var amount: int = ScrollReading.roll_outcome_amount(outcome, _rng)
	entity.commit_read(scroll_item)
	var added: int = _charge_items(
			valid_items, amount, outcome.fill_to_max)
	Journal.charged(entity, valid_items[0], added)
	return _finish_read(entity, scroll_item, resolved_board, in_inventory)


## The Remove Curse resolver for [method apply_scroll_to_items]: applies the
## authored outcome's result modifier to the whole chosen entry (which
## becomes known) and consumes the scroll. A scroll with no matching PANEL
## outcome journals and refuses before committing.
func _apply_remove_curse_to_items(entity: Entity, scroll_item: Item,
		scroll_data: ScrollData, items: Array[Item], resolved_board: Board,
		in_inventory: bool) -> bool:
	var outcome: ScrollOutcomeData = scroll_data.get_outcome(
			scroll_item.mystic_modifier, false)
	if (not outcome
			or outcome.target_mode != ScrollOutcomeData.TargetMode.PANEL):
		Journal.nothing_happened(entity)
		return false
	var filter: Callable = ScrollReading.modifier_candidate_filter(
			outcome.result_modifier, scroll_item)
	var valid_items: Array[Item] = []
	for item: Item in items:
		if bool(filter.call(item)):
			valid_items.append(item)
	if valid_items.is_empty():
		return false
	entity.commit_read(scroll_item)
	ScrollReading.set_items_mystic_modifier(
			entity, valid_items, outcome.result_modifier, true)
	Journal.modifier_applied(
			entity, valid_items[0], outcome.result_modifier)
	return _finish_read(entity, scroll_item, resolved_board, in_inventory)


## Refuses a ground interaction [param entity] cannot reach (levitating
## without flying): a CAN'T REACH label and a journal line, and the turn is
## never spent. Always returns false for the returning call sites.
func _refuse_ground_reach(entity: Entity) -> bool:
	entity.show_floating_label("CAN'T REACH")
	Journal.cant_reach(entity)
	return false


## Refuses a take by an entity whose body has no part that can take items:
## a CAN'T TAKE label and a journal line, and the turn is never spent.
## Always returns false for the returning call sites.
func _refuse_cant_take(entity: Entity) -> bool:
	entity.show_floating_label("CAN'T TAKE")
	Journal.cant_take(entity)
	return false


## Refuses handling a single item that is far too heavy for [param entity]:
## a TOO HEAVY label and a journal line, and the turn is never spent.
## Always returns false for the returning call sites.
func _refuse_too_heavy(entity: Entity, item: Item) -> bool:
	entity.show_floating_label("TOO HEAVY")
	Journal.too_heavy(entity, item)
	return false


## Refuses a throw by an entity whose body has no part that can throw
## items: a CAN'T THROW label and a journal line, and the turn is never
## spent. Always returns false for the returning call sites.
func _refuse_cant_throw(entity: Entity) -> bool:
	entity.show_floating_label("CAN'T THROW")
	Journal.cant_throw(entity)
	return false


func take_stack(entity: Entity, items: Array[Item]) -> bool:
	if items.is_empty() or not _can_act(entity):
		return false
	var resolved_board: Board = _board_for(entity)
	if not resolved_board:
		return false
	var origin: Vector2i = resolved_board.get_origin(entity)
	var elements_at_origin: Array[Base] = resolved_board.get_elements_at(origin)
	# Read untyped until validity is known: assigning a freed item to a
	# typed variable raises before is_instance_valid() can inspect it.
	var representative_value: Variant = items[0]
	if not is_instance_valid(representative_value):
		return false
	var representative: Item = representative_value as Item
	var eligible_items: Array[Item] = []
	for item_value: Variant in items:
		if not is_instance_valid(item_value):
			continue
		var item: Item = item_value as Item
		if (not elements_at_origin.has(item)
				or not representative.is_same_stack_as(item)):
			continue
		eligible_items.append(item)
	# Refusal order is locked: CAN'T TAKE, then CAN'T REACH, then TOO HEAVY.
	# Stacks share data, so the representative's weight decides for the
	# whole stack.
	if not eligible_items.is_empty() and not entity.can_take():
		return _refuse_cant_take(entity)
	if not eligible_items.is_empty() and not entity.can_reach_ground():
		return _refuse_ground_reach(entity)
	if (not eligible_items.is_empty()
			and Encumbrance.is_too_heavy(entity, representative)):
		return _refuse_too_heavy(entity, representative)
	if eligible_items.is_empty():
		return false
	if _stun_blocks(entity):
		return true
	# Copies are counted before the transfer merges stack nodes away.
	var transferred_copies: int = 0
	for item: Item in eligible_items:
		transferred_copies += item.quantity
	# Mystic learning is deferred so the "took" line precedes any sense line.
	var transferred: Array[Item] = entity.take_items(eligible_items, true)
	if transferred.is_empty():
		return false
	# Sources merged into a carried stack are already queued for freeing;
	# unregistering them here (same frame) still removes them from the board.
	for item: Item in transferred:
		resolved_board.unregister(item)
	if representative.data and representative.data.id == &"gold_piece":
		AudioManager.play(Helper.HANDLE_COINS)
	else:
		AudioManager.play(Helper.DRAW_KNIFE_3)
	Journal.took(representative, entity, transferred_copies)
	entity.refresh_mystic_knowledge()
	_acted = true
	_after_item_change()
	return true


## Takes [param amount] copies of ground [param item], capped at its stack
## quantity; the remainder stays on the tile. Gates and refusal order match
## [method take_stack] (per-unit weight decides, as stacks share data).
func take_amount(entity: Entity, item: Item, amount: int) -> bool:
	if amount < 1 or not _can_act(entity) or not is_instance_valid(item):
		return false
	var resolved_board: Board = _board_for(entity)
	if not resolved_board:
		return false
	var origin: Vector2i = resolved_board.get_origin(entity)
	if not resolved_board.get_elements_at(origin).has(item):
		return false
	if not entity.can_take():
		return _refuse_cant_take(entity)
	if not entity.can_reach_ground():
		return _refuse_ground_reach(entity)
	if Encumbrance.is_too_heavy(entity, item):
		return _refuse_too_heavy(entity, item)
	if _stun_blocks(entity):
		return true
	var source_quantity: int = item.quantity
	var transferred_amount: int = entity.take_quantity(
			item, mini(amount, source_quantity))
	if transferred_amount < 1:
		return false
	entity.inventory_changed.emit()
	if transferred_amount >= source_quantity:
		resolved_board.unregister(item)
	if item.data and item.data.id == &"gold_piece":
		AudioManager.play(Helper.HANDLE_COINS)
	else:
		AudioManager.play(Helper.DRAW_KNIFE_3)
	Journal.took(item, entity, transferred_amount)
	entity.refresh_mystic_knowledge()
	_acted = true
	_after_item_change()
	return true


## Performs one queued auto-take or auto-equip as a standalone action at the
## start of this entity's turn.
func perform_pending_auto_slot_action(entity: Entity) -> bool:
	if not _can_act(entity):
		return false
	var resolved_board: Board = _board_for(entity)
	if not resolved_board:
		return false
	while not entity.pending_auto_slot_actions.is_empty():
		var request: Dictionary = entity.pending_auto_slot_actions.front()
		var slot: AnatomyData = request.get("slot") as AnatomyData
		var identity: Dictionary = request.get("identity", {})
		if not is_instance_valid(slot) or identity.is_empty():
			entity.pending_auto_slot_actions.pop_front()
			continue
		var phase: StringName = request.get("phase", &"")
		if phase == &"take":
			# Levitating entities, entities with no take-capable part and
			# too-heavy stacks silently skip ground takes; an equip of
			# something already carried below still runs.
			if not entity.can_reach_ground() or not entity.can_take():
				entity.pending_auto_slot_actions.pop_front()
				continue
			if resolved_board.get_origin(entity) != request.get("origin"):
				entity.pending_auto_slot_actions.pop_front()
				continue
			var ground_stack: Array[Item] = []
			for element: Base in resolved_board.get_elements_at(
					resolved_board.get_origin(entity)):
				if (element is Item
						and entity.item_matches_stack_identity(
								element as Item, identity)):
					ground_stack.append(element as Item)
			if ground_stack.is_empty():
				entity.pending_auto_slot_actions.pop_front()
				continue
			if Encumbrance.is_too_heavy(entity, ground_stack[0]):
				entity.pending_auto_slot_actions.pop_front()
				continue
			if not slot.allow_multiple_of_the_same and ground_stack.size() > 1:
				ground_stack.resize(1)
			# Auto-slot follow-ups are excluded from the stun roll.
			_stun_roll_suppressed += 1
			var took_stack: bool = take_stack(entity, ground_stack)
			_stun_roll_suppressed -= 1
			if not took_stack:
				entity.pending_auto_slot_actions.pop_front()
				continue
			request["phase"] = &"equip"
			entity.pending_auto_slot_actions[0] = request
			return true
		if phase == &"equip":
			var inventory_item: Item = null
			for item: Item in entity.inventory:
				if (not item.is_equipped
						and entity.item_matches_stack_identity(item, identity)):
					inventory_item = item
					break
			if not inventory_item:
				entity.pending_auto_slot_actions.pop_front()
				continue
			_stun_roll_suppressed += 1
			var equip_result: Entity.EquipResult = equip(
					entity, inventory_item, slot, true)
			_stun_roll_suppressed -= 1
			if equip_result == Entity.EquipResult.EQUIPPED or has_acted():
				entity.pending_auto_slot_actions.pop_front()
				return has_acted()
			entity.pending_auto_slot_actions.pop_front()
			continue
		entity.pending_auto_slot_actions.pop_front()
	return false


func _schedule_auto_slot_actions(entity: Entity) -> void:
	if (not is_instance_valid(entity) or not entity.can_reach_ground()
			or not entity.can_take()):
		return
	var resolved_board: Board = _board_for(entity)
	if not resolved_board:
		return
	var origin: Vector2i = resolved_board.get_origin(entity)
	var ground_items: Array[Item] = []
	for element: Base in resolved_board.get_elements_at(origin):
		if element is Item and not (element as Item).is_equipped:
			ground_items.append(element as Item)
	if ground_items.is_empty() or not (entity.data is EntityData):
		return
	var race: RaceData = (entity.data as EntityData).race
	if not race:
		return
	var body: BodyData = entity.get_body()
	if not body:
		return
	for slot: AnatomyData in body.anatomy:
		for identity: Dictionary in entity.get_auto_take_identities(slot):
			var matching_items: Array[Item] = []
			for item: Item in ground_items:
				if entity.item_matches_stack_identity(item, identity):
					matching_items.append(item)
			if matching_items.is_empty():
				continue
			if Encumbrance.is_too_heavy(entity, matching_items[0]):
				continue
			entity.pending_auto_slot_actions.append({
				"slot": slot,
				"identity": identity,
				"origin": origin,
				"phase": &"take",
			})


## Picks up every item under the entity whose data is in [member Entity.auto_take].
## Part of a move, so it costs no extra action and ignores the carry limit:
## encumbrance then applies through the normal inventory signals. Entities
## with no take-capable part, and single items that are too heavy for them,
## are skipped silently.
func _auto_take(entity: Entity) -> void:
	var resolved_board: Board = _board_for(entity)
	if (not is_instance_valid(entity) or not resolved_board
			or not entity.can_reach_ground() or not entity.can_take()):
		return
	var candidates: Array[Item] = []
	var taken: bool = false
	for element: Base in resolved_board.get_elements_at(resolved_board.get_origin(entity)):
		if not element is Item:
			continue
		var item: Item = element as Item
		var item_data: ItemData = item.get_item_data()
		if item.is_equipped or not item_data:
			continue
		if not entity.auto_take.has(item_data):
			continue
		if _matches_last_equipped_auto_slot(entity, item):
			continue
		candidates.append(item)
	var processed: Array[Item] = []
	for representative: Item in candidates:
		if processed.has(representative):
			continue
		var stack_items: Array[Item] = []
		for item: Item in candidates:
			if not representative.is_same_stack_as(item):
				continue
			processed.append(item)
			stack_items.append(item)
		if Encumbrance.is_too_heavy(entity, representative):
			continue
		var transferred_copies: int = 0
		for item: Item in stack_items:
			transferred_copies += item.quantity
		# Mystic learning is deferred so the "took" line precedes any sense line.
		var transferred: Array[Item] = entity.take_items(stack_items, true)
		if transferred.is_empty():
			continue
		for item: Item in transferred:
			resolved_board.unregister(item)
		if representative.data and representative.data.id == &"gold_piece":
			AudioManager.play(Helper.HANDLE_COINS)
		else:
			AudioManager.play(Helper.DRAW_KNIFE_3)
		Journal.took(representative, entity, transferred_copies)
		entity.refresh_mystic_knowledge()
		taken = true
	if taken:
		_after_item_change()


func _matches_last_equipped_auto_slot(entity: Entity, item: Item) -> bool:
	if not (entity.data is EntityData):
		return false
	var race: RaceData = (entity.data as EntityData).race
	if not race:
		return false
	var body: BodyData = entity.get_body()
	if not body:
		return false
	for slot: AnatomyData in body.anatomy:
		for identity: Dictionary in entity.get_auto_take_identities(slot):
			if entity.item_matches_stack_identity(item, identity):
				return true
	return false


## Drops an item onto the entity's tile. [param amount] below 0 (the
## default) or at/past the stack quantity drops the whole stack; a smaller
## positive amount splits that many copies onto the tile and keeps the
## remainder carried. Zero is refused.
func drop(entity: Entity, item: Item, amount: int = -1) -> bool:
	if amount == 0 or not _can_act(entity) or not item:
		return false
	if not entity.inventory.has(item):
		return false
	if (item.is_equipped
			and item.mystic_modifier == Helper.MysticModifier.CURSED):
		return false
	if _stun_blocks(entity):
		return true
	var is_partial: bool = amount >= 1 and amount < item.quantity
	if is_partial:
		if not _drop_partial(entity, item, amount):
			return false
	else:
		if not _drop_item(entity, item, false):
			return false
	_acted = true
	return true


## Partial-drop path: split [param amount] copies off the carried stack and
## place them on the entity's tile (merging into any matching ground stack
## there via [method _place_item]); the remainder stays carried.
func _drop_partial(entity: Entity, item: Item, amount: int) -> bool:
	var entity_level: Level = Level.of(entity)
	var entity_board: Board = _board_for(entity)
	if not entity_level or not entity_board:
		return false
	var origin: Vector2i = entity_board.get_origin(entity)
	var piece: Item = item.split(amount)
	if piece == null:
		return false
	if not _place_item(piece, entity_level, origin):
		piece.queue_free()
		return false
	Journal.dropped(piece, entity, amount)
	_after_item_change()
	return true


## Drops every carried item when [param entity] dies. The cursed rule is
## ignored and the action layer is not consulted, because the entity can no
## longer act.
func drop_all_on_death(entity: Entity) -> void:
	if not is_instance_valid(entity):
		return
	var items: Array[Item] = []
	items.append_array(entity.inventory)
	for item: Item in items:
		_drop_item(entity, item, true)


## Shared drop path. [param _ignore_cursed] is only true for death.
func _drop_item(entity: Entity, item: Item, _ignore_cursed: bool) -> bool:
	if not is_instance_valid(entity) or not item:
		return false
	if not entity.inventory.has(item):
		return false
	if not entity.drop(item, _ignore_cursed):
		return false
	var entity_level: Level = Level.of(entity)
	var origin: Vector2i = (
			_board_for(entity).get_origin(entity)
			if _board_for(entity) else Vector2i.ZERO)
	if not _place_item(item, entity_level, origin):
		return false
	Journal.dropped(item, entity, item.quantity)
	_after_item_change()
	return true


## Shared ground-placement path for normal drops and landed projectiles.
## A landed stackable item merges into a matching stack already on its
## final tile (identity includes mystic modifier and enchantment level) and
## is freed; flight callers pass [param merge_into_stack] false so their
## just-landed projectile node survives its flight animation, landing as
## its own pile instead.
func _place_item(item: Item, level: Level, origin: Vector2i,
		merge_into_stack: bool = true) -> bool:
	if not is_instance_valid(item) or not level:
		return false
	var items_parent: Node2D = level.items_node
	if items_parent:
		if item.get_parent() != items_parent:
			items_parent.add_child(item)
	else:
		if item.get_parent() != self:
			add_child(item)
	var resolved_board: Board = level.board
	if not resolved_board:
		return false
	resolved_board.place(item, origin)
	resolved_board.sync_from_position(item)
	if merge_into_stack and item.is_stackable():
		_merge_into_ground_stack(item, resolved_board)
	return true


## Merges stackable [param item] into the first matching stack on its tile,
## unregistering and freeing [param item]; a no-op without a match. The pile
## it joins is the tile the item landed on.
func _merge_into_ground_stack(item: Item, resolved_board: Board) -> void:
	for element: Base in resolved_board.get_elements_at(
			resolved_board.get_origin(item)):
		if not element is Item:
			continue
		var ground_item: Item = element as Item
		if ground_item == item or not item.is_same_stack_as(ground_item):
			continue
		if ground_item.merge_from(item) < 1:
			continue
		resolved_board.unregister(item)
		if item.get_parent():
			item.get_parent().remove_child(item)
		item.queue_free()
		return


## Equips or unequips an item. A refused cursed item does not spend the turn.
## Every refusal that costs no turn (invalid item, no body part, a cursed
## block) is checked before the stun roll, mirroring [method Entity.equip]'s
## own refusal logic, so a stunned entity is only refused by stun when the
## equip would otherwise have succeeded; a stun then returns
## [constant Entity.EquipResult.REFUSED_STUNNED] with the turn spent.
func equip(
		entity: Entity,
		item: Item,
		preferred_slot: AnatomyData = null,
		merge_matching_equipped_stack: bool = false) -> Entity.EquipResult:
	if not _can_act(entity) or not item:
		return Entity.EquipResult.INVALID
	if (not item.data or not entity.polygon or not entity.inventory.has(item)
			or not entity.data is EntityData
			or not (entity.data as EntityData).race
			or not entity.get_body()):
		return Entity.EquipResult.INVALID
	if item.is_equipped:
		if item.mystic_modifier == Helper.MysticModifier.CURSED:
			Journal.refused_removal(item, entity)
			return Entity.EquipResult.REFUSED_CURSED
	else:
		if not item.data is ItemData:
			return Entity.EquipResult.INVALID
		var equip_item_data: ItemData = item.data as ItemData
		if equip_item_data.equipped_on.is_empty():
			return Entity.EquipResult.INVALID
		var candidate_slots: Array[AnatomyData] = _equip_candidate_slots(
				entity, equip_item_data)
		if candidate_slots.is_empty():
			return Entity.EquipResult.NO_BODY_PART
		var target_slots: Array[AnatomyData] = []
		if equip_item_data.requires_all_slots:
			target_slots.append_array(candidate_slots)
		elif preferred_slot and candidate_slots.has(preferred_slot):
			target_slots.append(preferred_slot)
		else:
			var chosen_slot: AnatomyData = _choose_equip_slot(
					entity, candidate_slots)
			if chosen_slot:
				target_slots.append(chosen_slot)
		if target_slots.is_empty():
			Journal.refused_equip(item, entity)
			return Entity.EquipResult.REFUSED_CURSED
		var can_merge_stack: bool = merge_matching_equipped_stack
		if can_merge_stack:
			for merge_slot: AnatomyData in target_slots:
				if not merge_slot.allow_multiple_of_the_same:
					can_merge_stack = false
					break
				for merge_item: Item in entity.get_equipped_items_in_slot(merge_slot):
					if not merge_item.is_same_stack_as(item):
						can_merge_stack = false
						break
				if not can_merge_stack:
					break
		if not can_merge_stack:
			for target_slot: AnatomyData in target_slots:
				for equipped_item: Item in entity.get_equipped_items_in_slot(
						target_slot):
					if equipped_item.mystic_modifier == Helper.MysticModifier.CURSED:
						Journal.refused_equip(item, entity)
						return Entity.EquipResult.REFUSED_CURSED
	if _stun_blocks(entity):
		return Entity.EquipResult.REFUSED_STUNNED
	var equipped_before: Array[Item] = entity.get_equipped_items()
	var result: Entity.EquipResult = entity.equip(
			item, false, preferred_slot, merge_matching_equipped_stack)
	match result:
		Entity.EquipResult.EQUIPPED:
			var equipped_after: Array[Item] = entity.get_equipped_items()
			for previous_item: Item in equipped_before:
				if not equipped_after.has(previous_item):
					Journal.unequipped(previous_item, entity)
			var processed: Array[Item] = []
			for equipped_item: Item in equipped_after:
				if (equipped_before.has(equipped_item)
						or processed.has(equipped_item)):
					continue
				var stack: Array[Item] = []
				for candidate: Item in equipped_after:
					if (not equipped_before.has(candidate)
							and equipped_item.is_same_stack_as(candidate)):
						stack.append(candidate)
						processed.append(candidate)
				AudioManager.play(Helper.CLOTH_3)
				var stack_copies: int = 0
				for stack_item: Item in stack:
					stack_copies += stack_item.quantity
				Journal.equipped(equipped_item, entity, stack_copies)
			_acted = true
		Entity.EquipResult.UNEQUIPPED:
			AudioManager.play(Helper.HANDLE_SMALL_LEATHER_2)
			Journal.unequipped(item, entity)
			_acted = true
		Entity.EquipResult.REFUSED_CURSED:
			if item.is_equipped:
				Journal.refused_removal(item, entity)
			else:
				Journal.refused_equip(item, entity)
	return result


## Every slot [param item_data] could equip into for [param entity],
## mirroring the candidate-slot rule in [method Entity.equip].
func _equip_candidate_slots(entity: Entity,
		item_data: ItemData) -> Array[AnatomyData]:
	var slots: Array[AnatomyData] = []
	var body: BodyData = entity.get_body()
	if not body:
		return slots
	for bodypart: AnatomyData in body.anatomy:
		if item_data.equipped_on.has(bodypart):
			slots.append(bodypart)
	if item_data.requires_all_slots and slots.size() != item_data.equipped_on.size():
		slots.clear()
	return slots


## The slot [method Entity.equip] would choose for [param entity] without a
## preferred slot, mirroring its choice rule: the first empty slot, else the
## first slot holding multiple items, else the first slot it may displace.
## Returns null when a cursed item blocks every compatible slot.
func _choose_equip_slot(entity: Entity,
		candidate_slots: Array[AnatomyData]) -> AnatomyData:
	var multi_slot: AnatomyData = null
	var fallback_slot: AnatomyData = null
	for equip_slot: AnatomyData in candidate_slots:
		var slot_items: Array[Item] = entity.get_equipped_items_in_slot(equip_slot)
		if slot_items.is_empty():
			return equip_slot
		if equip_slot.allow_multiple_of_the_same:
			if not multi_slot:
				multi_slot = equip_slot
			continue
		if fallback_slot:
			continue
		var holds_cursed: bool = false
		for slot_item: Item in slot_items:
			if slot_item.mystic_modifier == Helper.MysticModifier.CURSED:
				holds_cursed = true
				break
		if not holds_cursed:
			fallback_slot = equip_slot
	return multi_slot if multi_slot else fallback_slot


## Makes a melee attack against [param target]. Hostility is the caller's
## policy: AI tasks and [method bump] decide who is worth attacking, while this
## method only checks that the target is alive and within reach. A natural
## attack may land several strikes per action (see
## [member AttackProfile.strikes]); the facing, reach check, energy cost and
## kill handling still happen once per attack.
## [param allow_breakable_target] is for deliberate strikes
## ([method strike_tile] only): it lets a target standing on a breakable
## structure cell (phasing inside a wall, say) be reached past the
## strict entity check. Every other caller keeps the strict default.
func attack(entity: Entity, target: Entity,
		profile: AttackProfile = null,
		allow_breakable_target: bool = false) -> bool:
	if not _can_act(entity):
		return false
	if not is_instance_valid(target) or target == entity or target.is_dead:
		return false
	var resolved_board: Board = _board_for(entity)
	if not resolved_board:
		return false
	if not resolved_board.can_reach_attack(
			entity, target, _attack_reach(entity, profile),
			allow_breakable_target):
		return false
	if _paralysis_blocks(entity):
		return false
	if _stun_blocks(entity):
		return true
	# Build the profile once per action, after the refusals above: a natural
	# attack is picked by weight with _rng here and every strike of this
	# action uses that same attack.
	var _profile: AttackProfile = profile if profile else Combat.attack_profile(
			entity, null, _rng)
	# One fumble roll per attack action, before any strike: a natural attack
	# (no weapon on its profile) never fumbles.
	if _fumble_blocks(entity, _profile.weapon):
		return true
	entity.face(resolved_board.get_origin(target) - resolved_board.get_origin(entity))
	# Visual only and non-blocking: the lunge must never delay the turn.
	var animator: VisualAnimator = entity.get_visual()
	if (animator and universe
			and Level.of(entity) == Level.of(universe.current_player_entity)):
		animator.play_attack(Vector2(
				resolved_board.get_origin(target)
				- resolved_board.get_origin(entity)))
	var killed: bool = false
	for _strike_index: int in range(maxi(1, _profile.strikes)):
		if (not is_instance_valid(target) or target.is_dead
				or not resolved_board.can_reach_attack(
						entity, target, _attack_reach(entity, _profile),
						allow_breakable_target)):
			break
		killed = _resolve_strike(entity, target, _profile)
		if killed:
			break
	# The killing strike already journalled the slaying and awarded XP.
	last_attack_killed = killed
	_acted = true
	last_cost = TurnManager.ACTION_COST
	return true


## The reach governing one attack: an explicit profile's weapon when it
## has one, 1 for a natural attack profile, otherwise the reach of the
## weapon [method attack] would pick (see [method Entity.get_melee_reach]).
func _attack_reach(entity: Entity, profile: AttackProfile) -> int:
	if profile:
		if (is_instance_valid(profile.weapon)
				and profile.weapon.data is WeaponData):
			return maxi(1, (profile.weapon.data as WeaponData).reach)
		return 1
	return entity.get_melee_reach()


## Deliberately strikes [param tile] at melee reach: the tile must lie
## on one of the 8 lines within the wielded weapon's reach with a clear
## line (see [method Board.reach_line_clear]). A living occupant is
## attacked through [method attack] (gates and fumble included, rolled
## once); a visible non-hostile occupant asks for attack confirmation
## first, as a bump would; an unseen occupant is touch-sensed and
## struck. Otherwise a breakable object takes the strike through
## [method _strike_object], else a breakable structure through
## [method _strike_terrain] (the gates above are
## [method break_terrain]'s), and an empty tile wastes the action on
## empty air. The target cell may be a breakable structure: tiles in
## between and diagonal corners still block, and an unbreakable wall
## stays an invalid target. Returns whether the action was spent.
func strike_tile(entity: Entity, tile: Vector2i) -> bool:
	if not _can_act(entity):
		return false
	var resolved_board: Board = _board_for(entity)
	if not resolved_board:
		return false
	var origin: Vector2i = resolved_board.get_origin(entity)
	if not resolved_board.reach_line_clear(
			origin, tile, entity.get_melee_reach(), true):
		return false
	if _paralysis_blocks(entity):
		return false
	if _stun_blocks(entity):
		return true
	var target: Entity = null
	for element: Base in resolved_board.get_elements_at(tile):
		if (element is Entity and element != entity
				and is_instance_valid(element)
				and not (element as Entity).is_dead):
			target = element as Entity
			break
	if target:
		var perceived: bool = perception != null and (
				perception.can_see(entity, target)
				or perception.can_touch_sense(entity, target))
		if perceived:
			if (entity.is_playable
					and not Helper.are_hostile(entity, target)
					and not target.is_playable and target.brain
					and target.get_effective_team() != Helper.EntityTeam.FOE):
				attack_confirmation_requested.emit(entity, target)
				return false
		else:
			target.mark_touch_sensed_by(entity)
		return attack(entity, target, null, true)
	var object_target: Base = resolved_board.get_damageable_object_at(tile)
	if object_target:
		return _strike_object(entity, object_target)
	var terrain: TerrainData = resolved_board.get_terrain(tile)
	if terrain and terrain.breakable and terrain.max_hp > 0:
		return _strike_terrain(entity, tile, resolved_board, terrain)
	var empty_profile: AttackProfile = Combat.attack_profile(
			entity, null, _rng)
	if _fumble_blocks(entity, empty_profile.weapon):
		return true
	entity.face(tile - origin)
	_acted = true
	last_cost = TurnManager.ACTION_COST
	Journal.strike_empty(entity)
	return true


## Resolves one strike of a melee attack through the shared outcome
## helper, with typed damage and on-hit effects (see
## [method _resolve_attack_outcome]). Returns whether the strike killed
## the target.
func _resolve_strike(entity: Entity, target: Entity,
		profile: AttackProfile) -> bool:
	return _resolve_attack_outcome(entity, target, profile, true, true)


## The shared "resolve an attack against a target and apply the outcome"
## core used by melee strikes, item ranged shots and natural ranged
## shots: the roll, its journal line and labels, damage on a hit, the
## slain line and XP on a kill, or the target's evasion reaction on a
## miss. Returns whether the attack killed the target.
##
## [param use_typed_damage] applies the profile's damage element when it
## has one; item ranged shots pass false to keep their historical untyped
## damage. [param apply_on_hit_effects] rolls the profile's afflictions
## and transient effects on a hit while the target lives; item ranged
## shots pass false because their profiles carry neither.
func _resolve_attack_outcome(entity: Entity, target: Entity,
		profile: AttackProfile, use_typed_damage: bool,
		apply_on_hit_effects: bool) -> bool:
	var result: AttackResult = Combat.resolve_attack(entity, target, profile)
	# Journal filters entity events against the displayed speaker's level.
	Journal.attack_result(result, profile)
	if not result.hit:
		entity.show_floating_label("MISSED")
	elif result.critical:
		entity.show_floating_label("CRITICAL")
	if result.hit:
		if profile.skill and profile.grants_skill:
			entity.exercise_skill(profile.skill)
		if use_typed_damage and profile.damage_element:
			target.take_typed_damage(
					result.damage, profile.damage_element.id, entity)
		else:
			target.take_damage(result.damage, entity)
		result.killed = target.is_dead
		if not target.is_dead and apply_on_hit_effects:
			_apply_attack_afflictions(target, profile)
			target.apply_transient_effects(profile.transient_effects, true)
	else:
		target.on_attack_evaded()
	if result.killed:
		Journal.slain(entity, target)
		award_kill_xp(entity, target)
	return result.killed


## Rolls each on-hit affliction of [param profile] after a landed strike and
## labels the target when an anatomy is missing or the target is immune.
## An already-afflicted target and a failed chance roll stay silent.
func _apply_attack_afflictions(target: Entity, profile: AttackProfile) -> void:
	for attack_affliction: AttackAffliction in profile.afflictions:
		if not attack_affliction or not attack_affliction.affliction:
			continue
		if randf() > attack_affliction.chance:
			continue
		var affliction_result: Entity.AfflictResult = target.add_affliction(
				attack_affliction.affliction)
		match affliction_result:
			Entity.AfflictResult.MISSING_ANATOMY:
				var missing_anatomy: AnatomyData = target.get_missing_anatomy(
						attack_affliction.affliction)
				if missing_anatomy:
					var anatomy_name: String = missing_anatomy.name
					if anatomy_name.is_empty():
						anatomy_name = String(missing_anatomy.id).replace("_", " ")
					target.show_floating_label("NO " + anatomy_name.to_upper())
			Entity.AfflictResult.IMMUNE:
				target.show_floating_label("IMMUNE")
			_:
				pass


## Rolls the symptoms of every affliction [param entity] carries. Called by
## the turn manager after the entity's action resolves, so symptoms trigger
## for playable and non-playable entities alike; only the journal line is
## reserved for playable ones. Stops as soon as the entity dies or is
## removed, which a symptom's own damage may cause.
func tick_afflictions(entity: Entity) -> void:
	if not is_instance_valid(entity):
		return
	for affliction: AfflictionData in entity.get_afflictions():
		if not is_instance_valid(entity) or entity.is_dead:
			return
		if not affliction:
			continue
		for symptom: AfflictionSymptom in affliction.symptoms:
			if not is_instance_valid(entity) or entity.is_dead:
				return
			if not symptom or randf() > symptom.probability:
				continue
			var happened: bool = false
			for effect: SymptomEffect in symptom.effects:
				if not effect:
					continue
				if effect.apply(entity, affliction):
					happened = true
				if not is_instance_valid(entity) or entity.is_dead:
					return
			if happened and entity.is_playable:
				Journal.affliction_symptom(
						entity, affliction, symptom.journal_message)


## Fires the entity's currently resolved ranged loadout in [param direction].
## The action layer owns all board mutations and turn costs.
func fire_ranged(entity: Entity, direction: Vector2i) -> bool:
	if not _can_act(entity):
		return false
	if not is_instance_valid(entity) or entity.tile_size != 1:
		return false
	var resolved_board: Board = _board_for(entity)
	if not resolved_board:
		return false
	var dir: Vector2i = Vector2i(
			int(direction.x > 0) - int(direction.x < 0),
			int(direction.y > 0) - int(direction.y < 0))
	if dir == Vector2i.ZERO:
		return false
	if dir.x != 0 and dir.y != 0:
		var _origin: Vector2i = resolved_board.get_origin(entity)
		if (resolved_board.is_projectile_solid(_origin + Vector2i(dir.x, 0))
				or resolved_board.is_projectile_solid(_origin + Vector2i(0, dir.y))):
			return false
	var loadout: Dictionary = Ranged.get_loadout(entity)
	var projectile: Item = loadout.get("projectile") as Item
	if not is_instance_valid(projectile):
		return false
	var projectile_weapon: WeaponData = projectile.data as WeaponData
	if not projectile_weapon:
		return false
	var origin: Vector2i = resolved_board.get_origin(entity)
	var trace: Dictionary = resolved_board.trace_projectile(
			origin, dir, projectile_weapon.max_distance, entity)
	var target: Entity = trace.get("hit") as Entity
	var landing: Vector2i = trace.get("landing") as Vector2i
	var has_blocked: bool = trace.has("blocked")
	var blocked_cell: Vector2i = trace.get("blocked", Vector2i.ZERO)
	if (projectile.is_equipped
			and projectile.mystic_modifier == Helper.MysticModifier.CURSED):
		Journal.refused_removal(projectile, entity)
		return false
	if _paralysis_blocks(entity):
		return false
	if _stun_blocks(entity):
		return true
	# One fumble roll per shot, before any ammo is split or removed: a
	# launcher fumbles (the ammo stays equipped), otherwise the thrown
	# weapon itself is the one dropped.
	var _shot_launcher: Item = loadout.get("launcher") as Item
	var _fumble_weapon: Item = (
			_shot_launcher if is_instance_valid(_shot_launcher) else projectile)
	if _fumble_blocks(entity, _fumble_weapon):
		return true
	# Fire one copy: a stackable projectile (ammo, or a stackable thrown
	# weapon) splits a single-copy piece that flies and lands (or is
	# destroyed) on its own, leaving the equipped stack in place.
	var projectile_stack: Item = projectile
	if projectile.is_stackable() and projectile.quantity > 1:
		var fired_piece: Item = projectile.split(1)
		if fired_piece != null:
			projectile = fired_piece
			entity.inventory_changed.emit()
	if projectile == projectile_stack and not entity.drop(projectile):
		Journal.refused_removal(projectile, entity)
		return false
	_after_item_change()

	entity.face(dir)
	var animator: VisualAnimator = entity.get_visual()
	if (animator and universe
			and Level.of(entity) == Level.of(universe.current_player_entity)):
		animator.play_attack(Vector2(dir))

	var launcher: Item = loadout.get("launcher") as Item
	Journal.ranged_shot(entity, projectile, launcher)
	AudioManager.play(Helper.CHOP)


	var entity_level: Level = Level.of(entity)
	var items_parent: Node2D = entity_level.items_node if entity_level else null
	var from_world: Vector2 = (
			entity_level.to_global(Board.tile_to_world(origin))
			if entity_level else Board.tile_to_world(origin))
	var to_world: Vector2 = (
			entity_level.to_global(Board.tile_to_world(landing))
			if entity_level else Board.tile_to_world(landing))

	if projectile_weapon.gets_destroyed:
		projectile.in_board = false
		projectile.remove_from_group(&"Elements")
		if items_parent:
			items_parent.add_child(projectile)
		else:
			add_child(projectile)
		projectile.position = Board.tile_to_world(landing)
	else:
		_place_item(projectile, entity_level, landing, false)

	var should_play_flight: bool = (
			entity_level
			and universe
			and entity_level == Level.of(universe.current_player_entity))
	var flight_started: bool = false
	if should_play_flight:
		flight_started = projectile.play_flight(from_world, to_world, dir)
	if not flight_started and projectile_weapon.gets_destroyed:
		projectile.queue_free()

	# TODO(ranged-path-spawns): ammo/weapon path volatiles come here.
	# Ranged weapons otherwise fire no volatile triggers along their
	# path, but a shot stopping at a structure fires its element's
	# trigger on that cell (see [_apply_ranged_impact]).
	var profile: AttackProfile = Ranged.build_profile(entity, loadout)
	var structure_kind: StringName = _item_damage_kind(
			projectile, projectile_weapon)
	var structure_element: ResistanceData = projectile.damage_element_override
	if not structure_element:
		structure_element = projectile_weapon.damage_element
	last_attack_killed = false
	if flight_started:
		# The attack roll lands with the projectile; last_attack_killed
		# stays false for the deferred impact.
		_defer_impact(projectile, func() -> void:
				_apply_ranged_impact(entity, target, profile,
						blocked_cell, has_blocked, structure_kind,
						structure_element, projectile_weapon, landing))
	elif is_instance_valid(target):
		# Item ranged keeps its historical untyped damage and no on-hit
		# effects; its profile grants_skill, so skill exercise is unchanged.
		var target_origin: Vector2i = resolved_board.get_origin(target)
		last_attack_killed = _resolve_attack_outcome(
				entity, target, profile, false, false)
		if projectile_weapon.explosion_radius > 0:
			_detonate_explosion(entity, target_origin, projectile_weapon,
					projectile.get_display_name())
	elif has_blocked:
		_apply_ranged_impact(entity, target, profile,
				blocked_cell, has_blocked, structure_kind, structure_element,
				projectile_weapon, landing)
	elif projectile_weapon.explosion_radius > 0:
		# No flight visual, no target, no blocker: the payload still
		# detonates where the shot lands (at maximum range).
		_detonate_explosion(entity, landing, projectile_weapon,
				projectile.get_display_name())

	_acted = true
	last_cost = TurnManager.ACTION_COST
	return true


## Detonates an explosive projectile's payload centred on [param centre]:
## rolls the explosion dice once at impact and applies the blast with a
## DC derived from the shooter (8 + proficiency + DEX modifier, the spell
## formula at DEX). [param source_text] names the blast in the journal.
## Returns whether anyone was killed by it.
func _detonate_explosion(shooter: Entity, centre: Vector2i,
		weapon: WeaponData, source_text: String = "") -> bool:
	if (not is_instance_valid(shooter) or shooter.is_dead or weapon == null
			or weapon.explosion_radius <= 0):
		return false
	var amount: int = Dice.roll(weapon.explosion_damage_dice,
			weapon.explosion_damage_sides, weapon.explosion_damage_bonus)
	return _apply_blast(shooter, centre, weapon.explosion_radius,
			weapon.explosion_shape, amount, weapon.explosion_damage_type,
			weapon.explosion_damage_element, weapon.explosion_save_ability,
			Combat.spell_save_dc(shooter, &"DEX"), [], null, null,
			source_text)


## The deferred impact of an item ranged shot: resolves the attack roll
## against [param target] when the projectile arrives, or damages the
## breakable structure at [param blocked_cell] the trace stopped at (no
## attack roll, as melee), then fires the projectile element's
## volatile trigger on that cell alone (a cold or water shot douses a
## burning tree it stopped at; ranged path triggers otherwise stay
## unfired, as before). A shooter freed or dead meanwhile cancels
## the shot; a target freed or dead meanwhile takes no damage. Returns
## whether the shot killed an entity; deferred callers ignore it.
func _apply_ranged_impact(shooter: Entity, target: Entity,
		profile: AttackProfile, blocked_cell: Vector2i = Vector2i.ZERO,
		has_blocked: bool = false, structure_kind: StringName = &"physical",
		structure_element: ResistanceData = null,
		explosion_weapon: WeaponData = null,
		landing_cell: Vector2i = Vector2i.ZERO) -> bool:
	if not is_instance_valid(shooter) or shooter.is_dead:
		return false
	var killed: bool = false
	var blast_centre: Vector2i = landing_cell
	if is_instance_valid(target) and not target.is_dead:
		var target_board: Board = _board_for(shooter)
		if target_board:
			blast_centre = target_board.get_origin(target)
		killed = _resolve_attack_outcome(shooter, target, profile, false, false)
	elif has_blocked:
		blast_centre = blocked_cell
		var resolved_board: Board = _board_for(shooter)
		if resolved_board:
			# An object in front takes the hit before the terrain behind it.
			var object_target: Base = resolved_board.get_damageable_object_at(
					blocked_cell)
			if object_target:
				_apply_object_damage(shooter, object_target,
						_roll_profile_damage(shooter, profile), structure_kind)
			else:
				var terrain: TerrainData = resolved_board.get_terrain(blocked_cell)
				if terrain and terrain.breakable and terrain.max_hp > 0:
					_apply_terrain_damage(shooter, blocked_cell, resolved_board,
							terrain, _roll_profile_damage(shooter, profile),
							structure_kind)
			Volatiles.apply_path_triggers(
					Level.of(shooter), [blocked_cell], structure_element)
	# An explosive payload detonates after the primary outcome, centred
	# on the primary target, the blocked cell, or the landing cell.
	if (explosion_weapon != null and explosion_weapon.explosion_radius > 0
			and is_instance_valid(shooter) and not shooter.is_dead):
		var source_text: String = (
				profile.weapon.get_display_name()
				if profile and is_instance_valid(profile.weapon)
				else explosion_weapon.name)
		if _detonate_explosion(shooter, blast_centre, explosion_weapon,
				source_text):
			killed = true
	return killed


## Fires one natural ranged attack of [param entity] in [param direction],
## picking from its ranged pool by weight with [_rng] when
## [param natural_attack] is not given (false when the pool is empty). The
## reach is rolled per shot in the attack's range, so the shot may fall
## short of a farther target; the action is spent either way. No item is
## dropped and no ammo is used. Like [method fire_ranged], only
## single-tile entities fire.
func fire_natural_ranged(entity: Entity, direction: Vector2i,
		natural_attack: NaturalAttackData = null) -> bool:
	if not _can_act(entity):
		return false
	if not is_instance_valid(entity) or entity.tile_size != 1:
		return false
	var resolved_board: Board = _board_for(entity)
	if not resolved_board:
		return false
	var dir: Vector2i = Vector2i(
			int(direction.x > 0) - int(direction.x < 0),
			int(direction.y > 0) - int(direction.y < 0))
	if dir == Vector2i.ZERO:
		return false
	if dir.x != 0 and dir.y != 0:
		var _origin: Vector2i = resolved_board.get_origin(entity)
		if (resolved_board.is_projectile_solid(_origin + Vector2i(dir.x, 0))
				or resolved_board.is_projectile_solid(_origin + Vector2i(0, dir.y))):
			return false
	var chosen_attack: NaturalAttackData = natural_attack
	if not chosen_attack:
		chosen_attack = Combat.pick_natural_attack(entity, true, _rng)
	if not chosen_attack:
		return false
	if _paralysis_blocks(entity):
		return false
	if _stun_blocks(entity):
		return true
	var reach_min: int = mini(chosen_attack.min_range, chosen_attack.max_range)
	var reach_max: int = maxi(chosen_attack.min_range, chosen_attack.max_range)
	var reach: int = _rng.randi_range(reach_min, reach_max)
	var origin: Vector2i = resolved_board.get_origin(entity)
	var trace: Dictionary = resolved_board.trace_projectile(
			origin, dir, reach, entity)
	var target: Entity = trace.get("hit") as Entity
	var landing: Vector2i = trace.get("landing") as Vector2i
	var has_blocked: bool = trace.has("blocked")
	var blocked_cell: Vector2i = trace.get("blocked", Vector2i.ZERO)
	entity.face(dir)
	var animator: VisualAnimator = entity.get_visual()
	if (animator and universe
			and Level.of(entity) == Level.of(universe.current_player_entity)):
		animator.play_attack(Vector2(dir))
	var entity_level: Level = Level.of(entity)
	var projectile: Projectile = null
	if (chosen_attack.projectile_scene and entity_level and universe
			and entity_level == Level.of(universe.current_player_entity)):
		var attack_name: String = chosen_attack.name
		if attack_name.is_empty():
			attack_name = String(chosen_attack.id).replace("_", " ")
		projectile = _spawn_projectile_visual(entity,
				chosen_attack.projectile_scene,
				origin, landing, dir, chosen_attack.damage_element,
				attack_name)
	var profile: AttackProfile = Combat.natural_ranged_profile(
			entity, chosen_attack)
	var path_cells: Array = (trace.get("path") as Array).slice(1)
	last_attack_killed = false
	if projectile:
		# The attack roll and the volatile path triggers land with the
		# projectile; last_attack_killed stays false for the deferral.
		_defer_impact(projectile, func() -> void:
				_apply_natural_ranged_impact(entity, target, profile,
						entity_level, path_cells,
						chosen_attack.damage_element,
						blocked_cell, has_blocked))
	else:
		last_attack_killed = _apply_natural_ranged_impact(entity, target,
				profile, entity_level, path_cells,
				chosen_attack.damage_element, blocked_cell, has_blocked)
	_acted = true
	last_cost = TurnManager.ACTION_COST
	return true


## The impact half of a natural ranged shot: resolves the attack roll
## against [param target], then fires the attack element's volatile
## triggers over the cells it crossed, like magic effects do. A shooter
## freed or dead meanwhile cancels the shot; a target freed or dead
## meanwhile takes no damage, but the path triggers still fire. Returns
## whether the shot killed; deferred callers ignore it.
func _apply_natural_ranged_impact(shooter: Entity, target: Entity,
		profile: AttackProfile, shooter_level: Level, path_cells: Array,
		damage_element: ResistanceData,
		blocked_cell: Vector2i = Vector2i.ZERO,
		has_blocked: bool = false) -> bool:
	if not is_instance_valid(shooter) or shooter.is_dead:
		return false
	var killed: bool = false
	if is_instance_valid(target) and not target.is_dead:
		killed = _resolve_attack_outcome(shooter, target, profile, true, true)
	elif has_blocked:
		var resolved_board: Board = _board_for(shooter)
		if resolved_board:
			var object_target: Base = resolved_board.get_damageable_object_at(
					blocked_cell)
			if object_target:
				_apply_object_damage(shooter, object_target,
						_roll_profile_damage(shooter, profile),
						_profile_damage_kind(profile))
			else:
				var terrain: TerrainData = resolved_board.get_terrain(blocked_cell)
				if terrain and terrain.breakable and terrain.max_hp > 0:
					_apply_terrain_damage(shooter, blocked_cell, resolved_board,
							terrain, _roll_profile_damage(shooter, profile),
							_profile_damage_kind(profile))
	# Triggers fire over the crossed path and, when the shot stopped
	# at a structure, on that cell too (dousing a burning tree).
	var trigger_cells: Array = path_cells.duplicate()
	if has_blocked:
		trigger_cells.append(blocked_cell)
	Volatiles.apply_path_triggers(shooter_level, trigger_cells, damage_element)
	return killed


## Whether [param entity] could throw [param item] right now. The item must
## be carried (equipped included) or lie on the entity's own tile, the body
## must have a throw-capable part, a ground item must be reachable, and a
## single item must not be too heavy. Refusals follow the locked order
## CAN'T THROW, CAN'T REACH (ground only), TOO HEAVY; with
## [param show_feedback] they label and journal, silently otherwise. Never
## spends the turn. Multi-tile throwers are not supported yet, like
## [method fire_ranged].
func validate_throw(entity: Entity, item: Item,
		show_feedback: bool = true) -> bool:
	if not is_instance_valid(entity) or not is_instance_valid(item):
		return false
	var resolved_board: Board = _board_for(entity)
	if not resolved_board:
		return false
	var in_inventory: bool = entity.inventory.has(item)
	var on_ground: bool = resolved_board.get_elements_at(
			resolved_board.get_origin(entity)).has(item)
	if not in_inventory and not on_ground:
		return false
	if not entity.can_throw():
		return _refuse_cant_throw(entity) if show_feedback else false
	# Multi-tile throwers can be added later; for now only single-tile
	# entities throw, exactly like fire_ranged.
	if entity.tile_size != 1:
		return false
	if on_ground and not in_inventory and not entity.can_reach_ground():
		return _refuse_ground_reach(entity) if show_feedback else false
	if Encumbrance.is_too_heavy(entity, item):
		return _refuse_too_heavy(entity, item) if show_feedback else false
	return true


## Throws one unit of [param item] to [param target_tile] for one action.
## The target must lie on one of the eight lines from the thrower within
## [Throwing.get_range]. This is never an attack: no damage, aggro or XP,
## and thrown weapons are not destroyed by being thrown. Landing follows
## the projectile trace: the first living entity hit, otherwise the tile
## before the first blocker (which may be the thrower's own tile).
func throw_item(entity: Entity, item: Item, target_tile: Vector2i) -> bool:
	if not _can_act(entity):
		return false
	if not validate_throw(entity, item):
		return false
	var resolved_board: Board = _board_for(entity)
	var entity_level: Level = Level.of(entity)
	if not resolved_board or not entity_level or not entity_level.board:
		return false
	var origin: Vector2i = resolved_board.get_origin(entity)
	var delta: Vector2i = target_tile - origin
	if delta == Vector2i.ZERO:
		return false
	if not (delta.x == 0 or delta.y == 0 or absi(delta.x) == absi(delta.y)):
		return false
	var distance: int = maxi(absi(delta.x), absi(delta.y))
	if distance < 1 or distance > Throwing.get_range(entity, item):
		return false
	var dir: Vector2i = Vector2i(
			int(delta.x > 0) - int(delta.x < 0),
			int(delta.y > 0) - int(delta.y < 0))
	var trace: Dictionary = resolved_board.trace_projectile(
			origin, dir, distance, entity)
	var hit_target: Entity = trace.get("hit") as Entity
	var landing: Vector2i = trace.get("landing") as Vector2i
	var has_blocked: bool = trace.has("blocked")
	var blocked_cell: Vector2i = trace.get("blocked", Vector2i.ZERO)

	var from_inventory: bool = entity.inventory.has(item)
	if (from_inventory and item.is_equipped
			and item.mystic_modifier == Helper.MysticModifier.CURSED):
		Journal.refused_removal(item, entity)
		return false
	if _stun_blocks(entity):
		return true
	# Throw one unit: a stackable item splits a single-copy piece that
	# flies and lands (or breaks) on its own.
	var thrown_item: Item = item
	if item.is_stackable() and item.quantity > 1:
		var thrown_piece: Item = item.split(1)
		if thrown_piece != null:
			thrown_item = thrown_piece
			entity.inventory_changed.emit()
	if from_inventory and thrown_item == item and not entity.drop(item):
		# Cursed equipped items land here: journal only, no label, no turn.
		Journal.refused_removal(item, entity)
		return false
	if not _place_item(thrown_item, entity_level, landing, false):
		return false
	if from_inventory:
		_after_item_change()

	entity.face(dir)
	var animator: VisualAnimator = entity.get_visual()
	if (animator and universe
			and Level.of(entity) == Level.of(universe.current_player_entity)):
		animator.play_attack(Vector2(dir))
	Journal.threw(entity, thrown_item)
	AudioManager.play(Helper.CHOP)

	var from_world: Vector2 = entity_level.to_global(Board.tile_to_world(origin))
	var to_world: Vector2 = entity_level.to_global(Board.tile_to_world(landing))
	var should_play_flight: bool = (
			universe
			and entity_level == Level.of(universe.current_player_entity))
	var flight_tween: Tween = null
	if should_play_flight:
		flight_tween = thrown_item.play_thrown_flight(from_world, to_world)

	last_throw = {
		"item": thrown_item,
		"hit": hit_target,
		"landing": landing,
		"direction": dir,
	}
	var splash_cells: Array[Vector2i] = [landing]
	if has_blocked:
		splash_cells.append(blocked_cell)
	_resolve_flask_break(entity, thrown_item, entity_level, hit_target, landing,
			flight_tween, splash_cells)
	# A thrown weapon (never anything needing a launcher, and never a
	# flask or other non-weapon) damages a breakable structure it stops
	# at, when the flight lands. Entity damage is unchanged: throwing
	# is still never an attack.
	var thrown_weapon: WeaponData = thrown_item.data as WeaponData
	if (has_blocked and thrown_weapon and not thrown_weapon.requires_weapon):
		var throw_profile: AttackProfile = Combat.weapon_profile(
				thrown_item, entity)
		var throw_kind: StringName = _item_damage_kind(
				thrown_item, thrown_weapon)
		var throw_element: ResistanceData = thrown_item.damage_element_override
		if not throw_element:
			throw_element = thrown_weapon.damage_element
		if flight_tween:
			_defer_impact(thrown_item, func() -> void:
					_apply_thrown_structure_impact(entity, resolved_board,
							blocked_cell, throw_profile, throw_kind,
							throw_element))
		else:
			_apply_thrown_structure_impact(entity, resolved_board,
					blocked_cell, throw_profile, throw_kind, throw_element)
	# An explosive projectile detonates wherever the throw lands (on the
	# entity it hit, the cell it stopped at, or its landing cell), and the
	# thrown copy is consumed by the detonation.
	if thrown_weapon and thrown_weapon.explosion_radius > 0:
		var blast_centre: Vector2i = landing
		if is_instance_valid(hit_target) and not hit_target.is_dead:
			blast_centre = resolved_board.get_origin(hit_target)
		elif has_blocked:
			blast_centre = blocked_cell
		var source_text: String = thrown_item.get_display_name()
		var detonate := func() -> void:
			if not is_instance_valid(entity) or entity.is_dead:
				return
			_detonate_explosion(entity, blast_centre, thrown_weapon,
					source_text)
			if is_instance_valid(thrown_item):
				if resolved_board.get_all_elements().has(thrown_item):
					resolved_board.unregister(thrown_item)
				thrown_item.queue_free()
		if flight_tween:
			_defer_impact(thrown_item, detonate)
		else:
			detonate.call()
	_acted = true
	last_cost = TurnManager.ACTION_COST
	return true


## The structure/object impact of a thrown weapon: damages the breakable
## object at [param cell] (or the breakable terrain behind it) with
## [param profile]'s roll when the throw lands, then fires the item
## element's volatile trigger on that cell alone. A thrower freed or dead
## meanwhile cancels it. Returns whether the target was destroyed.
func _apply_thrown_structure_impact(shooter: Entity, resolved_board: Board,
		cell: Vector2i, profile: AttackProfile, kind_id: StringName,
		element: ResistanceData = null) -> bool:
	if not is_instance_valid(shooter) or shooter.is_dead or not resolved_board:
		return false
	var object_target: Base = resolved_board.get_damageable_object_at(cell)
	if object_target:
		var object_destroyed: bool = _apply_object_damage(shooter, object_target,
				_roll_profile_damage(shooter, profile), kind_id)
		Volatiles.apply_path_triggers(Level.of(shooter), [cell], element)
		return object_destroyed
	var terrain: TerrainData = resolved_board.get_terrain(cell)
	if not terrain or not terrain.breakable or terrain.max_hp <= 0:
		return false
	var destroyed: bool = _apply_terrain_damage(shooter, cell, resolved_board,
			terrain, _roll_profile_damage(shooter, profile), kind_id)
	Volatiles.apply_path_triggers(Level.of(shooter), [cell], element)
	return destroyed


## Landing hook for thrown items: a glass flask (full or empty) may break,
## whatever the landing kind. The break announcement and board
## unregistration resolve immediately, while an entity hit applies the
## flask's contents only when the flight lands, and freeing the node and
## spawning floor decals likewise wait for the flight visual to finish
## when one played, so the flight stays visible.
func _resolve_flask_break(entity: Entity, item: Item, entity_level: Level,
		hit_target: Entity, landing: Vector2i, flight_tween: Tween,
		splash_cells: Array[Vector2i] = []) -> void:
	if not Throwing.should_break_flask(entity, item):
		return
	var flask: GlassFlask = item as GlassFlask
	var liquid_color: Color = flask.liquid_color
	var has_liquid: bool = flask.liquid_amount > 0
	Journal.flask_broke(entity, flask, hit_target)
	# A confirmed break of a non-empty flask splashes its triggers on
	# the break tile, also when it struck an entity there; a flask
	# that stopped at a structure splashes that cell too, so water
	# douses a burning tree it broke against.
	if has_liquid and flask.data is ConsumableData:
		var splash_data: ConsumableData = flask.data as ConsumableData
		var splash_universe: Universe = Universe.of(entity_level) \
				if entity_level else null
		if splash_universe and splash_universe.volatile_system:
			var cells: Array[Vector2i] = splash_cells.duplicate()
			if cells.is_empty():
				cells.append(landing)
			for splash_trigger: StringName in splash_data.splash_triggers:
				splash_universe.volatile_system.trigger(
						entity_level, cells, splash_trigger)
	if (is_instance_valid(hit_target) and has_liquid
			and flask.data is ConsumableData):
		var liquid_data: ConsumableData = flask.data as ConsumableData
		var impact_mystic: Helper.MysticModifier = flask.mystic_modifier
		var apply_liquid_effects := func() -> void:
			if not is_instance_valid(entity) or entity.is_dead:
				return
			if not is_instance_valid(hit_target) or hit_target.is_dead:
				return
			if Dice.rng.randf() > liquid_data.impact_effect_chance:
				return
			if hit_target.apply_consumable_effects(
					liquid_data, impact_mystic):
				# The effect line journals only when the party can see
				# the target; without a universe visibility cannot be
				# disproven, so keep the historical unconditional line.
				var resolved_universe: Universe = Universe.of(hit_target)
				if (is_instance_valid(flask)
						and (resolved_universe == null
								or resolved_universe.is_entity_visible_to_party(
										hit_target))):
					Journal.flask_affected(entity, flask, hit_target)
		if flight_tween:
			# The contents land with the flask, like every other
			# projectile impact; the decals hook below still frees the
			# node after the flight ends.
			_defer_impact(item, apply_liquid_effects)
		else:
			apply_liquid_effects.call()
	if entity_level and entity_level.board:
		entity_level.board.unregister(item)
	var spawn_decals: bool = not is_instance_valid(hit_target)
	if flight_tween:
		flight_tween.finished.connect(
				_on_broken_flask_flight_finished.bind(
						item, entity_level, landing, liquid_color, has_liquid,
						spawn_decals))
	else:
		item.queue_free()
		if spawn_decals:
			_spawn_flask_break_decals(
					entity_level, landing, liquid_color, has_liquid)


## Flight-end follow-up for a broken flask: free the node and, for
## floor/wall/block breaks, reveal the decals.
func _on_broken_flask_flight_finished(item: Item, broken_level: Level,
		landing: Vector2i, liquid_color: Color, has_liquid: bool,
		spawn_decals: bool) -> void:
	if is_instance_valid(item):
		item.queue_free()
	if spawn_decals:
		_spawn_flask_break_decals(
				broken_level, landing, liquid_color, has_liquid)


## Spawns the always-present glass shards and, for a full flask, the spilled
## liquid at [param landing] under the level's decals node, registered on
## the board like other runtime decals.
func _spawn_flask_break_decals(broken_level: Level, landing: Vector2i,
		liquid_color: Color, has_liquid: bool) -> void:
	if not is_instance_valid(broken_level) or not broken_level.board:
		return
	var parent: Node = (
			broken_level.decals_node if broken_level.decals_node
			else broken_level)
	var shards: GlassShards = GLASS_SHARDS_SCENE.instantiate() as GlassShards
	parent.add_child(shards)
	broken_level.board.place(shards, landing)
	if has_liquid:
		var spilled: SpilledLiquid = (
				SPILLED_LIQUID_SCENE.instantiate() as SpilledLiquid)
		parent.add_child(spilled)
		spilled.color = liquid_color
		broken_level.board.place(spilled, landing)


## Zaps an equipped wand. An empty wand still costs the turn and reveals its
## charge count. Healing, damage and teleport effects resolve here; area
## effects resolve through [method zap_wand_at] instead.
func zap_wand(entity: Entity, wand: Wand, direction: Vector2i) -> bool:
	if not _can_act(entity):
		return false
	if (not is_instance_valid(wand)
			or not Wands.get_equipped_wands(entity).has(wand)):
		return false
	var resolved_board: Board = _board_for(entity)
	if not resolved_board:
		return false
	if entity.tile_size != 1:
		return false
	if _stun_blocks(entity):
		return true
	if not wand.has_charges():
		wand.mark_used()
		Journal.wand_empty(entity, wand)
		_acted = true
		last_cost = TurnManager.ACTION_COST
		return true
	var effect: MysticEffectData = Wands.get_effect(wand)
	if effect == null:
		Journal.nothing_happened(entity)
		return false
	if effect.get_target_kind() == Helper.SpellTarget.AREA:
		push_warning("zap_wand: area wand effects need a centre (zap_wand_at)")
		Journal.nothing_happened(entity)
		return false
	var source: MagicSource = MagicSource.from_wand(wand, effect)
	var resolved: bool = false
	match source.get_kind():
		MagicEffectData.Kind.HEALING:
			if wand.consume_charge():
				_resolve_magic_healing(entity, source)
				resolved = true
		MagicEffectData.Kind.DAMAGE:
			if (_is_valid_magic_damage(
					entity, source, direction, resolved_board)
					and wand.consume_charge()):
				_resolve_magic_damage(
						entity, source, direction, resolved_board)
				resolved = true
		MagicEffectData.Kind.TELEPORT:
			if (_is_valid_magic_teleport(
					entity, source, direction, resolved_board)
					and wand.consume_charge()):
				_resolve_magic_teleport(
						entity, source, direction, resolved_board)
				resolved = true
		MagicEffectData.Kind.TRANSIENT:
			if (_is_valid_magic_transient(
					entity, source, direction, resolved_board)
					and wand.consume_charge()):
				_resolve_magic_transient(
						entity, source, direction, resolved_board)
				resolved = true
		MagicEffectData.Kind.NONE:
			push_warning("zap_wand: wand %s has no effect kind"
					% wand.get_display_name())
			Journal.nothing_happened(entity)
	if not resolved:
		return false
	# A self-kill may already have resolved this turn: the death handler
	# resolves the action and advances, resetting the action layer to the
	# next actor. Never overwrite that actor's fresh turn state.
	if entity.is_dead and _actor != entity:
		return true
	_acted = true
	last_cost = TurnManager.ACTION_COST
	_after_item_change()
	return true


## Casts [param spell] in [param direction]. Mana and the turn are spent only
## when the effect actually resolves; area effects resolve through
## [method cast_spell_at] instead.
func cast_spell(entity: Entity, spell: SpellData,
		direction: Vector2i) -> bool:
	if not _can_act(entity):
		return false
	if not Spells.knows(spell, entity):
		return false
	var resolved_board: Board = _board_for(entity)
	if not resolved_board:
		return false
	if entity.tile_size != 1:
		return false
	# Cast order: knows the spell, board checks, a body part that can speak,
	# confusion, then mana.
	if not entity.can_speak_with_body():
		entity.show_floating_label("CAN'T SPEAK")
		Journal.cant_speak(entity)
		return false
	if entity.has_property_id(&"confusion"):
		entity.show_floating_label("CONFUSED")
		Journal.confused(entity)
		return false
	if not Spells.can_afford(spell, entity):
		Journal.spell_no_mana(entity, spell)
		return false
	var effect: SpellSkillLevel = Spells.get_effect(spell, entity)
	if effect == null:
		push_warning("cast_spell: spell %s has no usable effect"
				% spell.name)
		Journal.nothing_happened(entity)
		return false
	if effect.get_target_kind() == Helper.SpellTarget.AREA:
		push_warning("cast_spell: area spell effects need a centre (cast_spell_at)")
		Journal.nothing_happened(entity)
		return false
	if _stun_blocks(entity):
		return true
	var source: MagicSource = MagicSource.from_spell(spell, effect)
	var resolved: bool = false
	match source.get_kind():
		MagicEffectData.Kind.HEALING:
			if entity.spend_mana(spell.mana_cost):
				_resolve_magic_healing(entity, source)
				resolved = true
		MagicEffectData.Kind.DAMAGE:
			if (_is_valid_magic_damage(
					entity, source, direction, resolved_board)
					and entity.spend_mana(spell.mana_cost)):
				_resolve_magic_damage(
						entity, source, direction, resolved_board)
				resolved = true
		MagicEffectData.Kind.TELEPORT:
			if (_is_valid_magic_teleport(
					entity, source, direction, resolved_board)
					and entity.spend_mana(spell.mana_cost)):
				_resolve_magic_teleport(
						entity, source, direction, resolved_board)
				resolved = true
		MagicEffectData.Kind.TRANSIENT:
			if (_is_valid_magic_transient(
					entity, source, direction, resolved_board)
					and entity.spend_mana(spell.mana_cost)):
				_resolve_magic_transient(
						entity, source, direction, resolved_board)
				resolved = true
		MagicEffectData.Kind.NONE:
			push_warning("cast_spell: spell %s has no effect kind"
					% source.get_display_name())
			Journal.nothing_happened(entity)
	if not resolved:
		return false
	# As in zap_wand: a self-kill may already have resolved this turn and
	# advanced to the next actor; leave that fresh turn state untouched
	# (and grant the dead caster no skill XP for the fatal cast).
	if entity.is_dead and _actor != entity:
		return true
	if spell.school != null:
		entity.exercise_skill(spell.school, SPELL_CAST_SKILL_XP)
	_acted = true
	last_cost = TurnManager.ACTION_COST
	return true


## Zaps an equipped wand's AREA effect centred on [param centre]. Gates
## and spending mirror [method zap_wand] (stun, empty-wand reveal, effects
## must be AREA, centre validity, then the charge), and the blast itself
## resolves through [method _resolve_magic_area]. Refusals spend nothing.
func zap_wand_at(entity: Entity, wand: Wand, centre: Vector2i) -> bool:
	if not _can_act(entity):
		return false
	if (not is_instance_valid(wand)
			or not Wands.get_equipped_wands(entity).has(wand)):
		return false
	var resolved_board: Board = _board_for(entity)
	if not resolved_board:
		return false
	if entity.tile_size != 1:
		return false
	if _stun_blocks(entity):
		return true
	if not wand.has_charges():
		wand.mark_used()
		Journal.wand_empty(entity, wand)
		_acted = true
		last_cost = TurnManager.ACTION_COST
		return true
	var effect: MysticEffectData = Wands.get_effect(wand)
	if effect == null:
		Journal.nothing_happened(entity)
		return false
	if effect.get_target_kind() != Helper.SpellTarget.AREA:
		push_warning("zap_wand_at: wand %s has no area effect"
				% wand.get_display_name())
		Journal.nothing_happened(entity)
		return false
	var source: MagicSource = MagicSource.from_wand(wand, effect)
	if not _is_valid_magic_area(entity, source, centre, resolved_board):
		Journal.nothing_happened(entity)
		return false
	if not wand.consume_charge():
		return false
	_resolve_magic_area(entity, source, centre, resolved_board)
	# As in zap_wand: a self-kill may already have resolved this turn.
	if entity.is_dead and _actor != entity:
		return true
	_acted = true
	last_cost = TurnManager.ACTION_COST
	_after_item_change()
	return true


## Casts [param spell]'s AREA effect centred on [param centre]. Gates and
## spending mirror [method cast_spell] (knows, speak, confusion, mana, the
## effect must be AREA, stun, centre validity, then the mana), and the
## blast itself resolves through [method _resolve_magic_area]. Refusals
## spend nothing.
func cast_spell_at(entity: Entity, spell: SpellData,
		centre: Vector2i) -> bool:
	if not _can_act(entity):
		return false
	if not Spells.knows(spell, entity):
		return false
	var resolved_board: Board = _board_for(entity)
	if not resolved_board:
		return false
	if entity.tile_size != 1:
		return false
	if not entity.can_speak_with_body():
		entity.show_floating_label("CAN'T SPEAK")
		Journal.cant_speak(entity)
		return false
	if entity.has_property_id(&"confusion"):
		entity.show_floating_label("CONFUSED")
		Journal.confused(entity)
		return false
	if not Spells.can_afford(spell, entity):
		Journal.spell_no_mana(entity, spell)
		return false
	var effect: SpellSkillLevel = Spells.get_effect(spell, entity)
	if effect == null:
		push_warning("cast_spell_at: spell %s has no usable effect"
				% spell.name)
		Journal.nothing_happened(entity)
		return false
	if effect.get_target_kind() != Helper.SpellTarget.AREA:
		push_warning("cast_spell_at: spell %s has no area effect"
				% source_display_name(spell))
		Journal.nothing_happened(entity)
		return false
	if _stun_blocks(entity):
		return true
	var source: MagicSource = MagicSource.from_spell(spell, effect)
	if not _is_valid_magic_area(entity, source, centre, resolved_board):
		Journal.nothing_happened(entity)
		return false
	if not entity.spend_mana(spell.mana_cost):
		return false
	_resolve_magic_area(entity, source, centre, resolved_board)
	# As in cast_spell: a self-kill may already have resolved this turn
	# (and grants the dead caster no school XP).
	if entity.is_dead and _actor != entity:
		return true
	if spell.school != null:
		entity.exercise_skill(spell.school, SPELL_CAST_SKILL_XP)
	_acted = true
	last_cost = TurnManager.ACTION_COST
	return true


## Display name of a spell for warnings: its authored name, else a
## de-underscored id, else a generic label.
func source_display_name(spell: SpellData) -> String:
	if not spell:
		return "a spell"
	if not spell.name.is_empty():
		return spell.name
	if not String(spell.id).is_empty():
		return String(spell.id).replace("_", " ")
	return "an unnamed spell"


## Whether [param centre] can host [param source]'s blast from
## [param entity]: the source must be an AREA effect, the centre within
## its Chebyshev casting range ([member MagicEffectData.max_range] from
## the caster's origin) and in clear line of sight. Pure check.
func _is_valid_magic_area(entity: Entity, source: MagicSource,
		centre: Vector2i, resolved_board: Board) -> bool:
	if not source or not source.effect:
		return false
	if source.effect.get_target_kind() != Helper.SpellTarget.AREA:
		return false
	var origin: Vector2i = resolved_board.get_origin(entity)
	var delta: Vector2i = centre - origin
	if maxi(absi(delta.x), absi(delta.y)) > maxi(source.effect.max_range, 0):
		return false
	return resolved_board.has_line_of_sight(origin, centre)


## Resolves an AREA effect centred on [param centre]: faces (and lunges)
## toward the centre unless it is the caster's own tile, rolls the damage
## amount and derives the DC now (spell formula by casting ability, wand
## formula by base + proficiency), journals the cast, then applies the
## blast through [method _apply_blast] — deferred until the projectile
## visual lands on the centre when one flies, immediate otherwise.
func _resolve_magic_area(entity: Entity, source: MagicSource,
		centre: Vector2i, resolved_board: Board) -> void:
	var effect: MagicEffectData = source.effect
	AudioManager.play(Helper.LASER_LARGE_004)
	var origin: Vector2i = resolved_board.get_origin(entity)
	var is_self: bool = centre == origin
	var dir: Vector2i = Vector2i(
			int(centre.x > origin.x) - int(centre.x < origin.x),
			int(centre.y > origin.y) - int(centre.y < origin.y))
	if not is_self:
		entity.face(dir)
		var animator: VisualAnimator = entity.get_visual()
		if (animator and universe
				and Level.of(entity) == Level.of(universe.current_player_entity)):
			animator.play_attack(Vector2(dir))
	var amount: int = effect.roll()
	var save_dc: int = (
			Combat.wand_save_dc(entity, effect)
			if source.kind == MagicSource.Kind.WAND
			else Combat.spell_save_dc(entity, (
					source.spell.casting_ability if source.spell else &"INT")))
	var projectile: Projectile = null
	if not is_self:
		projectile = _spawn_magic_projectile(
				entity, source, origin, centre, dir)
	Journal.magic_used(entity, source)
	if projectile:
		_defer_impact(projectile, func() -> void:
				_apply_blast(entity, centre, effect.area_radius,
						effect.area_shape, amount, effect.damage_type,
						effect.damage_element, effect.save_ability, save_dc,
						effect.transients, source, effect))
	else:
		last_attack_killed = _apply_blast(entity, centre, effect.area_radius,
				effect.area_shape, amount, effect.damage_type,
				effect.damage_element, effect.save_ability, save_dc,
				effect.transients, source, effect)


func _resolve_magic_healing(entity: Entity, source: MagicSource) -> void:
	AudioManager.play(Helper.LASER_LARGE_004)
	var effect: MagicEffectData = source.effect
	var healed: int = entity.heal(effect.roll())
	entity.apply_transient_effects(effect.transients, true)
	Journal.magic_used(entity, source)
	Journal.magic_healed(entity, source, healed)


## Whether a TRANSIENT effect can resolve in [param direction]: SELF
## effects need no trace, DIRECTION effects validate exactly like damage
## (corner rule and a projectile scene). Callers spend mana or a charge
## only when this passes.
func _is_valid_magic_transient(entity: Entity, source: MagicSource,
		direction: Vector2i, resolved_board: Board) -> bool:
	if source.effect.get_target_kind() == Helper.SpellTarget.SELF:
		return true
	return _is_valid_magic_damage(entity, source, direction, resolved_board)


## Resolves a TRANSIENT effect: SELF effects and zero-direction aims apply
## to the caster at once; DIRECTION effects trace and fly a projectile,
## applying the transients to the hit entity on arrival (phase 3 impact
## path), auto-hit with no attack roll. No target in range: the
## projectile flies and nothing else happens. The cast journal line
## commits here; the result line lands with the impact.
func _resolve_magic_transient(entity: Entity, source: MagicSource,
		direction: Vector2i, resolved_board: Board) -> void:
	var effect: MagicEffectData = source.effect
	AudioManager.play(Helper.LASER_LARGE_004)
	var dir: Vector2i = Vector2i(
			int(direction.x > 0) - int(direction.x < 0),
			int(direction.y > 0) - int(direction.y < 0))
	if (effect.get_target_kind() == Helper.SpellTarget.SELF
			or dir == Vector2i.ZERO):
		Journal.magic_used(entity, source)
		_apply_magic_transient_impact(entity, source, entity)
		return
	entity.face(dir)
	var animator: VisualAnimator = entity.get_visual()
	if (animator and universe
			and Level.of(entity) == Level.of(universe.current_player_entity)):
		animator.play_attack(Vector2(dir))
	var origin: Vector2i = resolved_board.get_origin(entity)
	var trace: Dictionary = resolved_board.trace_projectile(
			origin, dir, effect.roll_range(), entity)
	var hit_target: Entity = trace.get("hit") as Entity
	var landing: Vector2i = trace.get("landing") as Vector2i
	var projectile: Projectile = _spawn_magic_projectile(
			entity, source, origin, landing, dir)
	Journal.magic_used(entity, source)
	if projectile:
		_defer_impact(projectile, func() -> void:
				_apply_magic_transient_impact(entity, source, hit_target))
	else:
		_apply_magic_transient_impact(entity, source, hit_target)


## The impact half of [method _resolve_magic_transient]: when the effect
## authors a transient save, the target rolls it first (success shows
## RESISTED and journals no effect, like a blocked grant); otherwise the
## effect's transients apply to [param hit_target] with [param caster] as
## their source, journaling the result, or
## [method Journal.magic_no_effect] when the property gate blocks every
## granted property (the gate's own IMMUNE/NO EFFECT labels still show).
## A caster or target freed or dead meanwhile cancels silently.
func _apply_magic_transient_impact(caster: Entity, source: MagicSource,
		hit_target: Entity) -> void:
	if not is_instance_valid(caster) or caster.is_dead:
		return
	if not is_instance_valid(hit_target) or hit_target.is_dead:
		return
	var save_ability: StringName = source.effect.transient_save_ability
	if save_ability != &"":
		var save_dc: int = (
				Combat.wand_save_dc(caster, source.effect)
				if source.kind == MagicSource.Kind.WAND
				else Combat.spell_save_dc(caster, (
						source.spell.casting_ability
						if source.spell else &"INT")))
		var save_result: Dictionary = Combat.roll_saving_throw(
				hit_target, save_ability, save_dc)
		if bool(save_result.get("success", false)):
			hit_target.show_floating_label("RESISTED")
			Journal.magic_no_effect(caster, source, hit_target)
			return
	if hit_target.apply_transient_effects(
			source.effect.transients, true, false, caster):
		Journal.magic_affected(caster, source, hit_target)
	else:
		Journal.magic_no_effect(caster, source, hit_target)


func _is_valid_magic_damage(entity: Entity, source: MagicSource,
		direction: Vector2i, resolved_board: Board,
		report_failure: bool = true) -> bool:
	var effect: MagicEffectData = source.effect
	var failure_reason: String = ""
	var dir: Vector2i = Vector2i(
			int(direction.x > 0) - int(direction.x < 0),
			int(direction.y > 0) - int(direction.y < 0))
	if effect.get_target_kind() != Helper.SpellTarget.DIRECTION:
		failure_reason = "damage effects must target a direction"
	elif dir == Vector2i.ZERO:
		# Self-target: no trace, corner or projectile is involved, so none
		# of the directional checks below apply.
		pass
	else:
		if dir.x != 0 and dir.y != 0:
			var origin: Vector2i = resolved_board.get_origin(entity)
			if (resolved_board.is_projectile_solid(origin + Vector2i(dir.x, 0))
					or resolved_board.is_projectile_solid(
							origin + Vector2i(0, dir.y))):
				failure_reason = "a corner blocks the effect"
		if failure_reason.is_empty():
			if source.projectile_scene == null:
				failure_reason = "the effect has no projectile scene"
	if not failure_reason.is_empty():
		if report_failure:
			push_warning(
					"%s: %s" % [source.get_display_name(), failure_reason])
			Journal.nothing_happened(entity)
		return false
	return true


func _resolve_magic_damage(entity: Entity, source: MagicSource,
		direction: Vector2i, resolved_board: Board) -> void:
	var effect: MagicEffectData = source.effect
	AudioManager.play(Helper.LASER_LARGE_004)
	var dir: Vector2i = Vector2i(
			int(direction.x > 0) - int(direction.x < 0),
			int(direction.y > 0) - int(direction.y < 0))
	# A zero direction targets the caster themselves: no facing change, no
	# attack animation, no trace and no projectile.
	var is_self: bool = dir == Vector2i.ZERO
	var hit_target: Entity = null
	var traversed_cells: Array = []
	var projectile: Projectile = null
	var has_blocked: bool = false
	var blocked_cell: Vector2i = Vector2i.ZERO
	var bounces: Array = []
	if is_self:
		hit_target = entity
	else:
		entity.face(dir)
		var animator: VisualAnimator = entity.get_visual()
		if (animator and universe
				and Level.of(entity) == Level.of(universe.current_player_entity)):
			animator.play_attack(Vector2(dir))
		var origin: Vector2i = resolved_board.get_origin(entity)
		# A reflectable effect traces every leg of its flight up front
		# (see Board.trace_reflecting_projectile); the committed path,
		# bounces and final outcome all land together at impact.
		var trace: Dictionary = (
				resolved_board.trace_reflecting_projectile(
						origin, dir, effect.roll_range(), entity)
				if effect.reflectable
				else resolved_board.trace_projectile(
						origin, dir, effect.roll_range(), entity))
		hit_target = trace.get("hit") as Entity
		var landing: Vector2i = trace.get("landing") as Vector2i
		has_blocked = trace.has("blocked")
		blocked_cell = trace.get("blocked", Vector2i.ZERO)
		bounces = trace.get("bounces", [])
		# Cells the effect actually crossed: everything past the
		# caster's cell up to and including where the trace stopped.
		# A reflecting trace's path holds every leg in flight order.
		traversed_cells = (trace.get("path") as Array).slice(1)
		projectile = _spawn_magic_projectile(entity, source, origin, landing,
				dir, trace.get("path", []) if effect.reflectable else [])
	Journal.magic_used(entity, source)
	last_attack_killed = false
	# The damage amount is rolled and committed now; damage, hit lines,
	# on-hit transients, the slain line/XP and the volatile path triggers
	# land only when the projectile arrives (immediately when nothing
	# flies, and always immediately for a self-target).
	var has_hit: bool = is_instance_valid(hit_target) and not hit_target.is_dead
	var amount: int = effect.roll() if (has_hit or has_blocked) else 0
	if projectile:
		_defer_impact(projectile, func() -> void:
				_apply_magic_damage_impact(entity, source, amount,
						hit_target, traversed_cells,
						blocked_cell, has_blocked, bounces))
	else:
		last_attack_killed = _apply_magic_damage_impact(
				entity, source, amount, hit_target, traversed_cells,
				blocked_cell, has_blocked, bounces)


## The impact half of [method _resolve_magic_damage]: journals each
## reflection in [param bounces] (in flight order), then applies the damage
## rolled at cast time to [param hit_target], with its journal lines,
## on-hit transients, slain line and XP, then fires the effect element's
## volatile triggers over [param traversed_cells]. A caster freed or
## dead meanwhile cancels the impact entirely; a target freed or dead
## meanwhile takes no damage, but the path triggers still fire. Returns
## whether the caster killed the target; deferred callers ignore it, so
## [member last_attack_killed] stays false until held-move melee reads it.
func _apply_magic_damage_impact(caster: Entity, source: MagicSource,
		amount: int, hit_target: Entity, traversed_cells: Array,
		blocked_cell: Vector2i = Vector2i.ZERO,
		has_blocked: bool = false, bounces: Array = []) -> bool:
	if not is_instance_valid(caster) or caster.is_dead:
		return false
	var effect: MagicEffectData = source.effect
	# Reflection lines land with the impact, in flight order, before the
	# final outcome line: the whole multi-leg flight was committed at
	# cast time, so bounces have no moment of their own to journal at.
	for bounce: Dictionary in bounces:
		Journal.magic_reflected(caster, source,
				String(bounce.get("reflector_name", "something")))
	var killed: bool = false
	if is_instance_valid(hit_target) and not hit_target.is_dead:
		var dealt: int = (hit_target.take_typed_damage(
				amount, effect.damage_element.id, caster)
				if effect.damage_element
				else hit_target.take_damage(amount, caster))
		if dealt <= 0:
			Journal.magic_no_effect(caster, source, hit_target)
		else:
			Journal.magic_hit(caster, source, hit_target, dealt)
		if dealt > 0 and not hit_target.is_dead:
			hit_target.apply_transient_effects(effect.transients, true)
		# Dying to your own zap or spell is no kill: no slain line, no XP
		# and last_attack_killed stays false. The death itself is handled
		# by the usual died flow.
		if hit_target.is_dead and hit_target != caster:
			Journal.slain(caster, hit_target)
			award_kill_xp(caster, hit_target)
			killed = true
	elif has_blocked:
		var resolved_board: Board = _board_for(caster)
		if resolved_board:
			var kind_id: StringName = &"physical"
			if effect.damage_element:
				kind_id = effect.damage_element.id
			elif effect.damage_type:
				kind_id = effect.damage_type.id
			var object_target: Base = resolved_board.get_damageable_object_at(
					blocked_cell)
			if object_target:
				_apply_object_damage(caster, object_target, amount, kind_id)
			else:
				var terrain: TerrainData = resolved_board.get_terrain(blocked_cell)
				if terrain and terrain.breakable and terrain.max_hp > 0:
					_apply_terrain_damage(caster, blocked_cell, resolved_board,
							terrain, amount, kind_id)
	# The effect's element fires volatile interactions over the cells
	# it crossed (cold clears Blaze/Steam), including the impact cell
	# and excluding the caster's; a ray stopped by a structure also
	# fires on that cell, so cold douses a burning tree it hits.
	# Elementless effects trigger nothing.
	var trigger_cells: Array = traversed_cells.duplicate()
	if has_blocked:
		trigger_cells.append(blocked_cell)
	# A reflected flight also fires on each reflective face it bounced
	# off, including a final bounce that exhausted the flight's range.
	for bounce: Dictionary in bounces:
		var bounce_blocked: Vector2i = bounce.get(
				"blocked_cell", Vector2i.ZERO)
		if bounce_blocked != Vector2i.ZERO:
			trigger_cells.append(bounce_blocked)
	Volatiles.apply_path_triggers(Level.of(caster), trigger_cells,
			effect.damage_element, effect)
	return killed


## The shared blast impact: [param amount] (rolled once by the caller for
## every victim) bursts over the cells of [method Board.area_cells] around
## [param centre]. Every entity there rolls a saving throw of
## [param save_ability] against [param save_dc] — success halves the damage
## (floored, then resistance applies), failure takes it full, and only a
## failed save that dealt damage applies [param transients]. The caster is
## not exempt. Breakable structures and objects in the blast take full
## damage with no save, then volatile triggers/spawns fire over the
## affected cells. Kills other than the caster's own grant slain lines and
## XP. A caster freed or dead meanwhile cancels the blast entirely (the
## deferred-impact pattern). [param magic_source] selects the magic
## journal lines; otherwise [param source_text] names the blast (arrows).
## Returns whether anyone was killed by it.
func _apply_blast(caster: Entity, centre: Vector2i, radius: int,
		shape: Helper.AreaShape, amount: int, damage_type: DamageData,
		damage_element: ResistanceData, save_ability: StringName,
		save_dc: int, transients: Array[TransientEffectData],
		magic_source: MagicSource = null,
		effect_for_volatiles: MagicEffectData = null,
		source_text: String = "") -> bool:
	if not is_instance_valid(caster) or caster.is_dead:
		return false
	var resolved_board: Board = _board_for(caster)
	if not resolved_board:
		return false
	var kind_id: StringName = &"physical"
	if damage_element:
		kind_id = damage_element.id
	elif damage_type:
		kind_id = damage_type.id
	if source_text.is_empty():
		source_text = "the blast"
	var cells: Array[Vector2i] = resolved_board.area_cells(
			centre, radius, shape)
	var victims: Array[Entity] = []
	var objects: Array[Base] = []
	for cell: Vector2i in cells:
		for element: Base in resolved_board.get_elements_at(cell):
			if not is_instance_valid(element):
				continue
			if element is Entity:
				var victim: Entity = element as Entity
				if not victim.is_dead and not victims.has(victim):
					victims.append(victim)
			elif element.is_breakable() and not objects.has(element):
				objects.append(element)
	var any_killed: bool = false
	for victim: Entity in victims:
		var save_roll: Dictionary = Combat.roll_saving_throw(
				victim, save_ability, save_dc)
		var saved: bool = bool(save_roll.get("success", false))
		var effective: int = (
				int(floor(float(amount) / 2.0)) if saved else amount)
		var dealt: int = (
				victim.take_typed_damage(effective, damage_element.id, caster)
				if damage_element
				else victim.take_damage(effective, caster))
		if magic_source:
			if dealt <= 0:
				Journal.magic_no_effect(caster, magic_source, victim)
			elif saved:
				Journal.magic_saved(caster, magic_source, victim, dealt,
						int(save_roll.get("total", 0)), save_dc)
			else:
				Journal.magic_hit(caster, magic_source, victim, dealt)
		else:
			if dealt <= 0:
				Journal.blast_no_effect(caster, source_text, victim)
			elif saved:
				Journal.blast_saved(caster, source_text, victim, dealt,
						int(save_roll.get("total", 0)), save_dc)
			else:
				Journal.blast_hit(caster, source_text, victim, dealt)
		if dealt > 0 and not saved and not victim.is_dead:
			victim.apply_transient_effects(transients, true)
		if victim.is_dead and victim != caster:
			Journal.slain(caster, victim)
			award_kill_xp(caster, victim)
			any_killed = true
	for cell: Vector2i in cells:
		var terrain: TerrainData = resolved_board.get_terrain(cell)
		if terrain and terrain.breakable and terrain.max_hp > 0:
			_apply_terrain_damage(caster, cell, resolved_board, terrain,
					amount, kind_id)
	for object_target: Base in objects:
		if is_instance_valid(object_target) and object_target.is_breakable():
			_apply_object_damage(caster, object_target, amount, kind_id)
	Volatiles.apply_path_triggers(Level.of(caster), cells, damage_element,
			effect_for_volatiles)
	return any_killed


func _is_valid_magic_teleport(entity: Entity, source: MagicSource,
		direction: Vector2i, resolved_board: Board,
		report_failure: bool = true) -> bool:
	var effect: MagicEffectData = source.effect
	var failure_reason: String = ""
	var effect_target: Helper.SpellTarget = effect.get_target_kind()
	if effect_target == Helper.SpellTarget.DIRECTION:
		var dir: Vector2i = Vector2i(
				int(direction.x > 0) - int(direction.x < 0),
				int(direction.y > 0) - int(direction.y < 0))
		if dir == Vector2i.ZERO:
			# Self-target: no ray is traced, so no corner check applies.
			pass
		elif dir.x != 0 and dir.y != 0:
			var origin: Vector2i = resolved_board.get_origin(entity)
			if (resolved_board.is_ray_solid(origin + Vector2i(dir.x, 0))
					or resolved_board.is_ray_solid(
							origin + Vector2i(0, dir.y))):
				failure_reason = "a corner blocks the effect"
	elif effect_target != Helper.SpellTarget.SELF:
		failure_reason = "teleport effects must target a direction or self"
	if not failure_reason.is_empty():
		if report_failure:
			push_warning(
					"%s: %s" % [source.get_display_name(), failure_reason])
			Journal.nothing_happened(entity)
		return false
	return true


func _resolve_magic_teleport(entity: Entity, source: MagicSource,
		direction: Vector2i, resolved_board: Board) -> void:
	var effect: MagicEffectData = source.effect
	AudioManager.play(Helper.LASER_LARGE_004)
	Journal.magic_used(entity, source)
	var is_direction: bool = (
			effect.get_target_kind() == Helper.SpellTarget.DIRECTION)
	var dir: Vector2i = Vector2i(
			int(direction.x > 0) - int(direction.x < 0),
			int(direction.y > 0) - int(direction.y < 0))
	# A DIRECTION effect aimed with a zero direction targets the caster
	# themselves, like a SELF effect: no facing change and no ray traced.
	var is_self: bool = is_direction and dir == Vector2i.ZERO
	if is_direction and not is_self:
		entity.face(dir)
		var animator: VisualAnimator = entity.get_visual()
		if (animator and universe
				and Level.of(entity) == Level.of(universe.current_player_entity)):
			animator.play_attack(Vector2(dir))
	var entity_level: Level = Level.of(entity)
	var targets: Array[Base] = []
	if not is_direction or is_self:
		if effect.teleport_entity and entity.can_be_teleported():
			targets.append(entity)
		if is_self and effect.teleport_item:
			# Teleportable elements sharing the caster's tile go along.
			# Targets are collected before anything moves.
			for element: Base in resolved_board.get_elements_at(
					resolved_board.get_origin(entity)):
				if (Board.is_teleportable_element(element)
						and not targets.has(element)):
					targets.append(element)
	else:
		var origin: Vector2i = resolved_board.get_origin(entity)
		var trace: Dictionary = resolved_board.trace_ray(
				origin, dir, effect.roll_range(), entity)
		if effect.teleport_entity:
			var traced_entities: Array[Entity] = trace.get("entities")
			for candidate: Entity in traced_entities:
				if candidate.can_be_teleported():
					targets.append(candidate)
		if effect.teleport_item:
			var traced_elements: Array[Base] = trace.get("elements")
			targets.append_array(traced_elements)
	var moved_targets: Array[Base] = []
	for target: Base in targets:
		if not is_instance_valid(target):
			continue
		var origins: Array[Vector2i] = resolved_board.collect_teleport_origins(
				target, entity_level)
		if origins.is_empty():
			Journal.magic_no_effect(entity, source, target)
			continue
		var destination: Vector2i = origins[randi() % origins.size()]
		resolved_board.move_element(target, destination)
		var target_animator: VisualAnimator = target.get_visual()
		if target_animator:
			target_animator.cancel_slide()
		moved_targets.append(target)
		Journal.magic_teleported(entity, source, target)
	if moved_targets.is_empty():
		Journal.nothing_happened(entity)
		return
	if universe:
		for moved: Base in moved_targets:
			universe.after_element_moved(moved)
		var fog: FogOfWar = universe.fog_of_war
		if fog:
			fog.refresh()


func _spawn_magic_projectile(entity: Entity, source: MagicSource,
		origin_tile: Vector2i, landing_tile: Vector2i, dir: Vector2i,
		flight_path: Array = []) -> Projectile:
	var effect: MagicEffectData = source.effect
	return _spawn_projectile_visual(entity, source.projectile_scene, origin_tile,
			landing_tile, dir,
			effect.damage_element if effect else null,
			source.get_display_name(), flight_path)


## Whether any committed projectile impact is still in flight. The turn
## manager must not advance (or let the player act) while this holds.
func has_pending_impacts() -> bool:
	return _pending_impacts > 0


## Forces every pending impact to land now, in commit order. Headless
## tests use this instead of waiting for flight tweens; a projectile that
## arrives afterwards settles nothing twice.
func flush_pending_impacts() -> void:
	var pending: Array[Dictionary] = _pending_impact_entries.duplicate()
	for entry: Dictionary in pending:
		_settle_impact(entry)


## Defers [param impact] until [param flight_source] lands. The source is
## the flying [Projectile] or [Item] (both emit `arrived`), or null when
## nothing will fly (other levels, zero distance, missing scene), in
## which case [param impact] runs immediately. Impact callables guard
## their caster and target themselves: a freed caster or a target that
## died or was freed meanwhile takes no damage.
func _defer_impact(flight_source: Node, impact: Callable) -> void:
	if flight_source == null:
		impact.call()
		return
	var entry: Dictionary = {
		"callable": impact, "settled": false, "source": flight_source}
	_pending_impact_entries.append(entry)
	_pending_impacts += 1
	flight_source.connect(&"arrived", _settle_impact.bind(entry))
	# A source freed without arriving (level teardown, test cleanup) must
	# not strand the pending counter; settling then runs the guarded
	# impact, which skips whatever no longer exists.
	flight_source.tree_exited.connect(_settle_impact.bind(entry))


func _settle_impact(entry: Dictionary) -> void:
	if bool(entry["settled"]):
		return
	entry["settled"] = true
	_pending_impact_entries.erase(entry)
	_pending_impacts -= 1
	_disconnect_impact_entry(entry)
	(entry["callable"] as Callable).call()
	if _pending_impacts == 0:
		impacts_settled.emit()


## Disconnects [param entry]'s settle callbacks from its flight source, so
## the connections never outlive the entry. A source node can fly again
## after landing and recovery (a projectile-only weapon fired from the
## quiver, recovered, and fired again); without this, the stale connection
## makes the next [method _defer_impact] connect fail as a duplicate and
## strands that impact unsettled forever.
func _disconnect_impact_entry(entry: Dictionary) -> void:
	var flight_source: Node = entry.get("source") as Node
	if not is_instance_valid(flight_source):
		return
	var settle_callable: Callable = _settle_impact.bind(entry)
	if flight_source.is_connected(&"arrived", settle_callable):
		flight_source.disconnect(&"arrived", settle_callable)
	if flight_source.is_connected(&"tree_exited", settle_callable):
		flight_source.disconnect(&"tree_exited", settle_callable)


## Spawns one visual-only [Projectile] from [param scene] flying from
## [param origin_tile] to [param landing_tile] under the entity level's
## projectiles node, or along [param flight_path] (every tile of a
## reflected flight, in order) when one is given. It only actually flies on the player's current
## level; anywhere else it is freed immediately and null is returned,
## since callers resolve hits themselves there. Returns the flying
## projectile, whose `arrived` signal lands the committed hit, or null
## when nothing flies. [param display_name] names warnings about a
## missing scene or a scene whose root is not a [Projectile].
func _spawn_projectile_visual(entity: Entity, scene: PackedScene,
		origin_tile: Vector2i, landing_tile: Vector2i, dir: Vector2i,
		element: ResistanceData = null,
		display_name: String = "projectile",
		flight_path: Array = []) -> Projectile:
	if scene == null:
		push_warning("%s: no projectile scene" % display_name)
		return null
	var instance: Node = scene.instantiate()
	var projectile: Projectile = instance as Projectile
	if not projectile:
		instance.free()
		push_warning("%s: projectile scene root is not a Projectile"
				% display_name)
		return null
	projectile.in_board = false
	if element:
		projectile.element = element
	var entity_level: Level = Level.of(entity)
	var parent_node: Node = self
	if entity_level:
		parent_node = entity_level.get_projectiles_node()
	parent_node.add_child(projectile)
	var should_play_flight: bool = (
			entity_level
			and universe
			and entity_level == Level.of(universe.current_player_entity))
	if should_play_flight and (landing_tile != origin_tile
			or flight_path.size() > 1):
		var parent_2d: Node2D = parent_node as Node2D
		if flight_path.size() > 1:
			# fly_along() moves in its parent's local space, so convert
			# globals back, one waypoint per tile of the flight.
			var waypoints: Array = []
			for path_tile: Variant in flight_path:
				var tile_world: Vector2 = entity_level.to_global(
						Board.tile_to_world(path_tile))
				waypoints.append(parent_2d.to_local(tile_world))
			projectile.fly_along(waypoints)
		else:
			var from_world: Vector2 = entity_level.to_global(
					Board.tile_to_world(origin_tile))
			var to_world: Vector2 = entity_level.to_global(
					Board.tile_to_world(landing_tile))
			# fly() moves in its parent's local space, so convert globals back.
			projectile.fly(parent_2d.to_local(from_world),
					parent_2d.to_local(to_world), dir)
		return projectile
	projectile.queue_free()
	return null


## Awards [param victim]'s experience to the [param killer] that landed the
## killing blow. Ranged and spell kills must call this same method.
func award_kill_xp(killer: Entity, victim: Entity) -> void:
	if not is_instance_valid(killer) or killer.is_dead:
		return
	if not is_instance_valid(victim) or killer == victim:
		return
	if not (victim.data is EntityData):
		return
	var reward: int = Challenge.xp_reward(victim)
	if reward <= 0:
		return
	Journal.gained_xp(killer, reward)
	killer.gain_xp(reward)


## Opens the interaction/break prompt for whatever stands on
## [param target_tile] for a playable [param entity]: an element's
## interaction choices, a locked element's unlock/locked prompt, a
## breakable element's break prompt, or a breakable terrain's break
## prompt, in that order. Returns whether the attempt was consumed (a
## panel opened, or a locked element refused), so callers stop instead
## of moving. [param allow_walkable_interaction_prompts] also prompts
## for walkable elements, as the deliberate right-click approach does.
## [param allow_terrain_break_prompts] gates only the breakable-terrain
## prompt: ordinary bumps pass [code]false[/code] so walking into a tree
## or wall does not interrupt movement, while deliberate panels (the
## keyboard interact-target handler, a forced right-click approach) pass
## [code]true[/code]. Callers decide eligibility: [method bump] only
## calls this for prompt-allowing steps that would not pass through, and
## the keyboard interact-target handler forces it.
func prompt_interaction_at(entity: Entity, target_tile: Vector2i,
		allow_walkable_interaction_prompts: bool = false,
		allow_terrain_break_prompts: bool = true) -> bool:
	var resolved_board: Board = _board_for(entity)
	if not resolved_board or not entity.is_playable:
		return false
	for element: Base in resolved_board.get_elements_at(target_tile):
		if element is Door:
			var door: Door = element as Door
			if door.is_concealed_by_wall() or door.is_broken():
				continue
		var can_prompt_for_element: bool = (
				not element.walkable or allow_walkable_interaction_prompts)
		if can_prompt_for_element:
			var choices: Array[Dictionary] = element.get_interaction_choices(entity)
			if not choices.is_empty():
				interaction_choices_requested.emit(entity, element, choices)
				if universe:
					universe._cancel_held_move()
				return true
		# Locked prompts apply only while intact: a damaged locked object
		# is struck directly by the bump instead (see [method bump]); its
		# trap still detonates when the strike destroys it.
		if (element.is_locked() and can_prompt_for_element
				and element.is_intact()):
			if element.has_equipped_key_for_lock(entity):
				lock_confirmation_requested.emit(entity, element)
				if universe:
					universe._cancel_held_move()
			else:
				Journal.locked(element, entity)
				if element.is_breakable():
					break_confirmation_requested.emit(entity, element)
					if universe:
						universe._cancel_held_move()
			return true
		# Only an undamaged, non-pushable object prompts for breaking here:
		# a damaged one is struck directly by the bump (see [method bump]),
		# and a pushable one (a crate) must still push on bump. The
		# deliberate interact panel forces prompts through
		# [param allow_walkable_interaction_prompts].
		var can_break_prompt: bool = can_prompt_for_element and not (
				element.pushable and not allow_walkable_interaction_prompts)
		if (element.is_breakable() and element.is_intact()
				and can_break_prompt):
			break_confirmation_requested.emit(entity, element)
			if universe:
				universe._cancel_held_move()
			return true
	var breakable_terrain: TerrainData = resolved_board.get_terrain(target_tile)
	if (breakable_terrain and breakable_terrain.breakable
			and breakable_terrain.max_hp > 0
			and resolved_board.get_terrain_damage(target_tile) == 0):
		# Only an undamaged structure prompts; once damaged, a bump
		# strikes it directly (see [method bump]). When terrain break
		# prompts are suppressed (an ordinary bump), the bump is simply
		# refused and breaking stays a deliberate panel choice.
		# A blind bump still learns the wall by touch either way,
		# like every other refused step into it.
		last_move_learned_blocker = _remember_touched_blockers_for_blind(
				entity, target_tile)
		if not allow_terrain_break_prompts:
			return false
		terrain_break_confirmation_requested.emit(entity, target_tile)
		if universe:
			universe._cancel_held_move()
		return true
	return false


## Player-facing movement: bump into a visible living hostile to attack it,
## otherwise walk (or push) like [method move]. Neutral and friendly entities
## never trigger an attack without confirmation. Bumping an entity that
## cannot be seen or touch-sensed yet only touch-senses it for the next bump:
## nothing is attacked, no dialog opens, and no turn is spent.
func bump(entity: Entity, direction: Vector2i,
		allow_hazard: bool = false,
		allow_interaction_prompts: bool = true,
		allow_walkable_interaction_prompts: bool = false,
		force_interaction_prompts: bool = false) -> bool:
	if not _can_act(entity):
		return false
	var resolved_board: Board = _board_for(entity)
	if not resolved_board:
		return false
	var dir: Vector2i = Vector2i(int(direction.x > 0) - int(direction.x < 0),
			int(direction.y > 0) - int(direction.y < 0))
	if dir == Vector2i.ZERO:
		return false
	entity.face(dir)
	last_move_learned_blocker = false
	# Paralysis refuses first, for free, before any prompt: no attack,
	# interaction, hazard, hole or stairs prompt happens, and neither the
	# stun roll nor confusion rolls.
	if _paralysis_blocks(entity):
		return false
	# Stun rolls next, once per attempt, before any prompt: a trigger
	# spends the action and neither confusion nor a prompt happens.
	if _stun_blocks(entity):
		return true
	# Confusion rolls once, here, before any prompt: a redirect replaces
	# the whole attempt (no interaction, hazard, hole or stairs prompts).
	if _attempt_confused_redirect(entity, resolved_board, dir):
		return _acted
	var target_tile: Vector2i = resolved_board.get_origin(entity) + dir
	var bumped_unseen_entity: bool = false
	for element: Base in resolved_board.get_elements_at(target_tile):
		if not element is Entity:
			continue
		var target: Entity = element as Entity
		if not is_instance_valid(target) or target == entity or target.is_dead:
			continue
		var perceived: bool = false
		if perception:
			perceived = (perception.can_see(entity, target)
					or perception.can_touch_sense(entity, target))
		if not perceived:
			target.mark_touch_sensed_by(entity)
			bumped_unseen_entity = true
			continue
		if resolved_board.can_reach_adjacent_attack(entity, target):
			if Helper.are_hostile(entity, target):
				return attack(entity, target)
			if (entity.is_playable and not target.is_playable and target.brain
					and target.get_effective_team() != Helper.EntityTeam.FOE
					and allow_interaction_prompts):
				attack_confirmation_requested.emit(entity, target)
				return false
		break
	if bumped_unseen_entity:
		if universe:
			universe._dispel_fog_of_war()
		return false
	# A phasing step passes through phasable elements and terrain, so it
	# must not stop to prompt for them (the deliberate right-click
	# approach forces the prompt instead). On an unphasable cell the
	# mover walks, and prompts behave as for any walking bump.
	var phasing_passthrough: bool = (
			not force_interaction_prompts
			and resolved_board.resolve_move_mode(
					target_tile, entity.get_move_mode())
				== Helper.MoveMode.PHASE)
	# An ordinary bump into an undamaged breakable structure is refused
	# silently (no break prompt; see [method prompt_interaction_at]), so
	# its tile must not fall through to the hazard prompt below either:
	# the structure cannot be stepped onto, harmful effects or not.
	var terrain_break_suppressed: bool = false
	if (entity.is_playable and allow_interaction_prompts
			and not force_interaction_prompts and not phasing_passthrough):
		var bumped_terrain: TerrainData = resolved_board.get_terrain(target_tile)
		terrain_break_suppressed = (
				bumped_terrain and bumped_terrain.breakable
				and bumped_terrain.max_hp > 0
				and resolved_board.get_terrain_damage(target_tile) == 0)
	if (allow_interaction_prompts and not phasing_passthrough
			and prompt_interaction_at(
					entity, target_tile,
					allow_walkable_interaction_prompts,
					force_interaction_prompts)):
		return false
	# An already-damaged breakable structure is struck directly instead
	# of prompting again; the destroying strike ends a held move through
	# [member last_attack_killed], so the entity does not walk on by itself.
	if (entity.is_playable and allow_interaction_prompts
			and not phasing_passthrough):
		var damaged_terrain: TerrainData = resolved_board.get_terrain(target_tile)
		if (damaged_terrain and damaged_terrain.breakable
				and damaged_terrain.max_hp > 0
				and resolved_board.get_terrain_damage(target_tile) > 0):
			return _strike_terrain(
					entity, target_tile, resolved_board, damaged_terrain)
		# The same for an already-damaged choice-less object (a door's
		# choice panel above pre-empts this, as does pushing a crate:
		# a damaged pushable still pushes instead of being struck).
		var damaged_object: Base = resolved_board.get_damageable_object_at(
				target_tile)
		if (damaged_object and not damaged_object.is_intact()
				and not damaged_object.pushable):
			return _strike_object(entity, damaged_object)
	if (entity.is_playable and not allow_hazard
			and not terrain_break_suppressed
			and not _is_standing_on_harmful_terrain(entity, resolved_board)):
		var hazard_terrain: TerrainData = resolved_board.get_terrain(target_tile)
		if hazard_terrain:
			for effect: TerrainEffect in hazard_terrain.effects:
				if effect and effect.is_harmful_to(entity):
					hazard_confirmation_requested.emit(
							entity, dir, hazard_terrain.name)
					if universe:
						universe._cancel_held_move()
					return false
	if (entity.is_playable and not allow_hazard and not entity.trapped_in
			and _known_trap_hole_at(resolved_board, entity, target_tile)):
		hazard_confirmation_requested.emit(entity, dir, "Fall into the hole?")
		if universe:
			universe._cancel_held_move()
		return false
	return _move_from_bump_flagged(entity, dir)


func use_stairs(entity: Entity, stairs: Stairs) -> bool:
	if not is_instance_valid(entity) or entity.is_dead:
		return _stairs_failure("the entity is invalid or dead.")
	var resolved_board: Board = _board_for(entity)
	if not resolved_board or not is_instance_valid(stairs):
		return _stairs_failure("the entity's board or the stairs are unavailable.")
	if not resolved_board.get_elements_at(resolved_board.get_origin(entity)).has(stairs):
		return _stairs_failure("the entity is not standing on the confirmed stairs.")
	var entity_level: Level = Level.of(entity)
	if not entity_level or not stairs.target_level or not universe:
		return _stairs_failure("the source level, target level, or universe is unavailable.")
	var target_level: Level = universe.get_or_create_level(stairs.target_level)
	if not target_level:
		return _stairs_failure(
				"target level '%s' could not be loaded." % stairs.target_level.id)
	var arrival: Stairs = target_level.find_stairs(stairs.target_stairs_id)
	if not arrival:
		return _stairs_failure(
				"level '%s' has no stairs with id '%s'."
				% [target_level.name, stairs.target_stairs_id])
	if entity != _actor:
		return _stairs_failure("the confirmed entity is not the active turn actor.")
	if _paralysis_blocks(entity):
		return false
	if _stun_blocks(entity):
		return true
	if not universe.transfer_entity(entity, target_level, arrival):
		return false
	_acted = true
	last_cost = TurnManager.ACTION_COST
	return true


## Uses the teleport pad [param entity] is standing on, mirroring
## [method use_stairs]: the actor must be standing on [param pad]. A blocked
## destination refuses for free with the usual BLOCKED label and journal
## line; a stun spends the action like any other. On success the pad
## teleports the entity and the usual post-step follow-ups run (board index
## sync, hole filling/environment through the move signal, and the
## universe's fog and ground-panel updates), and the action is spent.
func use_teleport_pad(entity: Entity, pad: TeleportPad) -> bool:
	if not is_instance_valid(entity) or entity.is_dead or not entity.is_playable:
		return false
	if not is_instance_valid(pad):
		return false
	var resolved_board: Board = _board_for(entity)
	if not resolved_board:
		return false
	if entity != _actor:
		return false
	if not resolved_board.get_elements_at(resolved_board.get_origin(entity)).has(pad):
		return false
	if not pad.would_teleport():
		return false
	if not pad.can_teleport(entity):
		# Teleporting re-checks and owns the BLOCKED feedback for a refused
		# entity; a blocked pad spends no turn.
		pad.teleport(entity)
		return false
	if _paralysis_blocks(entity):
		return false
	if _stun_blocks(entity):
		return true
	if not pad.teleport(entity):
		return false
	resolved_board.sync_from_position(entity)
	_acted = true
	last_cost = TurnManager.ACTION_COST
	if entity.pushable and _fill_hole_under(entity, resolved_board):
		return true
	if universe:
		universe.after_element_moved(entity)
	_schedule_auto_slot_actions(entity)
	_auto_take(entity)
	return true


func _stairs_failure(reason: String) -> bool:
	push_warning("Stair transition refused: %s" % reason)
	return false


## Spends the action without doing anything in the world.
func wait(entity: Entity) -> bool:
	if not _can_act(entity):
		return false
	_acted = true
	return true


func _can_act(entity: Entity) -> bool:
	if not _board_for(entity) or not is_instance_valid(entity):
		return false
	if entity.is_dead:
		return false
	if entity != _actor or _acted:
		return false
	return not entity.is_queued_for_deletion()


## Rolls the climb-out check for a trapped [param entity] about to move.
## Returns true only when the roll failed: the action is spent (STUCK label,
## journal, held move cancelled) and the caller must not move. Success
## releases the entity so the pending move proceeds in the same action.
## Not trapped returns false without rolling.
func _hole_escape_failed(entity: Entity) -> bool:
	var hole: Hole = entity.trapped_in
	if not hole:
		return false
	var roll: Dictionary = Dice.roll_d20(entity.get_ability_modifier(&"DEX"))
	if int(roll["total"]) >= hole.escape_dc:
		hole.release(entity)
		return false
	entity.show_floating_label("STUCK")
	Journal.hole_escape_failed(entity, hole)
	_acted = true
	if universe:
		universe._cancel_held_move()
	return true


## Whether pushing [param pushable] from [param move_to] along [param dir]
## is blocked by the tile the mover would take or the tile beyond.
func _is_push_blocked(resolved_board: Board, pushable: Base, dir: Vector2i,
		move_to: Vector2i) -> bool:
	# The mover takes the pushable's former tile, so it must be free for
	# everything else on it (e.g. a closed door under the crate).
	for element: Base in resolved_board.get_elements_at(move_to):
		if element != pushable and not element.walkable:
			return true
	for element: Base in resolved_board.get_elements_at(move_to + dir):
		if not element.walkable:
			return true
	return resolved_board.is_tile_blocked(
			move_to + dir, pushable, Helper.MoveMode.WALK)


func _push(entity: Entity, pushable: Base, dir: Vector2i, move_to: Vector2i) -> bool:
	var resolved_board: Board = _board_for(entity)
	if not resolved_board:
		return false
	# TODO: Not everything that is pushable is a Crate.
	var crate: Crate = pushable if pushable is Crate else null
	if not crate:
		return false
	if _is_push_blocked(resolved_board, crate, dir, move_to):
		return false
	# Move the crate first so the pusher takes its vacated tile.
	_move_element(crate, dir)
	_move_element(entity, dir)
	_schedule_auto_slot_actions(entity)
	_auto_take(entity)
	_acted = true
	return true


func _move_element(element: Base, dir: Vector2i) -> void:
	var resolved_board: Board = _board_for(element)
	if not resolved_board:
		return
	_move_element_to(element, resolved_board.get_origin(element) + dir)


## Moves [param element] to [param to_origin] with every follow-up a normal
## step fires: index sync from the final position (landing on a teleport
## pad just rests there; pads only fire on explicit use), and the universe's
## after-move handling (fog dispel for the player, environment updates).
## Shared by steps and blinks.
func _move_element_to(element: Base, to_origin: Vector2i) -> void:
	var resolved_board: Board = _board_for(element)
	if not resolved_board:
		return
	resolved_board.move_element(element, to_origin)
	resolved_board.sync_from_position(element)
	if element.pushable and _fill_hole_under(element, resolved_board):
		return
	if universe:
		universe.after_element_moved(element)


## A pushable element landing on an unfilled hole it fits through fills the
## hole and is consumed; a larger one stays on top and reveals the hole.
## Returns true when [param element] was consumed. Unregistering first
## keeps board watchers (for example goals) consistent.
func _fill_hole_under(element: Base, resolved_board: Board) -> bool:
	var origin: Vector2i = resolved_board.get_origin(element)
	for cell: Vector2i in Board.footprint_cells(origin, element.tile_size):
		for other: Base in resolved_board.get_elements_at(cell):
			if not other is Hole:
				continue
			var hole: Hole = other as Hole
			if hole.filled:
				continue
			if element.tile_size <= hole.tile_size:
				resolved_board.unregister(element)
				element.queue_free()
				hole.filled = true
				hole.reveal()
				Journal.hole_filled(element)
				return true
			hole.reveal()
	return false


func _after_item_change() -> void:
	if universe:
		universe.after_item_change()
