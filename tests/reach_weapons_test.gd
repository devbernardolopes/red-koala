extends Node

## Reach weapons (phase 4): spear/bullwhip reach 2 strikes along the 8
## lines, board/action reach checks, gates, mouse/path/aim integration,
## the Strike panel row and the info Reach row. Expectations derive
## from authored resources.

class ReachTestUniverse:
	extends Universe

	var cursor_tile: Vector2i = Vector2i.ZERO

	func _ready() -> void:
		# The test wires every member by hand (see mouse_stairs test).
		pass

	func _world_tile_at_cursor() -> Vector2i:
		return cursor_tile


class CountingTurnManager:
	extends TurnManager

	var spent_actions: int = 0

	func on_player_action() -> void:
		if state == State.PLAYER and actions and actions.has_acted():
			spent_actions += 1
		if actions:
			actions.begin_turn(current_actor)


var failures: PackedStringArray = []
var _attack_confirmations: int = 0
var _floor_data: TerrainData = null
var _wall_data: TerrainData = null
var _brick_data: TerrainData = null
var _board: Board = null
var _equipment_items: Array[Item] = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	await _test_reach_weapons()
	if failures.is_empty():
		print("Reach weapon tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _test_reach_weapons() -> void:
	var main_hand: AnatomyData = load(
			"res://resources/bodyparts/shared/main_hand.tres") as AnatomyData
	var quiver: AnatomyData = load(
			"res://resources/bodyparts/shared/quiver.tres") as AnatomyData
	_floor_data = load(
			"res://resources/terrain/dungeon_floor.tres") as TerrainData
	_wall_data = load("res://resources/terrain/wall.tres") as TerrainData
	_brick_data = load("res://resources/terrain/brick_wall.tres") as TerrainData
	var spear_data: WeaponData = load(
			"res://resources/items/weapons/spear.tres") as WeaponData
	var bullwhip_data: WeaponData = load(
			"res://resources/items/weapons/bullwhip.tres") as WeaponData
	var sword_data: WeaponData = load(
			"res://resources/items/weapons/long_sword.tres") as WeaponData
	var bow_data: WeaponData = load(
			"res://resources/items/weapons/bow.tres") as WeaponData
	var arrow_data: WeaponData = load(
			"res://resources/items/weapons/arrow.tres") as WeaponData
	var invisibility_prop: PropertyData = load(
			"res://resources/properties/invisibility.tres") as PropertyData
	var door_scene: PackedScene = load("res://scenes/door.tscn") as PackedScene
	_expect(main_hand != null and quiver != null and _floor_data != null
			and _wall_data != null and _brick_data != null and spear_data != null
			and bullwhip_data != null and sword_data != null
			and bow_data != null and arrow_data != null
			and invisibility_prop != null and door_scene != null,
			"Reach test content should load.")
	if (not main_hand or not quiver or not _floor_data or not _wall_data
			or not _brick_data or not spear_data or not bullwhip_data or not sword_data
			or not bow_data or not arrow_data or not invisibility_prop
			or not door_scene):
		return
	_expect(spear_data.reach == 2 and bullwhip_data.reach == 2
			and sword_data.reach == 1,
			"Spear and bullwhip should author reach 2, long sword 1.")
	_expect(InputMap.has_action(&"reach_attack"),
			"The reach_attack input action should be bound.")

	# Info Reach row derived from the authored spear.
	var spear_item: Item = _make_equipment_item(spear_data)
	var spear_info_rows: Dictionary = _rows_of(ItemInfoBuilder.build(spear_item))
	_expect(String(spear_info_rows.get("Reach", "")) == str(spear_data.reach),
			"The info panel should show the spear's Reach row.")

	var universe: ReachTestUniverse = ReachTestUniverse.new()
	var hud_scene: PackedScene = load("res://scenes/hud/hud.tscn")
	var hud: Hud = hud_scene.instantiate() as Hud
	hud.name = "Hud"
	universe.add_child(hud)
	var canvas_modulate: CanvasModulate = CanvasModulate.new()
	canvas_modulate.name = "CanvasModulate"
	universe.add_child(canvas_modulate)
	var filters: CanvasLayer = CanvasLayer.new()
	filters.name = "Filters"
	universe.add_child(filters)
	var turn_manager: CountingTurnManager = CountingTurnManager.new()
	turn_manager.name = "TurnManager"
	universe.add_child(turn_manager)

	var level: Level = Level.new()
	universe.add_child(level)
	var board: Board = Board.new()
	board.name = "Board"
	level.add_child(board)
	level.board = board
	_board = board
	var entities_node: Node2D = Node2D.new()
	entities_node.name = "Entities"
	level.add_child(entities_node)
	var decals_node: Node2D = Node2D.new()
	decals_node.name = "Decals"
	level.add_child(decals_node)

	var actions: EntityActions = EntityActions.new()
	turn_manager.add_child(actions)
	actions.board = board
	actions.perception = Perception.new(board)
	actions.universe = universe
	turn_manager.actions = actions
	turn_manager.perception = actions.perception
	actions.attack_confirmation_requested.connect(
			func(_attacker: Entity, _target: Entity) -> void:
				_attack_confirmations += 1)
	actions.attack_confirmation_requested.connect(
			universe._on_attack_confirmation_requested)

	add_child(universe)
	await get_tree().process_frame
	await get_tree().process_frame

	level.board = board
	universe.hud = hud
	universe.turn_manager = turn_manager
	universe.active_level = level
	hud.choice_activated.connect(universe._on_choice_activated)

	var actor: Entity = _make_actor(entities_node, main_hand, quiver, "Aria")
	var spear: Item = _make_equipment_item(spear_data)
	actor.inventory = [spear]
	_expect(actor.equip(spear) == Entity.EquipResult.EQUIPPED,
			"The spear should equip for reach tests.")
	universe.party = [actor]
	universe.current_player_entity = actor
	Journal.speaker = actor

	_test_melee_reach_values(actor, entities_node, main_hand, quiver,
			spear_data, bullwhip_data, sword_data, bow_data, arrow_data)
	_test_strike_directions(actions, actor, level, entities_node)
	_test_refusals_and_blockers(
			actions, actor, level, entities_node, decals_node, door_scene)
	_test_empty_invisible_and_friendly(
			actions, actor, level, entities_node, invisibility_prop)
	_test_bump_unchanged(actions, actor, level, entities_node, spear)
	_test_gates(actions, actor, level, entities_node, main_hand, spear_data)
	_test_structure_strikes(universe, turn_manager, actions, actor, level,
			entities_node, main_hand, spear_data)
	await _test_mouse_and_path(
			universe, hud, turn_manager, actions, actor, level, entities_node,
			main_hand, quiver, bow_data, arrow_data)
	_test_panel_and_aim(
			universe, hud, turn_manager, actions, actor, level,
			entities_node, main_hand, quiver, bow_data, arrow_data)

	Journal.speaker = null
	universe.free()
	for item: Item in _equipment_items:
		if is_instance_valid(item):
			item.free()


func _test_melee_reach_values(actor: Entity, entities_node: Node2D,
		main_hand: AnatomyData, quiver: AnatomyData,
		spear_data: WeaponData, bullwhip_data: WeaponData,
		sword_data: WeaponData, bow_data: WeaponData,
		arrow_data: WeaponData) -> void:
	_expect(actor.get_melee_reach() == spear_data.reach,
			"With a spear equipped, melee reach should be the spear's.")
	var whip_actor: Entity = _make_actor(entities_node, main_hand, quiver, "Whip")
	var whip: Item = _make_equipment_item(bullwhip_data)
	whip_actor.inventory = [whip]
	whip_actor.equip(whip)
	_expect(whip_actor.get_melee_reach() == bullwhip_data.reach,
			"With a bullwhip equipped, melee reach should be its reach.")
	var sword_actor: Entity = _make_actor(
			entities_node, main_hand, quiver, "Sword")
	var sword: Item = _make_equipment_item(sword_data)
	sword_actor.inventory = [sword]
	sword_actor.equip(sword)
	_expect(sword_actor.get_melee_reach() == 1,
			"A normal sword should keep reach 1.")
	var bow_actor: Entity = _make_actor(entities_node, main_hand, quiver, "Bow")
	var bow: Item = _make_equipment_item(bow_data)
	var arrow: Item = _make_equipment_item(arrow_data)
	bow_actor.inventory = [bow, arrow]
	bow_actor.equip(bow)
	bow_actor.equip(arrow)
	_expect(bow_actor.get_melee_reach() == 1,
			"A bow loadout should keep melee reach 1.")
	var bare_actor: Entity = _make_actor(entities_node, main_hand, quiver, "Bare")
	_expect(bare_actor.get_melee_reach() == 1,
			"Unarmed melee reach should be 1.")
	for extra: Entity in [whip_actor, sword_actor, bow_actor, bare_actor]:
		_board.unregister(extra)
		extra.free()


func _test_strike_directions(actions: EntityActions, actor: Entity,
		level: Level, entities_node: Node2D) -> void:
	var board: Board = _board
	for direction: Vector2i in Board.NEIGHBOURS:
		_reset_area(Vector2i(0, 0))
		board.place(actor, Vector2i.ZERO)
		var foe: Entity = _make_foe(entities_node, "Goblin")
		board.place(foe, Vector2i.ZERO + direction * 2)
		actions.begin_turn(actor)
		Journal.clear()
		var struck: bool = actions.strike_tile(actor, direction * 2)
		_expect(struck
				and actions.has_acted()
				and (_journal_contains("hits Goblin")
						or _journal_contains("misses Goblin")
						or _journal_contains("critical hit on Goblin"))
				and board.get_origin(actor) == Vector2i.ZERO,
				"A reach strike should land in direction %s." % direction)
		board.unregister(foe)
		foe.free()


func _test_refusals_and_blockers(actions: EntityActions, actor: Entity,
		level: Level, entities_node: Node2D, decals_node: Node2D,
		door_scene: PackedScene) -> void:
	var board: Board = _board
	# Wall terrain between: refused through the wall, nothing spent.
	actions.begin_turn(actor)
	_reset_area(Vector2i(0, 4))
	board.place(actor, Vector2i(0, 4))
	board.set_terrain(Vector2i(1, 4), _wall_data)
	var foe: Entity = _make_foe(entities_node, "Goblin")
	board.place(foe, Vector2i(2, 4))
	_expect(not actions.strike_tile(actor, Vector2i(2, 4))
			and not actions.has_acted() and foe.hit_points == foe.max_hit_points,
			"A strike through a wall should be refused for free.")
	board.unregister(foe)
	foe.free()

	# Closed door between: same refusal.
	actions.begin_turn(actor)
	_reset_area(Vector2i(0, 4))
	board.place(actor, Vector2i(0, 4))
	var door: Door = door_scene.instantiate() as Door
	decals_node.add_child(door)
	board.place(door, Vector2i(1, 4))
	foe = _make_foe(entities_node, "Goblin")
	board.place(foe, Vector2i(2, 4))
	_expect(door.walkable == false
			and not actions.strike_tile(actor, Vector2i(2, 4))
			and not actions.has_acted(),
			"A strike through a closed door should be refused for free.")
	board.unregister(door)
	door.free()
	board.unregister(foe)
	foe.free()

	# Diagonal corner blocked on the first step, then the second.
	actions.begin_turn(actor)
	_reset_area(Vector2i(0, 4))
	board.place(actor, Vector2i(0, 4))
	board.set_terrain(Vector2i(1, 4), _wall_data)
	foe = _make_foe(entities_node, "Goblin")
	board.place(foe, Vector2i(2, 6))
	_expect(not actions.strike_tile(actor, Vector2i(2, 6))
			and not actions.has_acted(),
			"A strike cutting the first diagonal corner should refuse.")
	board.set_terrain(Vector2i(1, 4), _floor_data)
	board.set_terrain(Vector2i(2, 5), _wall_data)
	actions.begin_turn(actor)
	_expect(not board.can_reach_attack(actor, foe, actor.get_melee_reach())
			and not actions.strike_tile(actor, Vector2i(2, 6))
			and not actions.has_acted(),
			"A strike cutting the second diagonal corner should refuse.")
	board.unregister(foe)
	foe.free()

	# A creature between blocks neither the strike nor is itself hit.
	actions.begin_turn(actor)
	_reset_area(Vector2i(0, 4))
	board.place(actor, Vector2i(0, 4))
	var middle_foe: Entity = _make_foe(entities_node, "Middle")
	board.place(middle_foe, Vector2i(1, 4))
	foe = _make_foe(entities_node, "Goblin")
	board.place(foe, Vector2i(2, 4))
	actions.begin_turn(actor)
	Journal.clear()
	actions.strike_tile(actor, Vector2i(2, 4))
	_expect(middle_foe.hit_points == middle_foe.max_hit_points
			and board.get_origin(middle_foe) == Vector2i(1, 4)
			and actions.has_acted(),
			"A creature between should not be hit by a reach strike.")
	board.unregister(middle_foe)
	middle_foe.free()
	board.unregister(foe)
	foe.free()


func _test_empty_invisible_and_friendly(actions: EntityActions,
		actor: Entity, level: Level, entities_node: Node2D,
		invisibility_prop: PropertyData) -> void:
	var board: Board = _board
	# Empty tile: wasted strike, turn spent, journal line, no movement.
	actions.begin_turn(actor)
	_reset_area(Vector2i(0, 8))
	board.place(actor, Vector2i(0, 8))
	Journal.clear()
	_expect(actions.strike_tile(actor, Vector2i(2, 8))
			and actions.has_acted()
			and actions.last_cost == TurnManager.ACTION_COST
			and board.get_origin(actor) == Vector2i(0, 8)
			and _journal_contains("strikes at empty air"),
			"Striking an empty tile should waste the action on empty air.")

	# Invisible occupant: struck, then touch-sensed.
	actions.begin_turn(actor)
	_reset_area(Vector2i(0, 8))
	board.place(actor, Vector2i(0, 8))
	var ghost: Entity = _make_foe(entities_node, "Ghost")
	ghost.add_property(invisibility_prop)
	board.place(ghost, Vector2i(2, 8))
	_expect(not actions.perception.can_see(actor, ghost),
			"Precondition: the ghost should be unseen.")
	actions.begin_turn(actor)
	Journal.clear()
	_expect(actions.strike_tile(actor, Vector2i(2, 8))
			and actions.has_acted()
			and ghost.is_touch_sensed_by(actor)
			and (_journal_contains("hits Ghost")
					or _journal_contains("misses Ghost")
					or _journal_contains("critical hit on Ghost")),
			"An invisible occupant should be struck and touch-sensed.")
	board.unregister(ghost)
	ghost.free()


func _test_bump_unchanged(actions: EntityActions, actor: Entity,
		level: Level, entities_node: Node2D, spear: Item) -> void:
	var board: Board = _board
	# Bump into an adjacent foe still attacks in place with the spear.
	actions.begin_turn(actor)
	_reset_area(Vector2i(0, 12))
	board.place(actor, Vector2i(0, 12))
	var foe: Entity = _make_foe(entities_node, "Goblin")
	board.place(foe, Vector2i(1, 12))
	Journal.clear()
	var bumped: bool = actions.bump(actor, Vector2i.RIGHT)
	_expect(bumped
			and board.get_origin(actor) == Vector2i(0, 12)
			and (_journal_contains("hits Goblin")
					or _journal_contains("misses Goblin")
					or _journal_contains("critical hit on Goblin")),
			"Bumping an adjacent foe should attack as before.")
	board.unregister(foe)
	foe.free()
	# Walking one tile still walks (no reach skipping).
	actions.begin_turn(actor)
	board.place(actor, Vector2i(0, 12))
	_expect(actions.bump(actor, Vector2i.RIGHT)
			and board.get_origin(actor) == Vector2i(1, 12),
			"Walking should still step one tile with a spear equipped.")
	_expect(actor.inventory.has(spear),
			"The spear should stay equipped through walking.")


func _test_gates(actions: EntityActions, actor: Entity, level: Level,
		entities_node: Node2D, main_hand: AnatomyData,
		spear_data: WeaponData) -> void:
	var board: Board = _board
	# Paralysis: free refusal.
	var paralyzed: Entity = _make_actor(
			entities_node, main_hand, main_hand, "Still")
	paralyzed.add_property(load(
			"res://resources/properties/paralysis.tres") as PropertyData)
	var spear_p: Item = _make_equipment_item(spear_data)
	paralyzed.inventory = [spear_p]
	paralyzed.equip(spear_p)
	_reset_area(Vector2i(0, 16))
	board.place(paralyzed, Vector2i(0, 16))
	var foe: Entity = _make_foe(entities_node, "Goblin")
	board.place(foe, Vector2i(2, 16))
	actions.begin_turn(paralyzed)
	_expect(not actions.strike_tile(paralyzed, Vector2i(2, 16))
			and not actions.has_acted()
			and foe.hit_points == foe.max_hit_points,
			"Paralysis should refuse a reach strike for free.")
	board.unregister(foe)
	foe.free()
	board.unregister(paralyzed)
	paralyzed.free()

	# Stun: the action is spent and lost, exactly once.
	var stunned: Entity = _make_actor(
			entities_node, main_hand, main_hand, "Dazed")
	stunned.add_property(load(
			"res://resources/properties/stunned.tres") as PropertyData)
	var spear_s: Item = _make_equipment_item(spear_data)
	stunned.inventory = [spear_s]
	stunned.equip(spear_s)
	board.place(stunned, Vector2i(0, 16))
	foe = _make_foe(entities_node, "Goblin")
	board.place(foe, Vector2i(2, 16))
	actions.stun_chance = 1.0
	actions.begin_turn(stunned)
	_expect(actions.strike_tile(stunned, Vector2i(2, 16))
			and actions.has_acted()
			and foe.hit_points == foe.max_hit_points,
			"Stun should spend (and lose) exactly one reach strike.")
	actions.stun_chance = 0.25
	board.unregister(foe)
	foe.free()
	board.unregister(stunned)
	stunned.free()

	# Fumble: the spear drops and the strike is voided, turn spent.
	var fumbler: Entity = _make_actor(
			entities_node, main_hand, main_hand, "Clumsy")
	fumbler.add_property(load(
			"res://resources/properties/fumbling.tres") as PropertyData)
	var spear_f: Item = _make_equipment_item(spear_data)
	fumbler.inventory = [spear_f]
	fumbler.equip(spear_f)
	board.place(fumbler, Vector2i(0, 16))
	foe = _make_foe(entities_node, "Goblin")
	board.place(foe, Vector2i(2, 16))
	actions.fumble_chance = 1.0
	actions.begin_turn(fumbler)
	_expect(actions.strike_tile(fumbler, Vector2i(2, 16))
			and actions.has_acted()
			and not fumbler.inventory.has(spear_f)
			and board.get_elements_at(Vector2i(0, 16)).has(spear_f)
			and foe.hit_points == foe.max_hit_points,
			"Fumble should drop the spear and void the reach strike.")
	actions.fumble_chance = 0.25
	board.unregister(foe)
	foe.free()
	board.unregister(fumbler)
	fumbler.free()


func _test_structure_strikes(universe: ReachTestUniverse,
		turn_manager: CountingTurnManager, actions: EntityActions,
		actor: Entity, level: Level, entities_node: Node2D,
		main_hand: AnatomyData, spear_data: WeaponData) -> void:
	var board: Board = _board
	var origin: Vector2i = Vector2i(0, 28)
	# Wire terrain drops for the destruction case below.
	if not level.items_node:
		var items_node: Node2D = Node2D.new()
		items_node.name = "Items"
		level.add_child(items_node)
		level.items_node = items_node
	if not board.terrain_destroyed.is_connected(
			level._on_board_terrain_destroyed):
		board.terrain_destroyed.connect(level._on_board_terrain_destroyed)

	# The spear strikes the authored brick wall at distances 1 and 2 in
	# every direction, in place, through the terrain damage path.
	for direction: Vector2i in Board.NEIGHBOURS:
		for distance: int in [1, 2]:
			_reset_area(origin)
			board.place(actor, origin)
			var target: Vector2i = origin + direction * distance
			board.set_terrain(target, _brick_data)
			# The authored spear can legitimately roll no damage
			# (untrained, 1d6-1), so strike until damage lands.
			var damaged: bool = false
			for _attempt: int in range(8):
				actions.begin_turn(actor)
				Journal.clear()
				actions.strike_tile(actor, target)
				if board.get_terrain_damage(target) > 0:
					damaged = true
					break
			_expect(damaged
					and actions.has_acted()
					and board.get_origin(actor) == origin
					and _journal_contains("hits " + _brick_data.name),
					("A reach strike should damage the brick wall in "
					+ "direction %s at distance %d.")
					% [direction, distance])

	# A structure between blocks the strike to the one beyond it.
	_reset_area(origin)
	board.place(actor, origin)
	board.set_terrain(Vector2i(1, 28), _brick_data)
	board.set_terrain(Vector2i(2, 28), _brick_data)
	actions.begin_turn(actor)
	_expect(not actions.strike_tile(actor, Vector2i(2, 28))
			and not actions.has_acted()
			and board.get_terrain_damage(Vector2i(1, 28)) == 0
			and board.get_terrain_damage(Vector2i(2, 28)) == 0,
			"A strike through a breakable structure should refuse.")

	# Diagonal corners still block: first step, then the second.
	_reset_area(origin)
	board.place(actor, origin)
	board.set_terrain(Vector2i(1, 28), _brick_data)
	actions.begin_turn(actor)
	_expect(not actions.strike_tile(actor, Vector2i(2, 30))
			and not actions.has_acted(),
			"A strike cutting the first diagonal corner should refuse "
			+ "against a structure target line.")
	_reset_area(origin)
	board.place(actor, origin)
	board.set_terrain(Vector2i(2, 29), _brick_data)
	actions.begin_turn(actor)
	_expect(not actions.strike_tile(actor, Vector2i(2, 30))
			and not actions.has_acted(),
			"A strike cutting the second diagonal corner should "
			+ "refuse against a structure target line.")

	# An unbreakable structure is never a strike target, adjacent or far.
	var solid_data: TerrainData = TerrainData.new()
	solid_data.is_structure = true
	solid_data.walkable = false
	solid_data.blocks_sight = true
	solid_data.breakable = false
	solid_data.tile_source_id = _wall_data.tile_source_id
	solid_data.tile_atlas_coords = _wall_data.tile_atlas_coords
	for solid_cell: Vector2i in [Vector2i(1, 28), Vector2i(2, 28)]:
		_reset_area(origin)
		board.place(actor, origin)
		board.set_terrain(solid_cell, solid_data)
		actions.begin_turn(actor)
		_expect(not actions.strike_tile(actor, solid_cell)
				and not actions.has_acted()
				and board.get_structure(solid_cell) == solid_data,
				("Striking the unbreakable structure at %s should "
				+ "refuse for free.") % solid_cell)

	# A living entity inside the wall is attacked first; the wall takes
	# nothing. The strict entity reach check stays strict by default.
	for wall_distance: int in [1, 2]:
		_reset_area(origin)
		board.place(actor, origin)
		var wall_cell: Vector2i = origin + Vector2i.RIGHT * wall_distance
		board.set_terrain(wall_cell, _brick_data)
		var inside_foe: Entity = _make_foe(entities_node, "Inside")
		board.place(inside_foe, wall_cell)
		if wall_distance == 2:
			_expect(not board.can_reach_attack(actor, inside_foe, 2),
					"The default entity reach check should stay "
					+ "strict against an entity inside a wall.")
		var foe_hp: int = inside_foe.hit_points
		var damaged_foe: bool = false
		for _attempt: int in range(12):
			actions.begin_turn(actor)
			actions.strike_tile(actor, wall_cell)
			if inside_foe.hit_points < foe_hp:
				damaged_foe = true
				break
		_expect(damaged_foe
				and board.get_terrain_damage(wall_cell) == 0,
				("Striking an occupied wall cell at distance %d should "
				+ "attack the entity inside, not the wall.")
				% wall_distance)
		board.unregister(inside_foe)
		inside_foe.free()

	_test_structure_weapon_choice(actions, entities_node, main_hand,
			spear_data)
	_test_structure_gates(actions, entities_node, main_hand, origin,
			spear_data)
	_test_structure_aim(universe, turn_manager, actions, actor, origin,
			entities_node, main_hand)

	# Repeated ranged strikes cross a damage stage, destroy the brick
	# wall and drop its authored bricks, ground revealed.
	_reset_area(origin)
	board.place(actor, origin)
	board.set_terrain(Vector2i(2, 28), _brick_data)
	var saw_stage: bool = false
	var strikes: int = 0
	while board.get_structure(Vector2i(2, 28)) != null and strikes < 60:
		actions.begin_turn(actor)
		actions.strike_tile(actor, Vector2i(2, 28))
		strikes += 1
		if (board.get_structure(Vector2i(2, 28)) != null
				and board.get_damage_stage(Vector2i(2, 28)) == 1):
			saw_stage = true
	var dropped: int = _clay_brick_quantity_at(Vector2i(2, 28))
	var drop_entry: LoadoutEntry = _brick_data.drops[0]
	_expect(saw_stage and strikes > 1
			and board.get_structure(Vector2i(2, 28)) == null
			and board.get_ground(Vector2i(2, 28)) == _floor_data
			and dropped >= drop_entry.min_quantity
			and dropped <= drop_entry.max_quantity,
			"Ranged strikes should stage, destroy and drop the "
			+ "authored brick wall.")


func _test_structure_weapon_choice(actions: EntityActions,
		entities_node: Node2D, main_hand: AnatomyData,
		spear_data: WeaponData) -> void:
	var board: Board = _board
	var origin: Vector2i = Vector2i(0, 28)
	var slash_data: DamageData = load(
			"res://resources/damages/slash.tres") as DamageData
	var pierce_data: DamageData = load(
			"res://resources/damages/pierce.tres") as DamageData
	_expect(slash_data != null and pierce_data != null,
			"Structure weapon-choice content should load.")
	if not slash_data or not pierce_data:
		return
	# Exact-damage synthetics on a material that doubles slash and
	# halves pierce, so the weapon used is legible from the damage:
	# the synthetic spear deals 1, the synthetic sword would deal 22.
	var synth_material: MaterialData = MaterialData.new()
	synth_material.damage_modifiers = {&"slash": -100, &"pierce": 50}
	var synth_terrain: TerrainData = TerrainData.new()
	synth_terrain.is_structure = true
	synth_terrain.walkable = false
	synth_terrain.blocks_sight = true
	synth_terrain.breakable = true
	synth_terrain.max_hp = 100
	synth_terrain.tile_source_id = _brick_data.tile_source_id
	synth_terrain.tile_atlas_coords = _brick_data.tile_atlas_coords
	synth_terrain.material = synth_material
	var synth_spear: WeaponData = WeaponData.new()
	synth_spear.reach = 2
	synth_spear.damage_dice = 1
	synth_spear.damage_sides = 1
	synth_spear.damage_bonus = 1
	synth_spear.damage_type = pierce_data
	var synth_sword: WeaponData = WeaponData.new()
	synth_sword.damage_dice = 1
	synth_sword.damage_sides = 1
	synth_sword.damage_bonus = 10
	synth_sword.damage_type = slash_data
	var offhand: AnatomyData = load(
			"res://resources/bodyparts/shared/offhand.tres") as AnatomyData
	_expect(offhand != null, "The offhand anatomy should load.")
	if not offhand:
		return

	# Spear in the primary hand, short sword in the offhand: the
	# distance-2 strike damages with the spear (1), not the sword (22).
	var mixed: Entity = _make_actor(entities_node, main_hand, offhand,
			"Mixed")
	_equip_direct(mixed, main_hand, synth_spear)
	_equip_direct(mixed, offhand, synth_sword)
	_reset_area(origin)
	board.place(mixed, origin)
	board.set_terrain(Vector2i(2, 28), synth_terrain)
	actions.begin_turn(mixed)
	_expect(mixed.get_melee_reach() == 2
			and actions.strike_tile(mixed, Vector2i(2, 28))
			and actions.has_acted()
			and board.get_terrain_damage(Vector2i(2, 28)) == 1,
			"A mixed loadout should damage at distance 2 with the "
			+ "reach weapon, never the shorter one.")
	board.unregister(mixed)
	mixed.free()

	# Short sword primary, spear in the offhand: break_terrain past
	# adjacent contact picks the covering spear, not the primary sword.
	var reversed_mixed: Entity = _make_actor(entities_node, main_hand,
			offhand, "Reversed")
	_equip_direct(reversed_mixed, main_hand, synth_sword)
	_equip_direct(reversed_mixed, offhand, synth_spear)
	_reset_area(origin)
	board.place(reversed_mixed, origin)
	board.set_terrain(Vector2i(2, 28), synth_terrain)
	actions.begin_turn(reversed_mixed)
	_expect(reversed_mixed.get_melee_reach() == 1
			and actions.break_terrain(reversed_mixed, Vector2i(2, 28))
			and actions.has_acted()
			and board.get_terrain_damage(Vector2i(2, 28)) == 1,
			"Beyond adjacent, terrain damage should come from the "
			+ "weapon whose reach covers the distance.")
	board.unregister(reversed_mixed)
	reversed_mixed.free()

	# A natural attacker (no weapon) never damages at distance 2, by
	# strike or break, but keeps its adjacent natural damage.
	var claw_attack: NaturalAttackData = NaturalAttackData.new()
	claw_attack.damage_dice = 1
	claw_attack.damage_sides = 1
	claw_attack.damage_bonus = 10
	claw_attack.damage_type = slash_data
	var natural: Entity = _make_actor(entities_node, main_hand, main_hand,
			"Claws")
	(natural.data as EntityData).race.natural_attacks = [claw_attack]
	_reset_area(origin)
	board.place(natural, origin)
	board.set_terrain(Vector2i(2, 28), synth_terrain)
	actions.begin_turn(natural)
	_expect(not actions.strike_tile(natural, Vector2i(2, 28))
			and not actions.has_acted()
			and board.get_terrain_damage(Vector2i(2, 28)) == 0,
			"A natural attack should never strike a structure at "
			+ "distance 2.")
	actions.begin_turn(natural)
	_expect(not actions.break_terrain(natural, Vector2i(2, 28))
			and not actions.has_acted()
			and board.get_terrain_damage(Vector2i(2, 28)) == 0,
			"Break past adjacent should refuse without a covering "
			+ "weapon.")
	_reset_area(origin)
	board.place(natural, origin)
	board.set_terrain(Vector2i(1, 28), synth_terrain)
	actions.begin_turn(natural)
	_expect(actions.strike_tile(natural, Vector2i(1, 28))
			and actions.has_acted()
			and board.get_terrain_damage(Vector2i(1, 28)) == 22,
			"An adjacent natural strike should keep dealing its "
			+ "natural damage.")
	board.unregister(natural)
	natural.free()


func _test_structure_gates(actions: EntityActions, entities_node: Node2D,
		main_hand: AnatomyData, origin: Vector2i,
		spear_data: WeaponData) -> void:
	var board: Board = _board
	# Paralysis refuses a structure strike for free.
	var paralyzed: Entity = _make_actor(entities_node, main_hand, main_hand,
			"Still")
	paralyzed.add_property(load(
			"res://resources/properties/paralysis.tres") as PropertyData)
	var spear_p: Item = _make_equipment_item(spear_data)
	paralyzed.inventory = [spear_p]
	paralyzed.equip(spear_p)
	_reset_area(origin)
	board.place(paralyzed, origin)
	board.set_terrain(Vector2i(2, 28), _brick_data)
	actions.begin_turn(paralyzed)
	_expect(not actions.strike_tile(paralyzed, Vector2i(2, 28))
			and not actions.has_acted()
			and board.get_terrain_damage(Vector2i(2, 28)) == 0,
			"Paralysis should refuse a structure strike for free.")
	board.unregister(paralyzed)
	paralyzed.free()

	# Stun spends (and loses) the structure strike exactly once.
	var stunned: Entity = _make_actor(entities_node, main_hand, main_hand,
			"Dazed")
	stunned.add_property(load(
			"res://resources/properties/stunned.tres") as PropertyData)
	var spear_s: Item = _make_equipment_item(spear_data)
	stunned.inventory = [spear_s]
	stunned.equip(spear_s)
	_reset_area(origin)
	board.place(stunned, origin)
	board.set_terrain(Vector2i(2, 28), _brick_data)
	actions.stun_chance = 1.0
	actions.begin_turn(stunned)
	_expect(actions.strike_tile(stunned, Vector2i(2, 28))
			and actions.has_acted()
			and board.get_terrain_damage(Vector2i(2, 28)) == 0,
			"Stun should spend (and lose) a structure strike.")
	actions.stun_chance = 0.25
	board.unregister(stunned)
	stunned.free()

	# Fumble drops the spear and voids the structure strike.
	var fumbler: Entity = _make_actor(entities_node, main_hand, main_hand,
			"Clumsy")
	fumbler.add_property(load(
			"res://resources/properties/fumbling.tres") as PropertyData)
	var spear_f: Item = _make_equipment_item(spear_data)
	fumbler.inventory = [spear_f]
	fumbler.equip(spear_f)
	_reset_area(origin)
	board.place(fumbler, origin)
	board.set_terrain(Vector2i(2, 28), _brick_data)
	actions.fumble_chance = 1.0
	actions.begin_turn(fumbler)
	_expect(actions.strike_tile(fumbler, Vector2i(2, 28))
			and actions.has_acted()
			and board.get_terrain_damage(Vector2i(2, 28)) == 0
			and not fumbler.inventory.has(spear_f)
			and board.get_elements_at(origin).has(spear_f),
			"Fumble should drop the spear and void the structure "
			+ "strike.")
	actions.fumble_chance = 0.25
	board.unregister(fumbler)
	fumbler.free()
	board.unregister(spear_f)


func _test_structure_aim(universe: ReachTestUniverse,
		turn_manager: CountingTurnManager, actions: EntityActions,
		actor: Entity, origin: Vector2i, entities_node: Node2D,
		main_hand: AnatomyData) -> void:
	var board: Board = _board
	var quiver: AnatomyData = load(
			"res://resources/bodyparts/shared/quiver.tres") as AnatomyData
	# A breakable wall at distance 2 is highlighted and clickable, the
	# direction key resolves to it, and firing damages it in place.
	_reset_area(origin)
	board.place(actor, origin)
	board.set_terrain(Vector2i(2, 28), _brick_data)
	_begin(universe, turn_manager, actions, actor)
	universe.aim_controller.start_reach()
	_expect(universe.aim_controller.is_active()
			and universe.aim_controller.get_valid_tiles().has(
					Vector2i(2, 28))
			and universe.aim_controller.get_valid_tiles().has(
					Vector2i(1, 28)),
			"Reach aim should highlight the breakable wall at "
			+ "distance 2.")
	var resolved: Array = universe.aim_controller.resolve_direction(
			Vector2i.RIGHT)
	_expect(not resolved.is_empty() and bool(resolved[0])
			and (resolved[1] as Vector2i) == Vector2i(2, 28),
			"The direction key should resolve to the breakable "
			+ "structure ending the line.")
	universe.aim_controller.fire_direction(Vector2i.RIGHT)
	_expect(_journal_contains("hits " + _brick_data.name)
			and board.get_origin(actor) == origin
			and not universe.aim_controller.is_active(),
			"Firing at the wall should strike it without moving.")

	# A breakable wall at distance 1 ends its line in aim too.
	_reset_area(origin)
	board.place(actor, origin)
	board.set_terrain(Vector2i(1, 28), _brick_data)
	_begin(universe, turn_manager, actions, actor)
	universe.aim_controller.start_reach()
	resolved = universe.aim_controller.resolve_direction(Vector2i.RIGHT)
	_expect(universe.aim_controller.get_valid_tiles().has(Vector2i(1, 28))
			and not universe.aim_controller.get_valid_tiles().has(
					Vector2i(2, 28))
			and not resolved.is_empty() and bool(resolved[0])
			and (resolved[1] as Vector2i) == Vector2i(1, 28),
			"A wall at distance 1 should be the aim line's end.")
	universe.aim_controller.cancel()

	# A visible hostile nearer than the wall keeps direction priority.
	_reset_area(origin)
	board.place(actor, origin)
	board.set_terrain(Vector2i(2, 28), _brick_data)
	var foe: Entity = _make_foe(entities_node, "Goblin")
	board.place(foe, Vector2i(1, 28))
	_begin(universe, turn_manager, actions, actor)
	universe.aim_controller.start_reach()
	resolved = universe.aim_controller.resolve_direction(Vector2i.RIGHT)
	_expect(not resolved.is_empty() and bool(resolved[0])
			and (resolved[1] as Vector2i) == Vector2i(1, 28),
			"A nearer visible hostile should keep direction "
			+ "priority over the structure behind it.")
	universe.aim_controller.cancel()
	board.unregister(foe)
	foe.free()

	# A non-hostile nearer does not: the structure is resolved instead.
	_reset_area(origin)
	board.place(actor, origin)
	board.set_terrain(Vector2i(2, 28), _brick_data)
	var friend: Entity = _make_actor(entities_node, main_hand, quiver,
			"Friend")
	friend.team = Helper.EntityTeam.FRIEND
	board.place(friend, Vector2i(1, 28))
	_begin(universe, turn_manager, actions, actor)
	universe.aim_controller.start_reach()
	resolved = universe.aim_controller.resolve_direction(Vector2i.RIGHT)
	_expect(not resolved.is_empty() and bool(resolved[0])
			and (resolved[1] as Vector2i) == Vector2i(2, 28),
			"A nearer non-hostile should not take priority over "
			+ "the structure.")
	universe.aim_controller.cancel()
	board.unregister(friend)
	friend.free()

	# A hostile behind the wall is not resolved through it.
	_reset_area(origin)
	board.place(actor, origin)
	board.set_terrain(Vector2i(1, 28), _brick_data)
	foe = _make_foe(entities_node, "Behind")
	board.place(foe, Vector2i(2, 28))
	_begin(universe, turn_manager, actions, actor)
	universe.aim_controller.start_reach()
	resolved = universe.aim_controller.resolve_direction(Vector2i.RIGHT)
	_expect(not resolved.is_empty() and bool(resolved[0])
			and (resolved[1] as Vector2i) == Vector2i(1, 28),
			"The structure should end the line before the hostile "
			+ "behind it.")
	universe.aim_controller.cancel()
	board.unregister(foe)
	foe.free()


func _equip_direct(entity: Entity, part: AnatomyData,
		item_data: WeaponData) -> Item:
	var item: Item = Item.new()
	item.data = item_data
	_equipment_items.append(item)
	var slot_items: Array = entity.equipment.get(part, [])
	slot_items.append(item)
	entity.equipment[part] = slot_items
	item.is_equipped = true
	return item


func _clay_brick_quantity_at(cell: Vector2i) -> int:
	var total: int = 0
	for element: Base in _board.get_elements_at(cell):
		if (element is Item
				and (element as Item).get_item_data() != null
				and (element as Item).get_item_data().id == &"clay_brick"):
			total += (element as Item).quantity
	return total


func _test_mouse_and_path(universe: ReachTestUniverse, hud: Hud,
		turn_manager: CountingTurnManager, actions: EntityActions,
		actor: Entity, level: Level, entities_node: Node2D,
		main_hand: AnatomyData, quiver: AnatomyData,
		bow_data: WeaponData, arrow_data: WeaponData) -> void:
	var board: Board = _board
	# Click-to-move at a foe 4 away stops at reach 2 and strikes there.
	_begin(universe, turn_manager, actions, actor)
	_reset_area(Vector2i(0, 20))
	board.place(actor, Vector2i(0, 20))
	var foe: Entity = _make_foe(entities_node, "Goblin")
	board.place(foe, Vector2i(4, 20))
	universe._start_path_move(Vector2i(4, 20))
	for _step: int in range(12):
		if not universe._path_move_active:
			break
		universe._process_path_move(1.0)
	_expect(not universe._path_move_active
			and board.get_origin(actor) == Vector2i(2, 20),
			"Click-to-move should stop in a striking position at reach.")
	board.unregister(foe)
	foe.free()

	# Mouse: left-clicking a visible hostile at distance 2 strikes at once.
	_begin(universe, turn_manager, actions, actor)
	_reset_area(Vector2i(0, 20))
	board.place(actor, Vector2i(0, 20))
	foe = _make_foe(entities_node, "Goblin")
	board.place(foe, Vector2i(2, 20))
	universe.cursor_tile = Vector2i(2, 20)
	var spent_before: int = turn_manager.spent_actions
	universe._unhandled_input(_mouse_event(MOUSE_BUTTON_LEFT, false))
	_expect(board.get_origin(actor) == Vector2i(0, 20)
			and turn_manager.spent_actions == spent_before + 1
			and not universe._path_move_active,
			"Clicking a hostile at reach should strike without walking.")
	board.unregister(foe)
	foe.free()

	# At distance 1 the current bump/path behaviour stays.
	_begin(universe, turn_manager, actions, actor)
	board.place(actor, Vector2i(0, 20))
	foe = _make_foe(entities_node, "Goblin")
	board.place(foe, Vector2i(1, 20))
	universe.cursor_tile = Vector2i(1, 20)
	universe._unhandled_input(_mouse_event(MOUSE_BUTTON_LEFT, false))
	_expect(universe._path_move_active
			and universe._path_move_kind == Universe.PathMoveKind.BUMP,
			"Clicking an adjacent hostile should keep the bump approach.")
	universe._cancel_path_move()
	board.unregister(foe)
	foe.free()

	# Non-hostile visible occupant: confirmation first (via strike_tile
	# through the universe handler), then attack on accept.
	_begin(universe, turn_manager, actions, actor)
	board.place(actor, Vector2i(0, 20))
	var villager: Entity = _make_actor(entities_node, main_hand, quiver, "Villager")
	villager.is_playable = false
	villager.team = Helper.EntityTeam.FRIEND
	villager.brain = BrainComponent.new()
	board.place(villager, Vector2i(2, 20))
	var confirmations_before: int = _attack_confirmations
	_expect(not actions.strike_tile(actor, Vector2i(2, 20))
			and _attack_confirmations == confirmations_before + 1
			and hud.has_confirmation()
			and universe._confirmation_kind
					== Universe.ConfirmationKind.ATTACK,
			"A visible non-hostile at reach should ask for confirmation.")
	spent_before = turn_manager.spent_actions
	universe._on_choice_activated(true)
	_expect(not hud.has_confirmation()
			and turn_manager.spent_actions == spent_before + 1,
			"Accepting the confirmation should strike and spend.")
	board.unregister(villager)
	villager.free()


func _test_panel_and_aim(universe: ReachTestUniverse, hud: Hud,
		turn_manager: CountingTurnManager, actions: EntityActions,
		actor: Entity, level: Level, entities_node: Node2D,
		main_hand: AnatomyData, quiver: AnatomyData,
		bow_data: WeaponData, arrow_data: WeaponData) -> void:
	var board: Board = _board
	# Panel: Strike row present at reach 2, absent at reach 1.
	_begin(universe, turn_manager, actions, actor)
	_reset_area(Vector2i(0, 24))
	board.place(actor, Vector2i(0, 24))
	universe._unhandled_input(_action_event(&"action_menu"))
	_expect(_find_row(hud, &"strike").get("meta") == &"strike",
			"The self panel should offer Strike with a reach weapon.")
	# Choosing Strike enters reach aim for free; overlays cover the lines.
	var spent_before: int = turn_manager.spent_actions
	universe._on_choice_activated(&"strike")
	_expect(universe.aim_controller.is_active()
			and universe.aim_controller.get_kind() == AimController.Kind.REACH
			and turn_manager.spent_actions == spent_before,
			"Choosing Strike should enter reach aim without spending.")
	_expect(universe.aim_controller.get_valid_tiles().size() == 16
			and _visible_reach_overlays(universe) == 16
			and universe.aim_controller._reach_overlays[0].overlay_color
					== AimController.REACH_OVERLAY_COLOR,
			"Reach aim should mark every line tile within reach.")
	# A breakable wall mid-line stays a valid target itself (to strike)
	# but ends its line, and corner-cuts the two diagonal lines.
	universe.aim_controller.cancel()
	_begin(universe, turn_manager, actions, actor)
	board.set_terrain(Vector2i(1, 24), _wall_data)
	universe.aim_controller.start_reach()
	_expect(universe.aim_controller.get_valid_tiles().has(Vector2i(1, 24))
			and not universe.aim_controller.get_valid_tiles().has(Vector2i(2, 24))
			and universe.aim_controller.get_valid_tiles().size() == 11,
			"A breakable wall should stay a reach target and end its "
			+ "line (and corner-cut the two diagonal lines).")
	universe.aim_controller.cancel()
	board.set_terrain(Vector2i(1, 24), _floor_data)

	# Direction resolution: nearest visible hostile, else farthest clear.
	_begin(universe, turn_manager, actions, actor)
	board.place(actor, Vector2i(0, 24))
	var middle_friend: Entity = _make_actor(
			entities_node, main_hand, quiver, "Friend")
	middle_friend.team = Helper.EntityTeam.FRIEND
	board.place(middle_friend, Vector2i(1, 24))
	var foe: Entity = _make_foe(entities_node, "Goblin")
	board.place(foe, Vector2i(2, 24))
	universe.aim_controller.start_reach()
	var resolved: Array = universe.aim_controller.resolve_direction(Vector2i.RIGHT)
	_expect(not resolved.is_empty() and bool(resolved[0])
			and (resolved[1] as Vector2i) == Vector2i(2, 24),
			"Direction should resolve to the nearest visible hostile.")
	var friend_hp: int = middle_friend.hit_points
	universe.aim_controller.fire_direction(Vector2i.RIGHT)
	_expect(board.get_origin(actor) == Vector2i(0, 24)
			and middle_friend.hit_points == friend_hp
			and not universe.aim_controller.is_active(),
			"Firing the direction should strike the hostile, not the "
			+ "creature between.")
	board.unregister(middle_friend)
	middle_friend.free()
	board.unregister(foe)
	foe.free()

	# No visible hostile: direction resolves to the farthest clear tile
	# and wastes the strike on empty air.
	_begin(universe, turn_manager, actions, actor)
	board.place(actor, Vector2i(0, 24))
	universe.aim_controller.start_reach()
	resolved = universe.aim_controller.resolve_direction(Vector2i.UP)
	_expect(not resolved.is_empty() and bool(resolved[0])
			and (resolved[1] as Vector2i) == Vector2i(0, 22),
			"Direction with no hostile should resolve to the farthest "
			+ "clear tile.")
	Journal.clear()
	universe.aim_controller.fire_direction(Vector2i.UP)
	_expect(_journal_contains("strikes at empty air")
			and board.get_origin(actor) == Vector2i(0, 24),
			"That strike should waste on empty air without moving.")
	# Right-click cancels reach aim for free.
	_begin(universe, turn_manager, actions, actor)
	board.place(actor, Vector2i(0, 24))
	universe.aim_controller.start_reach()
	var consumed: bool = universe.aim_controller.handle_input(
			_mouse_event(MOUSE_BUTTON_RIGHT, false))
	_expect(consumed and not universe.aim_controller.is_active()
			and board.get_origin(actor) == Vector2i(0, 24),
			"Right-click should cancel reach aim without spending.")

	# reach_attack key enters reach aim; toggle_ranged falls back to it.
	_begin(universe, turn_manager, actions, actor)
	universe._unhandled_input(_action_event(&"reach_attack"))
	_expect(universe.aim_controller.is_active()
			and universe.aim_controller.get_kind() == AimController.Kind.REACH,
			"The reach_attack key should enter reach aim.")
	universe.aim_controller.cancel()
	_begin(universe, turn_manager, actions, actor)
	universe.aim_controller.start_ranged()
	_expect(universe.aim_controller.is_active()
			and universe.aim_controller.get_kind() == AimController.Kind.REACH,
			"toggle_ranged should fall back to reach aim with only a spear.")
	universe.aim_controller.cancel()

	# With a bow loadout, toggle_ranged keeps priority over reach fallback.
	var bow_actor: Entity = _make_actor(
			entities_node, main_hand, quiver, "Archer")
	# The bow occupies both hands (requires_all_slots in its data).
	var offhand_part: AnatomyData = load(
			"res://resources/bodyparts/shared/offhand.tres") as AnatomyData
	(bow_actor.data as EntityData).race.body.anatomy.append(offhand_part)
	var bow: Item = _make_equipment_item(bow_data)
	var arrow: Item = _make_equipment_item(arrow_data)
	bow_actor.inventory = [bow, arrow]
	bow_actor.equip(bow)
	bow_actor.equip(arrow)
	# And a spear in the same hands does not change that priority.
	var spare_spear: Item = _make_equipment_item(
			load("res://resources/items/weapons/spear.tres") as WeaponData)
	bow_actor.inventory.append(spare_spear)
	board.place(bow_actor, Vector2i(4, 24))
	universe.current_player_entity = bow_actor
	_begin(universe, turn_manager, actions, bow_actor)
	universe.aim_controller.start_ranged()
	_expect(universe.aim_controller.is_active()
			and universe.aim_controller.get_kind() == AimController.Kind.RANGED,
			"A ranged loadout should keep aim priority over reach.")
	universe.aim_controller.cancel()
	universe.current_player_entity = actor
	board.unregister(bow_actor)
	bow_actor.free()


func _begin(universe: Universe, turn_manager: CountingTurnManager,
		actions: EntityActions, actor: Entity) -> void:
	turn_manager.state = TurnManager.State.PLAYER
	turn_manager.current_actor = actor
	actions.begin_turn(actor)


func _reset_area(center: Vector2i) -> void:
	for dx: int in range(-4, 5):
		for dy: int in range(-4, 5):
			_board.set_terrain(center + Vector2i(dx, dy), _floor_data)


func _journal_contains(fragment: String) -> bool:
	for entry: String in Journal.entries:
		if entry.contains(fragment):
			return true
	return false


func _find_row(hud: Hud, meta: StringName) -> Dictionary:
	for row_value: Variant in hud.action_panel.get_rows():
		var row: Dictionary = row_value as Dictionary
		if row.get("meta") == meta:
			return row
	return {}


func _rows_of(info: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	var sections: Array = info.get("sections", [])
	for section_value: Variant in sections:
		if section_value is Dictionary:
			var rows: Array = (section_value as Dictionary).get("rows", [])
			for row_value: Variant in rows:
				var row: Dictionary = row_value as Dictionary
				result[String(row.get("label", ""))] = String(row.get("value", ""))
	return result


func _visible_reach_overlays(universe: Universe) -> int:
	var count: int = 0
	for overlay: MouseTileOverlay in universe.aim_controller._reach_overlays:
		if overlay.visible:
			count += 1
	return count


func _mouse_event(button_index: int, double_click: bool) -> InputEventMouseButton:
	var event: InputEventMouseButton = InputEventMouseButton.new()
	event.button_index = button_index
	event.pressed = true
	event.double_click = double_click
	return event


func _action_event(action: StringName) -> InputEventAction:
	var event: InputEventAction = InputEventAction.new()
	event.action = action
	event.pressed = true
	return event


func _make_actor(parent_node: Node, main_hand: AnatomyData,
		quiver: AnatomyData, actor_name: String) -> Entity:
	var race: RaceData = RaceData.new()
	var body: BodyData = BodyData.new()
	body.anatomy = [main_hand, quiver]
	race.body = body
	var abilities: AbilityScores = AbilityScores.new()
	for code: StringName in AbilityScores.CODES:
		abilities.set_score(code, 10)
	abilities.set_score(&"DEX", 3)
	var entity_data: EntityData = EntityData.new()
	entity_data.race = race
	entity_data.base_abilities = abilities
	var entity: Entity = Entity.new()
	entity.data = entity_data
	entity.display_name = actor_name
	entity.is_playable = true
	entity.walkable = false
	entity.team = Helper.EntityTeam.FRIEND
	entity.max_hit_points = 50
	entity.hit_points = 50
	var polygon: Polygon2D = Polygon2D.new()
	polygon.polygon = PackedVector2Array([
		Vector2(-8, -8), Vector2(8, -8), Vector2(8, 8), Vector2(-8, 8),
	])
	entity.add_child(polygon)
	parent_node.add_child(entity)
	return entity


func _make_foe(parent_node: Node, actor_name: String) -> Entity:
	var foe: Entity = _make_actor(parent_node, _main_hand(), _quiver(), actor_name)
	foe.is_playable = false
	foe.team = Helper.EntityTeam.FOE
	return foe


func _main_hand() -> AnatomyData:
	return load("res://resources/bodyparts/shared/main_hand.tres") as AnatomyData


func _quiver() -> AnatomyData:
	return load("res://resources/bodyparts/shared/quiver.tres") as AnatomyData


func _make_equipment_item(item_data: ItemData) -> Item:
	var item: Item = Item.new()
	item.data = item_data
	_equipment_items.append(item)
	return item


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
