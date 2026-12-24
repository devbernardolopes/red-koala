extends Node

## Area aiming, preview and content (phase 7b): AREA spells/wands aim by
## centre with a live blast preview that equals Board.area_cells, keyboard
## direction commits trace to their centres, cast_spell_at/zap_wand_at
## refuse out-of-range/no-LOS centres for free and resolve through the
## phase 7a blast (deferred to projectile arrival), and explosive arrows
## detonate on impact after their normal attack roll. Fireball, Ice Storm
## and the Wand of Fireball are authored AREA effects; both explosive
## arrows carry authored blasts (square and circle). Expectations derive
## from the authored resources.

class AreaEffectsTestUniverse:
	extends Universe

	var cursor_tile: Vector2i = Vector2i(999, 999)

	func _ready() -> void:
		# The test wires every member by hand (see blast_core test).
		pass

	func _world_tile_at_cursor() -> Vector2i:
		return cursor_tile


class AreaEffectsTestTurnManager:
	extends TurnManager

	var test_board: Board = null
	var spent_actions: int = 0

	func on_player_action() -> void:
		if state == State.PLAYER and actions and actions.has_acted():
			spent_actions += 1
		actions.begin_turn(current_actor)
		actions.board = test_board


const _CODE_DEX: StringName = &"DEX"
const _CODE_INT: StringName = &"INT"

