extends Node

## Saving throws and the area-damage core (phase 7a): derived DCs and save
## proficiencies (class/race/kind union, paralyzed/stunned auto-fail),
## blast shape geometry with wall propagation on Board.area_cells, and the
## shared _apply_blast resolver (save for half, structures/objects full,
## transients on failed saves only, one shared roll, volatile effects over
## affected cells). No aiming or authored area content yet (7b).
## Expectations derive from the authored resources and synthetic fields.

class BlastCoreTestUniverse:
	extends Universe

	func _ready() -> void:
		# The test wires every member by hand (see object_hp test).
		pass

	func _world_tile_at_cursor() -> Vector2i:
		return Vector2i.ZERO


class BlastCoreTestTurnManager:
	extends TurnManager

	var test_board: Board = null
	var spent_actions: int = 0

	func on_player_action() -> void:
		if state == State.PLAYER and actions and actions.has_acted():
			spent_actions += 1
		actions.begin_turn(current_actor)
		actions.board = test_board


var failures: PackedStringArray = []
var _universe: BlastCoreTestUniverse = null
var _board: Board = null
var _hud: Hud = null
var _turn_manager: BlastCoreTestTurnManager = null
var _actions: EntityActions = null
var _decals_node: Node2D = null
var _system: VolatileSystem = null
var _floor_data: TerrainData = null
var _wall_data: TerrainData = null
var _brick_data: TerrainData = null
var _wood: MaterialData = null
var _main_hand: AnatomyData = null
var _eyes: AnatomyData = null
var _slash_data: DamageData = null
var _fire_resistance: ResistanceData = null
var _blaze_data: VolatileData = null
var _caster: Entity = null
var _fail_victim: Entity = null
var _save_victim: Entity = null
var _resist_victim: Entity = null
var _immune_victim: Entity = null
var _big_actor: Entity = null
var _dead_dummy: Entity = null


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	await _test_blast_core()
	if failures.is_empty():
		print("Blast core tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _load_terrain(filename: String) -> TerrainData:
	return load("res://resources/terrain/" + filename) as TerrainData


func _test_blast_core() -> void:
	var hud_scene: PackedScene = load("res://scenes/hud/hud.tscn") as PackedScene
	_main_hand = load(
			"res://resources/bodyparts/shared/main_hand.tres") as AnatomyData
	_eyes = load("res://resources/bodyparts/flesh/eyes.tres") as AnatomyData
	_floor_data = _load_terrain("dungeon_floor.tres")
	_wall_data = _load_terrain("wall.tres")
	_brick_data = _load_terrain("brick_wall.tres")
	_wood = load("res://resources/materials/wood.tres") as MaterialData
	_slash_data = load("res://resources/damages/slash.tres") as DamageData
	_fire_resistance = load(
			"res://resources/resistances/fire.tres") as ResistanceData
	_blaze_data = load("res://resources/volatiles/blaze.tres") as VolatileData
	_expect(hud_scene != null and _main_hand != null and _eyes != null
			and _floor_data != null and _wall_data != null
			and _brick_data != null and _wood != null and _slash_data != null
			and _fire_resistance != null and _blaze_data != null,
			"Blast core test content should load.")
	if not (hud_scene and _main_hand and _eyes and _floor_data and _wall_data
			and _brick_data and _wood and _slash_data and _fire_resistance
			and _blaze_data):
		return

	_caster = _make_actor("Caster", Vector2i(0, 0), {_CODE_INT: 16})
	_fail_victim = _make_actor("FailVictim", Vector2i(2, 0), {_CODE_DEX: 10})
	_save_victim = _make_actor("SaveVictim", Vector2i(2, 1), {_CODE_DEX: 14})
	var resist_entry: ResistanceEntry = ResistanceEntry.new()
	resist_entry.type = _fire_resistance
	resist_entry.percent = 50
	_resist_victim = _make_actor("ResistVictim", Vector2i(2, 0), {},
			[resist_entry])
	var immune_entry: ResistanceEntry = ResistanceEntry.new()
	immune_entry.type = _fire_resistance
	immune_entry.percent = 100
	_immune_victim = _make_actor("ImmuneVictim", Vector2i(2, 0), {},
			[immune_entry])
	_big_actor = _make_actor("Big", Vector2i(4, 0), {}, [], 2)
	_dead_dummy = _make_actor("Dummy", Vector2i(0, 10), {})

	_universe = BlastCoreTestUniverse.new()
	_hud = hud_scene.instantiate() as Hud
	_hud.name = "Hud"
	_universe.add_child(_hud)
	var canvas_modulate: CanvasModulate = CanvasModulate.new()
	canvas_modulate.name = "CanvasModulate"
	_universe.add_child(canvas_modulate)
	var filters: CanvasLayer = CanvasLayer.new()
	filters.name = "Filters"
	_universe.add_child(filters)
	_turn_manager = BlastCoreTestTurnManager.new()
	_turn_manager.name = "TurnManager"
	_universe.add_child(_turn_manager)

	var level: Level = Level.new()
	_universe.add_child(level)
	_board = Board.new()
	_board.name = "Board"
	level.add_child(_board)
	level.board = _board
	var items_node: Node2D = Node2D.new()
	items_node.name = "Items"
	level.add_child(items_node)
	_decals_node = Node2D.new()
	_decals_node.name = "Decals"
	level.add_child(_decals_node)
	var entities_node: Node2D = Node2D.new()
	entities_node.name = "Entities"
	level.add_child(entities_node)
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

	level.board = _board
	level.ensure_references()
	_universe.hud = _hud
	_universe.turn_manager = _turn_manager
	_universe.active_level = level
	_universe.party = [_caster]
	_universe.current_player_entity = _caster
	_universe.held_move = HeldMove.new()
	Journal.speaker = _caster
	_system = VolatileSystem.new()
	_universe.add_child(_system)
	_system.setup(_universe)
	_universe.volatile_system = _system
	_system.connect_board(_board)
	# Entering the tree reset pools from the classless progression; restore.
	for actor: Entity in _all_actors():
		actor.level = 1
		actor.max_hit_points = 50
		actor.hit_points = 50

	for row: int in [0, 1, 2, 10]:
		for x: int in range(0, 7):
			_board.set_terrain(Vector2i(x, row), _floor_data)
	for x: int in range(7, 25):
		for y: int in range(7, 25):
			_board.set_terrain(Vector2i(x, y), _floor_data)
	for actor: Entity in _all_actors():
		_board.place(actor, _actor_start(actor))

	_test_shape_metrics()
	_test_propagation()
	_test_save_math()
	_test_validate()
	_test_blast_victims()
	_test_blast_structures_objects()
	_test_blast_volatiles()
	_test_self_kill_and_dead_caster()

	Input.action_release(&"right")
	Journal.speaker = null
	_universe.free()


const _CODE_STR: StringName = &"STR"
const _CODE_DEX: StringName = &"DEX"
const _CODE_CON: StringName = &"CON"
const _CODE_INT: StringName = &"INT"
const _CODE_WIS: StringName = &"WIS"
const _CODE_CHA: StringName = &"CHA"


func _all_actors() -> Array[Entity]:
	return [_caster, _fail_victim, _save_victim, _resist_victim,
			_immune_victim, _big_actor, _dead_dummy]


func _actor_start(actor: Entity) -> Vector2i:
	if actor == _save_victim:
		return Vector2i(2, 1)
	if actor == _big_actor:
		return Vector2i(4, 0)
	if actor == _dead_dummy:
		return Vector2i(0, 10)
	if actor == _caster:
		return Vector2i(0, 0)
	return Vector2i(2, 0)


func _begin(actor: Entity) -> void:
	_turn_manager.state = TurnManager.State.PLAYER
	_turn_manager.current_actor = actor
	_turn_manager.spent_actions = 0
	_actions.begin_turn(actor)
	_actions.board = _board
	Journal.clear()


func _make_actor(actor_name: String, origin: Vector2i,
		scores: Dictionary = {}, resistances: Array[ResistanceEntry] = [],
		tile_size_value: int = 1) -> Entity:
	var race: RaceData = RaceData.new()
	var body: BodyData = BodyData.new()
	body.anatomy = [_main_hand, _eyes]
	race.body = body
	var abilities: AbilityScores = AbilityScores.new()
	for code: StringName in AbilityScores.CODES:
		abilities.set_score(code, int(scores.get(code, 10)))
	var entity_data: EntityData = EntityData.new()
	entity_data.race = race
	entity_data.base_abilities = abilities
	entity_data.resistances = resistances
	var entity: Entity = Entity.new()
	entity.data = entity_data
	entity.display_name = actor_name
	entity.is_playable = true
	entity.walkable = false
	entity.tile_size = tile_size_value
	entity.team = Helper.EntityTeam.FRIEND
	entity.max_hit_points = 50
	entity.hit_points = 50
	entity.position = Board.tile_to_world(origin, tile_size_value)
	var polygon: Polygon2D = Polygon2D.new()
	polygon.polygon = PackedVector2Array([
		Vector2(-8, -8), Vector2(8, -8), Vector2(8, 8), Vector2(-8, 8),
	])
	entity.add_child(polygon)
	return entity


func _ability(code: StringName) -> AbilityData:
	var ability: AbilityData = AbilityData.new()
	ability.code = code
	return ability


func _grant_property(entity: Entity, property_id: StringName) -> PropertyData:
	var property: PropertyData = PropertyData.new()
	property.id = property_id
	property.name = String(property_id).capitalize()
	entity.add_property(property)
	return property


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)


