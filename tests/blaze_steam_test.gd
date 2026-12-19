extends Node

var failures: PackedStringArray = []

var _universe: Universe = null
var _level: Level = null
var _board: Board = null
var _system: VolatileSystem = null
var _floor: TerrainData = null
var _fire: ResistanceData = null
var _blaze: VolatileData = null
var _steam: VolatileData = null
var _blindness: PropertyData = null


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_setup_world()
	_test_blaze_damage()
	_test_blaze_aggregation()
	_test_steam_blindness()
	_test_steam_refresh()
	_test_steam_eyeless_and_immune()
	Journal.speaker = null
	_universe.free()
	if failures.is_empty():
		print("Blaze and steam tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _setup_world() -> void:
	_floor = load("res://resources/terrain/dungeon_floor.tres") as TerrainData
	_fire = load("res://resources/resistances/fire.tres") as ResistanceData
	_blaze = load("res://resources/volatiles/blaze.tres") as VolatileData
	_steam = load("res://resources/volatiles/steam.tres") as VolatileData
	_blindness = load(
			"res://resources/properties/blindness.tres") as PropertyData
	_universe = Universe.new()
	_level = Level.new()
	_universe.add_child(_level)
	_board = Board.new()
	_board.name = "Board"
	_level.add_child(_board)
	_level.board = _board
	for x: int in range(-2, 12):
		for y: int in range(-2, 8):
			_board.set_terrain(Vector2i(x, y), _floor)
	_level.ensure_references()
	_system = VolatileSystem.new()
	_universe.add_child(_system)
	_system.setup(_universe)
	_universe.volatile_system = _system
	_system.connect_board(_board)
	_make_entity(Vector2i.ZERO, true, true)


func _test_blaze_damage() -> void:
	_expect(_blaze != null and _blaze.validate().is_empty(),
			"Blaze data should load and validate.")
	if not _blaze:
		return
	_expect(_blaze.layer == VolatileData.Layer.GROUND
			and _blaze.stack_mode == VolatileData.StackMode.STACK
			and _blaze.max_stack == 3
			and _blaze.duration_min == 1 and _blaze.duration_max == 3,
			"Blaze should be GROUND/STACK x3 with duration 1-3.")
	var damage: DamageEffect = _blaze.effects[0] as DamageEffect
	_expect(damage != null and damage.damage_type == _fire
			and damage.dice_count == 2 and damage.dice_sides == 6
			and damage.contact_immunity_properties.is_empty(),
			"Blaze should deal 2d6 fire with no flight immunity.")
	var cell: Vector2i = Vector2i(2, 2)
	var victim: Entity = _make_entity(cell, false, true)
	Dice.seed_rng(99)
	_system.spawn(_level, cell, _blaze, 3, 3)
	var dealt: int = 50 - victim.hit_points
	_expect(dealt >= 2 and dealt <= 12,
			"Blaze on-enter damage should lie in [2, 12], got %d." % dealt)
	# Fire resistance halves (rounded) the roll.
	var resistant: Entity = _make_entity(Vector2i(3, 2), false, true)
	resistant._resistances[_fire.id] = 50
	Dice.seed_rng(99)
	_system.spawn(_level, Vector2i(3, 2), _blaze, 3, 3)
	var resisted: int = 50 - resistant.hit_points
	_expect(resisted >= 1 and resisted <= 6,
			"Half fire resistance should scale 2d6 into [1, 6], got %d."
			% resisted)
	_expect(damage.is_harmful_to(victim),
			"Blaze should be harmful for pathing to a vulnerable mover.")
	# Flight does not protect (unlike lava).
	var flyer: Entity = _make_entity(Vector2i(4, 2), false, true)
	var flight: PropertyData = load(
			"res://resources/properties/flight.tres") as PropertyData
	flyer.add_property(flight)
	Dice.seed_rng(99)
	_system.spawn(_level, Vector2i(4, 2), _blaze, 3, 3)
	_expect(flyer.hit_points < 50,
			"A flyer standing in a Blaze should still burn.")


func _test_blaze_aggregation() -> void:
	var cell: Vector2i = Vector2i(6, 2)
	var victim: Entity = _make_entity(cell, false, true)
	for _index: int in 3:
		_system.spawn(_level, cell, _blaze, 3, 3)
	victim.hit_points = 50
	Journal.clear()
	Journal.speaker = _board.get_entities()[0]
	Dice.seed_rng(7)
	_system.apply_round_effects(victim)
	var dealt: int = 50 - victim.hit_points
	_expect(dealt >= 6 and dealt <= 36,
			"Three stacked Blazes should roll 2d6 each, got %d." % dealt)
	var damage_lines: Array[String] = []
	for entry: String in Journal.entries:
		if entry.contains("took") and entry.contains("damage"):
			damage_lines.append(entry)
	_expect(damage_lines.size() == 1,
			"Three stacked Blazes should journal one aggregated line (%s)."
			% damage_lines)
	if damage_lines.size() == 1:
		_expect(damage_lines[0].contains("from the flames"),
				"The aggregated line should blame the flames: %s"
				% damage_lines[0])


func _test_steam_blindness() -> void:
	_expect(_steam != null and _steam.validate().is_empty(),
			"Steam data should load and validate.")
	if not _steam:
		return
	_expect(_steam.layer == VolatileData.Layer.OVERHEAD
			and _steam.stack_mode == VolatileData.StackMode.REFRESH
			and _blindness.required_anatomy_flag == &"can_see",
			"Steam should be OVERHEAD/REFRESH; blindness needs can_see.")
	var cell: Vector2i = Vector2i(2, 4)
	var victim: Entity = _make_entity(cell, false, true)
	Dice.seed_rng(1234)
	var steam: Volatile = _system.spawn(_level, cell, _steam, 3, 3)
	_expect(steam != null and steam.z_index == VolatileData.OVERHEAD_Z_INDEX,
			"Steam should spawn overhead.")
	_expect(victim.has_property_id(&"blindness"),
			"Entering Steam should grant blindness.")
	_expect(_blindness_remaining(victim) >= 3
			and _blindness_remaining(victim) <= 6,
			"Steam blindness should last 3-6 turns (got %d)."
			% _blindness_remaining(victim))
	_expect(steam.is_avoided_by_pathing(victim),
			"Steam should be avoided by pathing while it blinds.")
	var perception: Perception = Perception.new(_board)
	var blind_tiles: Array[Vector2i] = perception.visible_tiles(victim)
	_expect(blind_tiles == [cell],
			"While blind, visible tiles should collapse to the footprint.")
	for _tick: int in 12:
		victim.tick_transient_effects()
	_expect(not victim.has_property_id(&"blindness"),
			"Blindness should expire after its turns run out.")
	var sighted_tiles: Array[Vector2i] = perception.visible_tiles(victim)
	_expect(sighted_tiles.size() > 1,
			"Visible tiles should recover after blindness expires.")


func _test_steam_refresh() -> void:
	var cell: Vector2i = Vector2i(4, 4)
	var victim: Entity = _make_entity(cell, false, true)
	_system.spawn(_level, cell, _steam, 3, 3)
	_expect(victim.has_property_id(&"blindness"),
			"Steam should blind the refresh-test victim.")
	# Simulate a nearly-expired blindness, then spend a round in Steam.
	for index: int in victim.active_transient_effects.size():
		victim.active_transient_effects[index]["turns_remaining"] = 1
	_system.apply_round_effects(victim)
	_expect(victim.active_transient_effects.size() == 1,
			"Re-application in Steam should not stack entries.")
	_expect(_blindness_remaining(victim) >= 3
			and _blindness_remaining(victim) <= 6,
			"Steam should refresh blindness to a new 3-6 roll (got %d)."
			% _blindness_remaining(victim))


func _test_steam_eyeless_and_immune() -> void:
	# Eyeless: a body without any can_see part.
	var eyeless: Entity = _make_entity(Vector2i(6, 4), false, false)
	_system.spawn(_level, Vector2i(6, 4), _steam, 3, 3)
	_expect(not eyeless.has_property_id(&"blindness")
			and eyeless.active_transient_effects.is_empty(),
			"An eyeless entity should gain no blindness from Steam.")
	var block: PropertyGate.Block = PropertyGate.check(eyeless, _blindness)
	_expect(block == PropertyGate.Block.ANATOMY
			and PropertyGate.label_for(eyeless, _blindness, block) == "NO EYES",
			"An eyeless entity should be gated with NO EYES.")
	# Immune: another held property immunizes against blindness.
	var immunity: PropertyData = PropertyData.new()
	immunity.id = &"test_sight_ward"
	immunity.name = "Sight Ward"
	immunity.immunities = [_blindness]
	var warded: Entity = _make_entity(Vector2i(7, 4), false, true)
	warded.added_properties = [immunity]
	var ward_steam: Volatile = _system.spawn(_level, Vector2i(7, 4), _steam, 3, 3)
	_expect(not warded.has_property_id(&"blindness")
			and warded.active_transient_effects.is_empty(),
			"A blindness-immune entity should gain no blindness from Steam.")
	_expect(ward_steam != null and not ward_steam.is_avoided_by_pathing(warded),
			"Steam should not be avoided by a blindness-immune mover.")


## Turns remaining of the (single) blindness transient, or -1.
func _blindness_remaining(entity: Entity) -> int:
	for active: Dictionary in entity.active_transient_effects:
		var effect: TransientEffectData = active.get("effect")
		if effect:
			for property: PropertyData in effect.properties:
				if property and property.id == &"blindness":
					return int(active.get("turns_remaining", 0))
	return -1


func _make_entity(cell: Vector2i, playable: bool, with_eyes: bool) -> Entity:
	var entity: Entity = Entity.new()
	entity.walkable = false
	entity.is_playable = playable
	var body: BodyData = BodyData.new()
	var part: AnatomyData = AnatomyData.new()
	part.id = &"eyes" if with_eyes else &"stone_lump"
	part.name = "Eyes" if with_eyes else "Stone Lump"
	part.can_see = with_eyes
	body.anatomy = [part]
	var race: RaceData = RaceData.new()
	race.body = body
	var entity_data: EntityData = EntityData.new()
	entity_data.race = race
	entity.data = entity_data
	entity.max_hit_points = 50
	entity.hit_points = 50
	_level.add_child(entity)
	_board.place(entity, cell)
	if playable:
		_universe.party = [entity]
		_universe.active_level = _level
		_universe.current_player_entity = entity
		Journal.speaker = entity
	return entity


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