var failures: PackedStringArray = []
var _universe: AreaEffectsTestUniverse = null
var _level: Level = null
var _board: Board = null
var _hud: Hud = null
var _turn_manager: AreaEffectsTestTurnManager = null
var _actions: EntityActions = null
var _decals_node: Node2D = null
var _floor_data: TerrainData = null
var _wall_data: TerrainData = null
var _tree_data: TerrainData = null
var _main_hand: AnatomyData = null
var _offhand: AnatomyData = null
var _quiver: AnatomyData = null
var _eyes: AnatomyData = null
var _fireball: SpellData = null
var _ice_storm: SpellData = null
var _wand_data: WandData = null
var _caster: Entity = null
var _wandler: Entity = null
var _wand: Wand = null
var _archer: Entity = null
var _thrower: Entity = null
var _victim: Entity = null
var _neighbour: Entity = null
var _far_victim: Entity = null


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	await _test_area_effects()
	if failures.is_empty():
		print("Area effects tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _load_terrain(filename: String) -> TerrainData:
	return load("res://resources/terrain/" + filename) as TerrainData


func _test_area_effects() -> void:
	var hud_scene: PackedScene = load("res://scenes/hud/hud.tscn") as PackedScene
	_main_hand = load(
			"res://resources/bodyparts/shared/main_hand.tres") as AnatomyData
	_offhand = load(
			"res://resources/bodyparts/shared/offhand.tres") as AnatomyData
	_quiver = load(
			"res://resources/bodyparts/shared/quiver.tres") as AnatomyData
	_eyes = load("res://resources/bodyparts/flesh/eyes.tres") as AnatomyData
	var mouth: AnatomyData = load(
			"res://resources/bodyparts/flesh/mouth.tres") as AnatomyData
	_floor_data = _load_terrain("dungeon_floor.tres")
	_wall_data = _load_terrain("wall.tres")
	_tree_data = _load_terrain("tree.tres")
	_fireball = load(
			"res://resources/spells/evocation/fireball.tres") as SpellData
	_ice_storm = load(
			"res://resources/spells/evocation/ice_storm.tres") as SpellData
	_wand_data = load(
			"res://resources/items/wands/wand_of_fireball.tres") as WandData
	var bow_scene: PackedScene = load(
			"res://scenes/items/weapons/bow.tscn") as PackedScene
	var explosive_scene: PackedScene = load(
			"res://scenes/items/weapons/explosive_arrow.tscn") as PackedScene
	var regular_arrow_scene: PackedScene = load(
			"res://scenes/items/weapons/arrow.tscn") as PackedScene
	_expect(hud_scene != null and _main_hand != null and _offhand != null
			and _quiver != null and _eyes != null and mouth != null
			and _floor_data != null
			and _wall_data != null and _tree_data != null
			and _fireball != null and _ice_storm != null
			and _wand_data != null and bow_scene != null
			and explosive_scene != null and regular_arrow_scene != null,
			"Area effects test content should load.")
	if not (hud_scene and _main_hand and _offhand and _quiver and _eyes
			and mouth and _floor_data and _wall_data and _tree_data and _fireball
			and _ice_storm and _wand_data and bow_scene and explosive_scene
			and regular_arrow_scene):
		return

	_test_content()

	_caster = _make_actor("Caster", [_main_hand, _eyes, mouth], Vector2i(0, 0),
			{_CODE_INT: 16})
	_caster.known_spells.append(_fireball)
	_wandler = _make_actor("Wandler", [_main_hand], Vector2i(0, 10), {})
	_wand = Wand.new()
	_wand.data = _wand_data
	_wand.charges = 10
	_equip(_wandler, _main_hand, _wand)
	_archer = _make_actor("Archer", [_main_hand, _quiver], Vector2i(0, 20), {})
	var bow_item: Item = bow_scene.instantiate() as Item
	var explosive_arrows: Item = explosive_scene.instantiate() as Item
	explosive_arrows.quantity = 30
	_archer.inventory = [explosive_arrows]
	_equip(_archer, _main_hand, bow_item)
	_equip(_archer, _quiver, explosive_arrows)
	var throw_part: AnatomyData = AnatomyData.new()
	throw_part.id = &"test_throw_part"
	throw_part.can_throw_items = true
	_thrower = _make_actor("Thrower", [_main_hand, throw_part],
			Vector2i(0, 26), {})
	_victim = _make_actor("Victim", [_main_hand], Vector2i(5, 0), {})
	_victim.team = Helper.EntityTeam.FOE
	_neighbour = _make_actor("Neighbour", [_main_hand], Vector2i(7, 0), {})
	_neighbour.team = Helper.EntityTeam.FOE
	_far_victim = _make_actor("FarVictim", [_main_hand], Vector2i(8, 0), {})
	_far_victim.team = Helper.EntityTeam.FOE

	_universe = AreaEffectsTestUniverse.new()
	_hud = hud_scene.instantiate() as Hud
	_hud.name = "Hud"
	_universe.add_child(_hud)
	var canvas_modulate: CanvasModulate = CanvasModulate.new()
	canvas_modulate.name = "CanvasModulate"
	_universe.add_child(canvas_modulate)
	var filters: CanvasLayer = CanvasLayer.new()
	filters.name = "Filters"
	_universe.add_child(filters)
	_turn_manager = AreaEffectsTestTurnManager.new()
	_turn_manager.name = "TurnManager"
	_universe.add_child(_turn_manager)

	_level = Level.new()
	_universe.add_child(_level)
	_board = Board.new()
	_board.name = "Board"
	_level.add_child(_board)
	_level.board = _board
	var items_node: Node2D = Node2D.new()
	items_node.name = "Items"
	_level.add_child(items_node)
	_decals_node = Node2D.new()
	_decals_node.name = "Decals"
	_level.add_child(_decals_node)
	var entities_node: Node2D = Node2D.new()
	entities_node.name = "Entities"
	_level.add_child(entities_node)
	for actor: Entity in _all_actors():
		entities_node.add_child(actor)

	_actions = EntityActions.new()
	_turn_manager.add_child(_actions)
	_actions.board = _board
	_actions.perception = Perception.new(_board)
	_actions.stun_chance = 0.0
	_actions.confusion_chance = 0.0
	_actions.fumble_chance = 0.0
	_turn_manager.actions = _actions
	_turn_manager.perception = _actions.perception
	_turn_manager.test_board = _board

	add_child(_universe)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame

	_level.board = _board
	_level.ensure_references()
	_universe.hud = _hud
	_universe.turn_manager = _turn_manager
	_universe.active_level = _level
	_universe.party = [_caster]
	_universe.current_player_entity = _caster
	_universe.held_move = HeldMove.new()
	Journal.speaker = _caster
	for actor: Entity in _all_actors():
		actor.level = 1
		actor.max_hit_points = 50
		actor.hit_points = 50
	_caster.max_mana_points = 50
	_caster.mana_points = 50

	for row: int in [0, 1, 2, 10, 11, 20, 21, 22, 23, 24, 25, 26, 28, 29]:
		for x: int in range(0, 29):
			_board.set_terrain(Vector2i(x, row), _floor_data)
	for actor: Entity in _all_actors():
		_board.place(actor, _actor_start(actor))

	_test_wand_aim_entry()
	_test_spell_aim_session()
	_test_keyboard_resolver()
	_test_interact_self_centre()
	_test_cast_refusals()
	_test_cast_and_wand_success()
	_test_deferred_and_caster_death()
	_test_explosive_primary()
	_test_explosive_wall()
	_test_explosive_landing()
	_test_explosive_thrown()
	_test_regular_arrow_no_blast(regular_arrow_scene)

	Input.action_release(&"right")
	Journal.speaker = null
	_universe.free()


func _all_actors() -> Array[Entity]:
	return [_caster, _wandler, _archer, _thrower, _victim, _neighbour,
			_far_victim]


func _actor_start(actor: Entity) -> Vector2i:
	if actor == _wandler:
		return Vector2i(0, 10)
	if actor == _archer:
		return Vector2i(0, 20)
	if actor == _thrower:
		return Vector2i(0, 26)
	if actor == _victim:
		return Vector2i(5, 0)
	if actor == _neighbour:
		return Vector2i(7, 0)
	if actor == _far_victim:
		return Vector2i(8, 0)
	return Vector2i(0, 0)


func _begin(actor: Entity) -> void:
	_turn_manager.state = TurnManager.State.PLAYER
	_turn_manager.current_actor = actor
	_turn_manager.spent_actions = 0
	_actions.begin_turn(actor)
	_actions.board = _board
	Journal.clear()


func _make_actor(actor_name: String, anatomy: Array[AnatomyData],
		origin: Vector2i, scores: Dictionary = {}) -> Entity:
	var race: RaceData = RaceData.new()
	var body: BodyData = BodyData.new()
	body.anatomy = anatomy
	race.body = body
	var abilities: AbilityScores = AbilityScores.new()
	for code: StringName in AbilityScores.CODES:
		abilities.set_score(code, int(scores.get(code, 10)))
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
	entity.position = Board.tile_to_world(origin)
	var polygon: Polygon2D = Polygon2D.new()
	polygon.polygon = PackedVector2Array([
		Vector2(-8, -8), Vector2(8, -8), Vector2(8, 8), Vector2(-8, 8),
	])
	entity.add_child(polygon)
	return entity


func _equip(entity: Entity, part: AnatomyData, item: Item) -> void:
	var slot_items: Array = entity.equipment.get(part, [])
	slot_items.append(item)
	entity.equipment[part] = slot_items
	item.is_equipped = true


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)