func _journal_text() -> String:
	return "\n".join(Journal.entries)


func _reset_actor(actor: Entity, cell: Vector2i) -> void:
	actor.hit_points = 50
	_board.place(actor, cell)


func _test_shape_metrics() -> void:
	var centre: Vector2i = Vector2i(40, 40)
	_expect(Board.is_in_area_shape(centre, centre, 0, Helper.AreaShape.SQUARE),
			"Radius 0 square should include the centre.")
	_expect(not Board.is_in_area_shape(
					centre, centre + Vector2i(1, 0), 0, Helper.AreaShape.SQUARE),
			"Radius 0 square should exclude neighbours.")
	_expect(not Board.is_in_area_shape(
					centre, centre + Vector2i(1, 1), 1, Helper.AreaShape.CIRCLE)
			and Board.is_in_area_shape(
					centre, centre + Vector2i(1, 0), 1, Helper.AreaShape.CIRCLE),
			"Circle radius 1 should be a plus shape, not a square.")
	_expect(_board.area_cells(centre, 1, Helper.AreaShape.SQUARE).size() == 9
			and _board.area_cells(centre, 2, Helper.AreaShape.SQUARE).size() == 25
			and _board.area_cells(centre, 1, Helper.AreaShape.CIRCLE).size() == 5
			and _board.area_cells(centre, 2, Helper.AreaShape.CIRCLE).size() == 13
			and _board.area_cells(centre, 0, Helper.AreaShape.SQUARE).size() == 1,
			"Open-field blast cell counts should match the shape metrics.")


