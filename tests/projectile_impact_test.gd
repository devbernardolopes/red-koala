extends Node

## Projectile impact timing (new-features-04 phase 3): shots commit at
## cast time (charges, facing, cast journal line, turn armed) but damage,
## hit journal lines, XP and volatiles land only when the projectile
## arrives. The turn manager holds the next actor until impacts settle;
## shots with no flight (other levels, self-targets) resolve immediately.
## A recovered projectile-only item (the same node) can be fired again:
## its first flight's settle connections must not block the second.
## Expectations derive from the authored wand/projectile resources and
## the synthetic wand's own dice, like the wand zap tests.

## The real set_active_player drives HUD updates this bare test universe
## has no HUD for; the turn loop only needs the assignment it skips.
class ImpactTestUniverse:
	extends Universe

	func set_active_player(_entity: Entity) -> void:
		pass

	func after_item_change() -> void:
		pass


var failures: PackedStringArray = []
var _main_hand: AnatomyData = null
var _offhand: AnatomyData = null
var _fire_element: ResistanceData = null
var _fire_projectile_scene: PackedScene = null
var _race_data: RaceData = null
var _caster_data: EntityData = null
var _level: Level = null
var _board: Board = null
var _actions: EntityActions = null
var _universe: Universe = null
var _turn_manager: TurnManager = null
var _created_items: Array[Item] = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_main_hand = load(
			"res://resources/bodyparts/shared/main_hand.tres") as AnatomyData
	_offhand = load(
			"res://resources/bodyparts/shared/offhand.tres") as AnatomyData
	_fire_element = load(
			"res://resources/resistances/fire.tres") as ResistanceData
	_fire_projectile_scene = load(
			"res://scenes/projectiles/fire_projectile.tscn") as PackedScene
	_expect(_main_hand != null and _offhand != null
			and _fire_element != null and _fire_projectile_scene != null,
			"Projectile impact test content should load.")
	if (_main_hand and _offhand and _fire_element
			and _fire_projectile_scene):
		_race_data = RaceData.new()
		_race_data.body = BodyData.new()
		_race_data.body.anatomy = [_main_hand, _offhand]
		_caster_data = EntityData.new()
		_caster_data.race = _race_data
		await _test_magic_impact_on_arrival()
		await _test_kill_awards_xp_at_impact()
		await _test_off_level_resolves_immediately()
		await _test_self_target_resolves_immediately()
		await _test_turn_manager_holds_next_actor()
		await _test_recovered_projectile_refires()

	for item: Item in _created_items:
		if is_instance_valid(item):
			item.free()
	if failures.is_empty():
		print("Projectile impact tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _test_magic_impact_on_arrival() -> void:
	_setup_world()
	var caster: Entity = _make_entity("Aria", _caster_data, Vector2i(0, 0))
	var target: Entity = _make_entity("Goblin", _caster_data, Vector2i(3, 0))
	target.max_hit_points = 50
	target.hit_points = 50
	var wand: Wand = _make_damage_wand(8, 3, 4, 4)
	_equip(caster, wand)
	_observe_from(caster)
	_begin_action(caster)
	Journal.clear()
	Dice.seed_rng(99)
	_expect(_actions.zap_wand(caster, wand, Vector2i.RIGHT),
			"A damage zap should succeed.")
	# Committed at cast time: charge spent, turn armed, cast line journaled.
	_expect(wand.get_charges() == 3 and _actions.has_acted(),
			"The zap should spend its charge and the turn at cast time.")
	_expect(Journal.entries.size() == 1
			and Journal.entries[0] == "Aria zapped the Test Wand.",
			"Only the cast line should journal before arrival.")
	# Impact half: nothing lands until the projectile arrives.
	_expect(target.hit_points == 50,
			"The target should be unhurt right after the cast.")
	_expect(_actions.has_pending_impacts(),
			"The flying projectile should register a pending impact.")
	_actions.flush_pending_impacts()
	_expect(not _actions.has_pending_impacts(),
			"Flushing should settle every pending impact.")
	var dealt: int = 50 - target.hit_points
	_expect(dealt >= 3 and dealt <= 12,
			"Fireball damage should be within the dice bounds, got %d."
			% dealt)
	_expect(Journal.entries.size() == 2
			and Journal.entries[1]
					== "Aria hit Goblin with the Test Wand for %d damage."
					% dealt,
			"The hit line should journal on arrival.")
	_teardown_world()


func _test_kill_awards_xp_at_impact() -> void:
	_setup_world()
	var victim_data: EntityData = EntityData.new()
	victim_data.race = _race_data
	victim_data.challenge_override = 5.0
	var expected_xp: int = Challenge.xp_for_challenge(5.0)
	_expect(expected_xp > 0, "CR 5 should pay a positive XP reward.")
	var caster: Entity = _make_entity("Aria", _caster_data, Vector2i(0, 10))
	var target: Entity = _make_entity("Goblin", victim_data, Vector2i(3, 10))
	target.max_hit_points = 50
	target.hit_points = 2
	var wand: Wand = _make_damage_wand(8, 2, 6, 4)
	_equip(caster, wand)
	_observe_from(caster)
	_begin_action(caster)
	Journal.clear()
	_expect(_actions.zap_wand(caster, wand, Vector2i.RIGHT),
			"A killing damage zap should succeed.")
	_expect(not target.is_dead and target.hit_points == 2,
			"The victim should still live right after the cast.")
	_expect(caster.xp == 0
			and not Journal.entries.has("Aria slays Goblin.")
			and not _actions.last_attack_killed,
			"No kill, XP or last_attack_killed before arrival.")
	_actions.flush_pending_impacts()
	_expect(target.is_dead, "The victim should die on arrival.")
	_expect(caster.xp == expected_xp,
			"The kill XP should be awarded at impact.")
	_expect(not _actions.last_attack_killed,
			"A deferred impact should leave last_attack_killed false.")
	_expect(Journal.entries.size() == 4
			and Journal.entries[2] == "Aria slays Goblin."
			and Journal.entries[3] == "Aria gains %d XP." % expected_xp,
			"Hit, slain and XP should journal on arrival, in order.")
	_teardown_world()


func _test_off_level_resolves_immediately() -> void:
	_setup_world()
	var hero: Entity = _make_entity("Aria", _caster_data, Vector2i(0, 20))
	_observe_from(hero)
	var other_level: Level = Level.new()
	add_child(other_level)
	var other_board: Board = Board.new()
	other_board.name = "Board"
	other_level.add_child(other_board)
	var other_entities: Node2D = Node2D.new()
	other_entities.name = "Entities"
	other_level.add_child(other_entities)
	other_level.ensure_references()
	var outsider: Entity = _make_entity_on(
			"Outsider", _caster_data, other_level, other_board, Vector2i(0, 0))
	var target: Entity = _make_entity_on(
			"Goblin", _caster_data, other_level, other_board, Vector2i(3, 0))
	target.max_hit_points = 50
	target.hit_points = 50
	var wand: Wand = _make_damage_wand(8, 3, 4, 4)
	_equip(outsider, wand)
	_begin_action(outsider)
	# Journal lines filter to the speaker's level; listen from the
	# outsider's own level so the immediate hit line is observable.
	Journal.speaker = outsider
	Journal.clear()
	Dice.seed_rng(99)
	_expect(_actions.zap_wand(outsider, wand, Vector2i.RIGHT),
			"An off-level damage zap should succeed.")
	_expect(not _actions.has_pending_impacts(),
			"An off-level shot should register no pending impact.")
	var dealt: int = 50 - target.hit_points
	_expect(dealt >= 3 and dealt <= 12,
			"An off-level zap should land immediately, got %d." % dealt)
	_expect(Journal.entries.size() == 2,
			"An off-level zap should journal cast and hit at once.")
	other_level.free()
	_teardown_world()


func _test_self_target_resolves_immediately() -> void:
	_setup_world()
	var caster: Entity = _make_entity("Aria", _caster_data, Vector2i(0, 30))
	caster.max_hit_points = 50
	caster.hit_points = 50
	var wand: Wand = _make_damage_wand(8, 3, 4, 4)
	_equip(caster, wand)
	_observe_from(caster)
	_begin_action(caster)
	Journal.clear()
	_expect(_actions.zap_wand(caster, wand, Vector2i.ZERO),
			"A self damage zap should succeed.")
	_expect(not _actions.has_pending_impacts(),
			"A self zap should register no pending impact.")
	var dealt: int = 50 - caster.hit_points
	_expect(dealt >= 3 and dealt <= 12,
			"A self zap should land immediately, got %d." % dealt)
	_teardown_world()


func _test_turn_manager_holds_next_actor() -> void:
	_setup_world()
	var hero: Entity = _make_entity("Aria", _caster_data, Vector2i(0, 40))
	hero.is_playable = true
	hero.max_hit_points = 50
	hero.hit_points = 50
	var enemy: Entity = _make_entity("Goblin", _caster_data, Vector2i(3, 40))
	enemy.max_hit_points = 50
	enemy.hit_points = 50
	hero.total_speed = 20.0
	enemy.total_speed = 10.0
	var wand: Wand = _make_damage_wand(8, 3, 4, 4)
	_equip(hero, wand)
	_observe_from(hero)
	_universe.levels[&"impact_test"] = _level
	_turn_manager.instant = true
	Journal.clear()
	_turn_manager.start()
	_expect(_turn_manager.state == TurnManager.State.PLAYER
			and _turn_manager.current_actor == hero,
			"The loop should stop at the hero's playable turn.")
	var enemy_energy: int = enemy.energy
	_expect(_actions.zap_wand(hero, wand, Vector2i.RIGHT),
			"The hero's zap should succeed on the playable turn.")
	_turn_manager.on_player_action()
	_expect(_actions.has_pending_impacts(),
			"The hero's shot should still be in flight after resolving.")
	_expect(enemy.hit_points == 50 and enemy.energy == enemy_energy
			and _turn_manager.current_actor != enemy
			and not _turn_manager.is_player_turn(),
			"The next actor should not start until the impact lands.")
	_actions.flush_pending_impacts()
	_expect(enemy.hit_points < 50,
			"The impact should land when the flight settles.")
	_expect(enemy.energy < enemy_energy,
			"The enemy should take its turn only after the impact.")
	_expect(_turn_manager.state == TurnManager.State.PLAYER
			and _turn_manager.current_actor == hero,
			"The loop should resume and stop at the hero again.")
	_teardown_world()


## A projectile-only weapon fired from the quiver, recovered where it
## landed (auto-take + auto-equip move the same node through the board,
## the inventory and the entity's polygon), and fired again: both flights
## play for real here (no flush), so the second flight only settles if the
## first flight's settle connections were disconnected on arrival.
func _test_recovered_projectile_refires() -> void:
	_setup_world()
	var quiver: AnatomyData = load(
			"res://resources/bodyparts/shared/quiver.tres") as AnatomyData
	var brick_scene: PackedScene = load(
			"res://scenes/items/weapons/clay_brick.tscn") as PackedScene
	_expect(quiver != null and brick_scene != null,
			"Quiver and clay brick scene should load.")
	if not quiver or not brick_scene:
		_teardown_world()
		return
	var brick_race: RaceData = RaceData.new()
	brick_race.body = BodyData.new()
	brick_race.body.anatomy = [_main_hand, _offhand, quiver]
	# The shared hand placeholders cannot take items (the authored races
	# use flesh hands); this slot is in no item's equipped_on list, so
	# equip choices stay unchanged while auto-take can schedule.
	var take_slot: AnatomyData = AnatomyData.new()
	take_slot.id = &"test_take_slot"
	take_slot.can_take_items = true
	brick_race.body.anatomy.append(take_slot)
	var brick_entity_data: EntityData = EntityData.new()
	brick_entity_data.race = brick_race
	var hero: Entity = _make_entity("Aria", brick_entity_data, Vector2i(0, 40))
	hero.is_playable = true
	var enemy: Entity = _make_entity("Goblin", _caster_data, Vector2i(0, 50))
	hero.total_speed = 20.0
	enemy.total_speed = 10.0
	var brick: Item = brick_scene.instantiate() as Item
	hero.inventory.append(brick)
	_expect(hero.equip(brick) == Entity.EquipResult.EQUIPPED,
			"Precondition: the brick should equip into the quiver.")
	_expect(Ranged.can_use(hero),
			"Precondition: the quivered brick should be fireable.")
	_observe_from(hero)
	_universe.levels[&"impact_test"] = _level
	_turn_manager.instant = true
	Journal.clear()
	_turn_manager.start()
	_expect(_turn_manager.state == TurnManager.State.PLAYER
			and _turn_manager.current_actor == hero,
			"The loop should stop at the hero's playable turn.")
	_expect(_actions.fire_ranged(hero, Vector2i.RIGHT),
			"The first brick shot should succeed.")
	_turn_manager.on_player_action()
	_expect(_actions.has_pending_impacts(),
			"The first brick flight should be pending.")
	await _wait_for_impacts_settled()
	_expect(not _actions.has_pending_impacts(),
			"The first brick flight should settle on arrival.")
	_expect(_turn_manager.state == TurnManager.State.PLAYER
			and _turn_manager.current_actor == hero,
			"The turn loop should resume after the first flight.")
	# Recover the landed brick through the real auto-slot path: walk onto
	# its tile, then run the queued take and equip phases.
	var landing_tile: Vector2i = _board.get_origin(brick)
	# The bare test universe has no HUD ground panel for moves to refresh;
	# detach it while walking (scheduling depends only on the board).
	var detached_universe = _actions.universe
	_actions.universe = null
	var walk_steps: int = 0
	while _board.get_origin(hero) != landing_tile and walk_steps < 100:
		_begin_action(hero)
		if not _actions.move(hero, Vector2i.RIGHT):
			break
		_actions.end_turn()
		walk_steps += 1
	_actions.universe = detached_universe
	_expect(_board.get_origin(hero) == landing_tile,
			"The hero should walk to the brick's landing tile %s, got %s."
			% [landing_tile, _board.get_origin(hero)])
	_expect(hero.pending_auto_slot_actions.size() == 1,
			"Walking onto the brick should queue its auto-take.")
	_begin_action(hero)
	_expect(_actions.perform_pending_auto_slot_action(hero),
			"The queued auto-take should run.")
	_actions.end_turn()
	_begin_action(hero)
	_expect(_actions.perform_pending_auto_slot_action(hero),
			"The queued auto-equip should run.")
	_actions.end_turn()
	_expect(brick.is_equipped
			and hero.get_equipped_items_in_slot(quiver).has(brick),
			"The recovered brick should be equipped in the quiver again.")
	_expect(Ranged.can_use(hero),
			"The recovered brick should be fireable again.")
	_begin_action(hero)
	_expect(_actions.fire_ranged(hero, Vector2i.RIGHT),
			"The recovered brick should fire a second time.")
	_turn_manager.on_player_action()
	_expect(_actions.has_pending_impacts(),
			"The second brick flight should be pending.")
	await _wait_for_impacts_settled()
	_expect(not _actions.has_pending_impacts(),
			"The second brick flight should settle on arrival instead of "
			+ "stranding the turn loop.")
	_expect(_turn_manager.state == TurnManager.State.PLAYER
			and _turn_manager.current_actor == hero,
			"The turn loop should resume after the second flight.")
	_teardown_world()


func _wait_for_impacts_settled() -> void:
	var deadline: int = Time.get_ticks_msec() + 3000
	while (_actions.has_pending_impacts()
			and Time.get_ticks_msec() < deadline):
		await get_tree().process_frame


func _setup_world() -> void:
	_level = Level.new()
	_board = Board.new()
	_board.name = "Board"
	_level.add_child(_board)
	var entities_node: Node2D = Node2D.new()
	entities_node.name = "Entities"
	_level.add_child(entities_node)
	add_child(_level)
	_level.ensure_references()
	_actions = EntityActions.new()
	add_child(_actions)
	_actions.board = _board
	_turn_manager = TurnManager.new()
	_turn_manager.perception = Perception.new(_board)
	_actions.perception = _turn_manager.perception
	_universe = ImpactTestUniverse.new()
	_universe.turn_manager = _turn_manager
	_universe.active_level = _level
	_turn_manager.universe = _universe
	_turn_manager.actions = _actions
	_actions.universe = _universe


func _teardown_world() -> void:
	Journal.speaker = null
	Journal.clear()
	if is_instance_valid(_actions):
		_actions.free()
	_actions = null
	if is_instance_valid(_universe):
		_universe.free()
	_universe = null
	if is_instance_valid(_turn_manager):
		_turn_manager.free()
	_turn_manager = null
	if is_instance_valid(_level):
		_level.free()
	_level = null
	_board = null


func _observe_from(observer: Entity) -> void:
	_universe.party = [observer]
	_universe.current_player_entity = observer


func _make_entity(entity_display_name: String, entity_data: EntityData,
		origin: Vector2i) -> Entity:
	return _make_entity_on(entity_display_name, entity_data, _level, _board,
			origin)


func _make_entity_on(entity_display_name: String, entity_data: EntityData,
		level: Level, board: Board, origin: Vector2i) -> Entity:
	var entity: Entity = Entity.new()
	entity.data = entity_data
	entity.display_name = entity_display_name
	entity.max_hit_points = 50
	entity.hit_points = 50
	var parent: Node = level.get_node_or_null("Entities")
	if parent == null:
		level.add_child(entity)
	else:
		parent.add_child(entity)
	board.place(entity, origin)
	return entity


func _make_damage_wand(range_value: int, dice_count: int, sides_count: int,
		initial_charges: int) -> Wand:
	var effect: MysticEffectData = MysticEffectData.new()
	effect.kind = MagicEffectData.Kind.DAMAGE
	effect.target_kind = Helper.SpellTarget.DIRECTION
	effect.min_range = range_value
	effect.max_range = range_value
	effect.dice = dice_count
	effect.sides = sides_count
	effect.damage_type = DamageData.new()
	effect.damage_element = _fire_element
	var wand_data: WandData = WandData.new()
	wand_data.name = "Test Wand"
	wand_data.max_charges = 10
	wand_data.effects = [effect]
	wand_data.projectile_scene = _fire_projectile_scene
	var wand: Wand = Wand.new()
	wand.data = wand_data
	wand.charges = initial_charges
	_created_items.append(wand)
	return wand


func _equip(entity: Entity, item: Item) -> void:
	var slot_items: Array = entity.equipment.get(_main_hand, [])
	slot_items.append(item)
	entity.equipment[_main_hand] = slot_items
	item.is_equipped = true


func _begin_action(actor: Entity) -> void:
	_actions.begin_turn(actor)
	_actions.board = _board


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)