func _reset_victim(actor: Entity, cell: Vector2i) -> void:
	actor.hit_points = 50
	_board.place(actor, cell)


func _refill_caster() -> void:
	_caster.mana_points = 50


func _test_content() -> void:
	for spell: SpellData in [_fireball, _ice_storm]:
		_expect(AbilityScores.CODES.has(spell.casting_ability),
				"Spell %s should author a valid casting ability."
				% spell.id)
		_expect(not spell.effects.is_empty(),
				"Spell %s should have authored effects." % spell.id)
		for effect_value: Variant in spell.effects:
			var effect: MagicEffectData = effect_value as MagicEffectData
			_expect(effect.target_kind == Helper.SpellTarget.AREA
					and effect.area_radius > 0 and effect.max_range > 0,
					"Every %s tier should be AREA with radius and range."
					% spell.id)
	var shapes_seen: Array[int] = []
	for effect_value: Variant in _wand_data.effects:
		var wand_effect: MysticEffectData = effect_value as MysticEffectData
		_expect(wand_effect.target_kind == Helper.SpellTarget.AREA
				and wand_effect.area_radius > 0
				and wand_effect.save_dc_base > 0,
				"Every wand tier should be AREA with radius and a DC base.")
	var explosive_data: WeaponData = load(
			"res://resources/items/weapons/explosive_arrow.tres") as WeaponData
	var mega_data: WeaponData = load(
			"res://resources/items/weapons/mega_explosive_arrow.tres") as WeaponData
	_expect(explosive_data != null and mega_data != null
			and explosive_data.explosion_radius > 0
			and mega_data.explosion_radius > 0,
			"Both explosive arrows should author blast radii.")
	if explosive_data and mega_data:
		shapes_seen = [explosive_data.explosion_shape,
				mega_data.explosion_shape]
		_expect(shapes_seen.has(0) and shapes_seen.has(1),
				"The authored blasts should cover both shapes.")
		_expect(explosive_data.explosion_damage_element != null
				and explosive_data.explosion_damage_element.id == &"fire"
				and mega_data.explosion_damage_element != null
				and mega_data.explosion_damage_element.id == &"fire",
				"Both explosive arrows should detonate as fire.")