func _test_propagation() -> void:
	# Full-height wall column shadows everything behind it; the wall cells
	# themselves are included but do not propagate.
	for y: int in range(7, 14):
		_board.set_terrain(Vector2i(12, y), _wall_data)
	var shadowed: Array[Vector2i] = _board.area_cells(
			Vector2i(10, 10), 3, Helper.AreaShape.SQUARE)
	_expect(shadowed.has(Vector2i(12, 10)),
			"Wall cells inside the shape should be affected.")
	_expect(not shadowed.has(Vector2i(13, 10))
			and not shadowed.has(Vector2i(13, 7)),
			"Cells behind a full wall column should be shadowed.")
	# A gap in the column lets the blast wrap around the L-bend.
	for y: int in range(17, 22):
		_board.set_terrain(Vector2i(22, y), _wall_data)
	var wrapped: Array[Vector2i] = _board.area_cells(
			Vector2i(20, 20), 3, Helper.AreaShape.SQUARE)
	_expect(wrapped.has(Vector2i(23, 20)),
			"The blast should wrap through the gap around the wall end.")
	_expect(not wrapped.has(Vector2i(22, 20))
			== false,
			"The wall cell in the L should itself be affected.")
	# No diagonal corner leak between two touching walls.
	_board.set_terrain(Vector2i(31, 30), _wall_data)
	_board.set_terrain(Vector2i(30, 31), _wall_data)
	_board.set_terrain(Vector2i(30, 30), _floor_data)
	_board.set_terrain(Vector2i(31, 31), _floor_data)
	var cornered: Array[Vector2i] = _board.area_cells(
			Vector2i(30, 30), 1, Helper.AreaShape.SQUARE)
	_expect(cornered.has(Vector2i(31, 30))
			and cornered.has(Vector2i(30, 31))
			and not cornered.has(Vector2i(31, 31)),
			"Diagonal blast should not leak between two touching walls.")
	# A blast centred on a wall face still expands from the centre.
	var on_wall: Array[Vector2i] = _board.area_cells(
			Vector2i(12, 10), 1, Helper.AreaShape.SQUARE)
	_expect(on_wall.has(Vector2i(12, 10)) and on_wall.has(Vector2i(13, 10)),
			"A wall-face centre should expand to its reachable neighbours.")