func _test_wand_aim_entry() -> void:
	_board.place(_wandler, Vector2i(0, 10))
	_universe.current_player_entity = _wandler
	_begin(_wandler)
	var aim: AimController = _universe.aim_controller
	aim.start_ranged()
	_expect(aim.is_active() and aim.get_kind() == AimController.Kind.MAGIC_AREA,
			"A charged area wand should enter MAGIC_AREA aim.")
	aim.cancel()
	_universe.current_player_entity = _caster


func _test_spell_aim_session() -> void:
	_board.place(_caster, Vector2i(0, 0))
	_board.set_terrain(Vector2i(3, 0), _wall_data)
	var effect: SpellSkillLevel = Spells.get_effect(_fireball, _caster)
	_refill_caster()
	_begin(_caster)
	var aim: AimController = _universe.aim_controller
	aim.start_spell(_fireball)
	_expect(aim.is_active() and aim.get_kind() == AimController.Kind.MAGIC_AREA,
			"An area spell should enter MAGIC_AREA aim.")
	var max_range: int = effect.max_range
	_expect(aim._valid_tiles.has(Vector2i(0, 0)),
			"The caster's own tile should be a valid centre.")
	_expect(aim._valid_tiles.has(Vector2i(0, max_range))
			and not aim._valid_tiles.has(Vector2i(0, max_range + 1)),
			"Valid centres should run to the authored max range only.")
	_expect(aim._valid_tiles.has(Vector2i(3, 0)),
			"A wall-face tile should be a valid centre.")
	_expect(not aim._valid_tiles.has(Vector2i(4, 0)),
			"A centre behind the wall (no LOS) should not be valid.")
	# Preview over a hovered valid centre equals Board.area_cells exactly.
	var centre: Vector2i = Vector2i(2, 0)
	_universe.cursor_tile = centre
	aim._update_overlays()
	var expected_cells: Array[Vector2i] = _board.area_cells(
			centre, effect.area_radius, effect.area_shape)
	var visible_count: int = 0
	for overlay: MouseTileOverlay in aim._area_overlays:
		if overlay.visible:
			visible_count += 1
	_expect(visible_count == expected_cells.size(),
			"The preview should show exactly the blast cells.")
	if not aim._area_overlays.is_empty():
		var centre_overlay: MouseTileOverlay = aim._area_overlays[0]
		var expected_position: Vector2 = aim.to_local(
				_level.to_global(Board.tile_to_world(centre)))
		_expect(centre_overlay.visible
				and centre_overlay.position == expected_position
				and centre_overlay.overlay_color
				== AimController.AREA_CENTRE_OVERLAY_COLOR,
				"The preview's first overlay should mark the centre.")
	aim.cancel()
	_board.set_terrain(Vector2i(3, 0), _floor_data)


func _test_keyboard_resolver() -> void:
	var aim: AimController = _universe.aim_controller
	_board.place(_caster, Vector2i(0, 0))
	_reset_victim(_victim, Vector2i(3, 0))
	_refill_caster()
	_begin(_caster)
	aim.start_spell(_fireball)
	var resolved: Array = aim.resolve_direction(Vector2i.RIGHT)
	_expect(bool(resolved[0]) and (resolved[1] as Vector2i) == Vector2i(3, 0),
			"Keyboard RIGHT should centre on the entity tile it hits.")
	aim.cancel()
	# Wall face: blocked cell becomes the centre.
	_board.set_terrain(Vector2i(0, 2), _wall_data)
	_begin(_caster)
	aim.start_spell(_fireball)
	resolved = aim.resolve_direction(Vector2i.DOWN)
	_expect(bool(resolved[0]) and (resolved[1] as Vector2i) == Vector2i(0, 2),
			"Keyboard DOWN should centre on the wall face it stops at.")
	aim.cancel()
	_board.set_terrain(Vector2i(0, 2), _floor_data)
	# Empty direction: landing at full range.
	var effect: SpellSkillLevel = Spells.get_effect(_fireball, _caster)
	_begin(_caster)
	aim.start_spell(_fireball)
	resolved = aim.resolve_direction(Vector2i.LEFT)
	_expect(bool(resolved[0])
			and (resolved[1] as Vector2i) == Vector2i(-effect.max_range, 0),
			"Keyboard LEFT into open space should centre at max range.")
	aim.cancel()
	# Immediately blocked: refuses.
	_board.set_terrain(Vector2i(-1, 0), _wall_data)
	_begin(_caster)
	aim.start_spell(_fireball)
	resolved = aim.resolve_direction(Vector2i.LEFT)
	_expect(not bool(resolved[0]),
			"Keyboard LEFT into an adjacent wall should refuse.")
	aim.cancel()
	_board.set_terrain(Vector2i(-1, 0), _floor_data)


func _test_interact_self_centre() -> void:
	_board.place(_caster, Vector2i(0, 0))
	_caster.hit_points = 50
	_refill_caster()
	_begin(_caster)
	var aim: AimController = _universe.aim_controller
	aim.start_spell(_fireball)
	_expect(aim._has_interact_tile
			and aim._interact_tile == Vector2i(0, 0),
			"The interact key should target the caster's own tile.")
	Dice.seed_rng(99)
	var event: InputEventAction = InputEventAction.new()
	event.action = &"interact"
	event.pressed = true
	aim.handle_input(event)
	_expect(not aim.is_active(),
			"Committing the interact self-centre should leave aim.")
	_expect(_caster.hit_points < 50,
			"A self-centred Fireball should hurt (save for half) the caster.")


func _test_cast_refusals() -> void:
	_board.place(_caster, Vector2i(0, 0))
	_board.set_terrain(Vector2i(2, 0), _wall_data)
	_refill_caster()
	_begin(_caster)
	var mana_before: int = _caster.mana_points
	_expect(not _actions.cast_spell_at(_caster, _fireball, Vector2i(0, 99))
			and _caster.mana_points == mana_before,
			"An out-of-range centre should refuse free (no mana spent).")
	_expect(not _actions.cast_spell_at(_caster, _fireball, Vector2i(4, 0))
			and _caster.mana_points == mana_before,
			"A no-LOS centre behind a wall should refuse free.")
	_board.set_terrain(Vector2i(2, 0), _floor_data)
	# Wand refusals spend no charge either.
	_board.place(_wandler, Vector2i(0, 10))
	_begin(_wandler)
	var charges_before: int = _wand.charges
	_expect(not _actions.zap_wand_at(_wandler, _wand, Vector2i(99, 10))
			and _wand.charges == charges_before,
			"An out-of-range wand centre should refuse free (no charge).")


func _test_cast_and_wand_success() -> void:
	_board.place(_caster, Vector2i(0, 0))
	_reset_victim(_victim, Vector2i(5, 0))
	_reset_victim(_neighbour, Vector2i(7, 0))
	_reset_victim(_far_victim, Vector2i(8, 0))
	_refill_caster()
	_begin(_caster)
	var mana_before: int = _caster.mana_points
	_expect(_actions.cast_spell_at(_caster, _fireball, Vector2i(5, 0)),
			"cast_spell_at a valid centre should resolve.")
	_expect(_caster.mana_points == mana_before - _fireball.mana_cost,
			"The cast should spend the spell's authored mana cost.")
	_expect(_victim.hit_points < 50 and _neighbour.hit_points < 50,
			"Victims at the centre and inside radius 2 should be hurt.")
	_expect(_far_victim.hit_points == 50,
			"A victim outside the blast radius should be untouched.")
	# Wand: same shape through zap_wand_at.
	_board.place(_wandler, Vector2i(0, 10))
	_reset_victim(_victim, Vector2i(3, 10))
	_reset_victim(_neighbour, Vector2i(3, 11))
	_begin(_wandler)
	var charges_before: int = _wand.charges
	_expect(_actions.zap_wand_at(_wandler, _wand, Vector2i(3, 10)),
			"zap_wand_at a valid centre should resolve.")
	_expect(_wand.charges == charges_before - 1,
			"The zap should consume one charge.")
	_expect(_victim.hit_points < 50 and _neighbour.hit_points < 50,
			"Wand blast victims should be hurt inside the radius.")