func _test_save_math() -> void:
	Dice.seed_rng(20260724)
	_expect(Combat.spell_save_dc(_caster, &"INT") == 13,
			"Spell DC should be 8 + proficiency (2) + INT mod (+3) = 13.")
	_expect(Combat.spell_save_dc(_caster, &"STR") == 10,
			"Spell DC should follow the given casting ability (STR +0).")
	var wand_effect: MysticEffectData = MysticEffectData.new()
	wand_effect.save_dc_base = 11
	_expect(Combat.wand_save_dc(_caster, wand_effect) == 13,
			"Wand DC should be its base (11) + proficiency (2).")
	wand_effect.save_dc_base = 0
	_expect(Combat.wand_save_dc(_caster, wand_effect) == 13,
			"A wand base of 0 should fall back to the spell formula.")

	# Proficiency union: class DEX, kind INT, race WIS.
	var synth_class: ClassData = ClassData.new()
	synth_class.save_proficiencies = [_ability(&"DEX")] as Array[AbilityData]
	_save_victim.entity_class = synth_class
	var victim_data: EntityData = _save_victim.data as EntityData
	victim_data.save_proficiencies = [_ability(&"INT")] as Array[AbilityData]
	victim_data.race.save_proficiencies = [_ability(&"WIS")] as Array[AbilityData]
	var codes: Array[StringName] = _save_victim.get_save_proficiencies()
	_expect(codes.has(&"DEX") and codes.has(&"INT") and codes.has(&"WIS")
			and codes.size() == 3,
			"Save proficiencies should union class, kind and race.")
	_expect(_save_victim.is_save_proficient(&"DEX")
			and not _save_victim.is_save_proficient(&"STR"),
			"is_save_proficient should reflect the union.")
	_expect(_save_victim.get_save_bonus(&"DEX") == 4,
			"DEX 14 (+2) with proficiency (+2) should save at +4.")
	_expect(_hud.character_panel._ability_label(_save_victim, &"DEX")
			== "DEX 14 (save +4)",
			"The character panel should show the save bonus per ability.")

	# Extreme DCs make outcomes deterministic whatever the roll.
	var sure: Dictionary = Combat.roll_saving_throw(_save_victim, &"DEX", 1)
	_expect(bool(sure["success"]) and not bool(sure["auto_failed"])
			and int(sure["total"]) == int(sure["natural"]) + 4,
			"A DC 1 save should always succeed with total = roll + bonus.")
	var doomed: Dictionary = Combat.roll_saving_throw(_fail_victim, &"DEX", 30)
	_expect(not bool(doomed["success"]),
			"A DC 30 save at +0 should always fail.")

	# Paralyzed/stunned auto-fail STR and DEX only.
	var paralysis: PropertyData = _grant_property(_save_victim, &"paralysis")
	var auto: Dictionary = Combat.roll_saving_throw(_save_victim, &"DEX", 1)
	_expect(bool(auto["auto_failed"]) and not bool(auto["success"]),
			"A paralyzed DEX save should auto-fail even at DC 1.")
	var con_save: Dictionary = Combat.roll_saving_throw(_save_victim, &"CON", 1)
	_expect(bool(con_save["success"]) and not bool(con_save["auto_failed"]),
			"A paralyzed CON save should roll normally.")
	_save_victim.remove_property(paralysis)
	var stun: PropertyData = _grant_property(_save_victim, &"stunned")
	auto = Combat.roll_saving_throw(_save_victim, &"STR", 1)
	_expect(bool(auto["auto_failed"]) and not bool(auto["success"]),
			"A stunned STR save should auto-fail too.")
	_save_victim.remove_property(stun)


func _test_validate() -> void:
	var healing_area: MagicEffectData = MagicEffectData.new()
	healing_area.kind = MagicEffectData.Kind.HEALING
	healing_area.target_kind = Helper.SpellTarget.AREA
	healing_area.dice = 1
	healing_area.sides = 6
	_expect("\n".join(healing_area.validate()).contains("AREA"),
			"validate() should reject non-DAMAGE area effects.")
	var bad_ability: MagicEffectData = MagicEffectData.new()
	bad_ability.kind = MagicEffectData.Kind.DAMAGE
	bad_ability.target_kind = Helper.SpellTarget.AREA
	bad_ability.dice = 1
	bad_ability.sides = 6
	bad_ability.damage_type = _slash_data
	bad_ability.save_ability = &"XXX"
	_expect("\n".join(bad_ability.validate()).contains("save ability"),
			"validate() should reject an unknown save ability code.")
	var good: MagicEffectData = MagicEffectData.new()
	good.kind = MagicEffectData.Kind.DAMAGE
	good.target_kind = Helper.SpellTarget.AREA
	good.dice = 1
	good.sides = 6
	good.damage_type = _slash_data
	good.area_radius = 1
	_expect(good.validate().is_empty(),
			"A well-formed DAMAGE area effect should validate cleanly.")
	var weapon: WeaponData = WeaponData.new()
	_expect(weapon.explosion_radius == 0
			and weapon.explosion_shape == Helper.AreaShape.SQUARE,
			"Weapon explosions should default to none (radius 0, square).")


func _test_blast_victims() -> void:
	var centre: Vector2i = Vector2i(2, 0)
	# Shared roll: two guaranteed-fail victims each lose the full amount.
	_reset_actor(_fail_victim, Vector2i(2, 0))
	_reset_actor(_save_victim, Vector2i(2, 1))
	Dice.seed_rng(777)
	_begin(_caster)
	var killed: bool = _actions._apply_blast(_caster, centre, 1,
			Helper.AreaShape.SQUARE, 10, null, null, &"DEX", 30, [])
	_expect(not killed
			and _fail_victim.hit_points == 40
			and _save_victim.hit_points == 40,
			"Two failed saves should each take the one shared roll (10).")
	# Guaranteed saves: half damage each, journalled with the save roll.
	_reset_actor(_fail_victim, Vector2i(2, 0))
	_reset_actor(_save_victim, Vector2i(2, 1))
	_begin(_caster)
	_actions._apply_blast(_caster, centre, 1,
			Helper.AreaShape.SQUARE, 10, null, null, &"DEX", 1, [])
	_expect(_fail_victim.hit_points == 45
			and _save_victim.hit_points == 45,
			"Two successful saves should each take half (5).")
	_expect(_journal_text().contains("saved against")
			and _journal_text().contains("vs DC 1"),
			"Successful saves should journal the roll vs DC.")

	# Resistance applies after halving: 10 -> save 5 -> fire 50% -> 3.
	_reset_actor(_resist_victim, Vector2i(2, 0))
	_board.place(_save_victim, Vector2i(0, 10))
	_begin(_caster)
	_actions._apply_blast(_caster, centre, 1,
			Helper.AreaShape.SQUARE, 10, null, _fire_resistance, &"DEX", 1, [])
	_expect(_resist_victim.hit_points == 47,
			"Halved then resisted fire (5 -> 50%) should deal 3.")
	# Immunity: no damage, journalled as no effect.
	_reset_actor(_immune_victim, Vector2i(2, 0))
	_board.place(_resist_victim, Vector2i(0, 10))
	_begin(_caster)
	_actions._apply_blast(_caster, centre, 1,
			Helper.AreaShape.SQUARE, 10, null, _fire_resistance, &"DEX", 30, [])
	_expect(_immune_victim.hit_points == 50
			and _journal_text().contains("no effect"),
			"An immune victim should take nothing and journal no effect.")

	# Transients land only on failed saves that dealt damage.
	var mark: PropertyData = PropertyData.new()
	mark.id = &"blast_marked"
	mark.name = "Marked"
	var transient: TransientEffectData = TransientEffectData.new()
	transient.properties = [mark] as Array[PropertyData]
	_reset_actor(_fail_victim, Vector2i(2, 0))
	_begin(_caster)
	_actions._apply_blast(_caster, centre, 1,
			Helper.AreaShape.SQUARE, 1, null, null, &"DEX", 30, [transient])
	_expect(_fail_victim.has_property_id(&"blast_marked"),
			"A failed save should apply the blast's transients.")
	_reset_actor(_save_victim, Vector2i(2, 0))
	_board.place(_fail_victim, Vector2i(0, 10))
	_begin(_caster)
	_actions._apply_blast(_caster, centre, 1,
			Helper.AreaShape.SQUARE, 1, null, null, &"DEX", 1, [transient])
	_expect(not _save_victim.has_property_id(&"blast_marked"),
			"A successful save should gain no transients.")

	# A multi-tile entity is hit once, not per footprint cell.
	_board.place(_big_actor, Vector2i(4, 0))
	_big_actor.hit_points = 50
	_begin(_caster)
	_actions._apply_blast(_caster, Vector2i(5, 0), 1,
			Helper.AreaShape.SQUARE, 10, null, null, &"DEX", 30, [])
	_expect(_big_actor.hit_points == 40,
			"A 2x2 victim should take the blast damage exactly once.")