func _test_deferred_and_caster_death() -> void:
	_actions.universe = _universe
	_universe.current_player_entity = _caster
	_board.place(_caster, Vector2i(0, 0))
	_reset_victim(_victim, Vector2i(5, 0))
	_refill_caster()
	_begin(_caster)
	_expect(_actions.cast_spell_at(_caster, _fireball, Vector2i(5, 0)),
			"The deferred cast should resolve (projectile dispatched).")
	_expect(_actions.has_pending_impacts() and _victim.hit_points == 50,
			"Blast damage should wait for the projectile to arrive.")
	_actions.flush_pending_impacts()
	_expect(_victim.hit_points < 50,
			"The blast should land when the projectile arrives.")
	# Caster death mid-flight cancels the blast.
	_reset_victim(_victim, Vector2i(5, 0))
	_refill_caster()
	_begin(_caster)
	_actions.cast_spell_at(_caster, _fireball, Vector2i(5, 0))
	_caster.take_damage(999, null)
	_actions.flush_pending_impacts()
	_expect(_victim.hit_points == 50,
			"A blast whose caster died mid-flight should fizzle.")
	_actions.universe = null
	_caster.hit_points = 50
	_caster.is_playable = true


func _test_explosive_primary() -> void:
	_board.place(_archer, Vector2i(0, 20))
	_reset_victim(_victim, Vector2i(3, 20))
	_reset_victim(_neighbour, Vector2i(3, 21))
	Dice.seed_rng(4242)
	_begin(_archer)
	_expect(_actions.fire_ranged(_archer, Vector2i.RIGHT),
			"The explosive shot should spend its action.")
	_expect(_victim.hit_points < 50,
			"The primary target should be hurt (arrow plus blast).")
	_expect(_neighbour.hit_points < 50,
			"A neighbour in the blast square should be hurt by the "
			+ "detonation.")


func _test_explosive_wall() -> void:
	_board.place(_archer, Vector2i(0, 22))
	_board.set_terrain(Vector2i(3, 22), _tree_data)
	_reset_victim(_victim, Vector2i(3, 23))
	_begin(_archer)
	_expect(_actions.fire_ranged(_archer, Vector2i.RIGHT),
			"The wall shot should spend its action.")
	_expect(_board.get_terrain_damage(Vector2i(3, 22)) > 0,
			"The tree should take arrow-plus-fire-blast damage.")
	_expect(_victim.hit_points < 50,
			"A victim beside the blocked cell should catch the blast.")


func _test_explosive_landing() -> void:
	_board.place(_archer, Vector2i(0, 24))
	_reset_victim(_victim, Vector2i(25, 25))
	_begin(_archer)
	_expect(_actions.fire_ranged(_archer, Vector2i.RIGHT),
			"The max-range shot should spend its action.")
	_expect(_victim.hit_points < 50,
			"A victim beside the max-range landing should catch the "
			+ "detonation.")


func _test_explosive_thrown() -> void:
	_board.place(_thrower, Vector2i(0, 26))
	_reset_victim(_victim, Vector2i(3, 26))
	var explosive_scene: PackedScene = load(
			"res://scenes/items/weapons/explosive_arrow.tscn") as PackedScene
	var thrown_arrow: Item = explosive_scene.instantiate() as Item
	_thrower.inventory.append(thrown_arrow)
	_begin(_thrower)
	_expect(_actions.throw_item(_thrower, thrown_arrow, Vector2i(3, 26)),
			"The throw should spend its action.")
	_expect(_victim.hit_points < 50,
			"A hand-thrown explosive arrow should detonate on the victim.")
	_expect(not _board.get_elements_at(Vector2i(3, 26)).has(thrown_arrow),
			"The thrown copy should be consumed by the detonation.")


func _test_regular_arrow_no_blast(regular_arrow_scene: PackedScene) -> void:
	_board.place(_archer, Vector2i(0, 28))
	_reset_victim(_victim, Vector2i(3, 28))
	_reset_victim(_neighbour, Vector2i(3, 29))
	var regular: Item = regular_arrow_scene.instantiate() as Item
	regular.quantity = 10
	_archer.inventory.append(regular)
	_archer.equipment[_quiver] = [regular]
	regular.is_equipped = true
	Dice.seed_rng(31337)
	_begin(_archer)
	_expect(_actions.fire_ranged(_archer, Vector2i.RIGHT),
			"The regular shot should spend its action.")
	_expect(_neighbour.hit_points == 50,
			"A non-explosive arrow should never blast its neighbours.")