func _test_blast_structures_objects() -> void:
	_board.place(_fail_victim, Vector2i(0, 10))
	_board.place(_save_victim, Vector2i(0, 10))
	var cell: Vector2i = Vector2i(3, 0)
	_board.set_terrain(cell, _brick_data)
	var crate: Crate = Crate.new()
	crate.walkable = false
	crate.object_material = _wood
	crate.max_hp = 20
	_decals_node.add_child(crate)
	_board.place(crate, Vector2i(1, 0))
	_begin(_caster)
	_actions._apply_blast(_caster, Vector2i(2, 0), 1,
			Helper.AreaShape.SQUARE, 5, _slash_data, null, &"DEX", 30, [])
	_expect(_board.get_terrain_damage(cell) == 3,
			"A structure in the blast should take full slash damage "
			+ "scaled by clay resist (5 -> 3), no save.")
	_expect(crate.get_current_hp() == 12,
			"An object in the blast should take full slash damage "
			+ "scaled by wood weakness (5 -> 8), no save.")


func _test_blast_volatiles() -> void:
	var spawn_entry: VolatileSpawn = VolatileSpawn.new()
	spawn_entry.volatile = _blaze_data
	spawn_entry.chance = 1.0
	spawn_entry.duration_min = 1
	spawn_entry.duration_max = 1
	var effect: MagicEffectData = MagicEffectData.new()
	effect.path_volatiles = [spawn_entry] as Array[VolatileSpawn]
	_begin(_caster)
	_actions._apply_blast(_caster, Vector2i(2, 0), 1,
			Helper.AreaShape.SQUARE, 1, null, _fire_resistance, &"DEX", 30,
			[], null, effect)
	_expect(_has_blaze(Vector2i(2, 0)) and _has_blaze(Vector2i(2, 1)),
			"Blast path volatiles should spawn over affected cells.")
	_expect(not _has_blaze(Vector2i(2, 3)),
			"Blast path volatiles should not spawn outside the blast.")


func _has_blaze(cell: Vector2i) -> bool:
	for volatile: Volatile in _board.get_volatiles_at(cell):
		var data: VolatileData = volatile.get_volatile_data()
		if data and data.id == &"blaze":
			return true
	return false


func _test_self_kill_and_dead_caster() -> void:
	_board.place(_caster, Vector2i(0, 0))
	_caster.hit_points = 5
	var xp_before: int = _caster.xp
	_begin(_caster)
	_actions._apply_blast(_caster, Vector2i(0, 0), 0,
			Helper.AreaShape.SQUARE, 99, null, null, &"DEX", 30, [])
	_expect(_caster.is_dead,
			"A self-centred blast should be able to kill the caster.")
	_expect(_caster.xp == xp_before
			and not _journal_text().contains("slays"),
			"A self-kill should grant no XP and no slain line.")
	# A dead caster's deferred blast fizzles entirely.
	_dead_dummy.take_damage(999, null)
	_reset_actor(_fail_victim, Vector2i(2, 0))
	# Placing the victim may itself trigger the lingering Blaze from the
	# volatiles subtest; the cancelled blast must add nothing further.
	var hp_before_blast: int = _fail_victim.hit_points
	var resolved: bool = _actions._apply_blast(_dead_dummy, Vector2i(2, 0), 1,
			Helper.AreaShape.SQUARE, 10, null, null, &"DEX", 30, [])
	_expect(not resolved and _fail_victim.hit_points == hp_before_blast,
			"A dead caster's blast should cancel without effect.")
