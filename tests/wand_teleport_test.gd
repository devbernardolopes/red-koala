extends Node

var failures: PackedStringArray = []
var _main_hand: AnatomyData = null
var _offhand: AnatomyData = null
var _quiver: AnatomyData = null
var _race_data: RaceData = null
var _caster_data: EntityData = null
var _floor_terrain: TerrainData = null
var _wall_terrain: TerrainData = null
var _level: Level = null
var _board: Board = null
var _actions: EntityActions = null
var _ground_layer: TileMapLayer = null
var _above_layer: TileMapLayer = null
var _created_bases: Array[Base] = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_main_hand = load(
			"res://resources/bodyparts/shared/main_hand.tres") as AnatomyData
	_offhand = load(
			"res://resources/bodyparts/shared/offhand.tres") as AnatomyData
	_quiver = load(
			"res://resources/bodyparts/shared/quiver.tres") as AnatomyData
	_expect(_main_hand != null and _offhand != null and _quiver != null,
			"Body part data should load.")
	if _main_hand and _offhand and _quiver:
		_race_data = RaceData.new()
		_race_data.body = BodyData.new()
		var anatomy: Array[AnatomyData] = [_main_hand, _offhand, _quiver]
		_race_data.body.anatomy = anatomy
		_caster_data = EntityData.new()
		_caster_data.race = _race_data
		_floor_terrain = TerrainData.new()
		_floor_terrain.name = "Floor"
		_wall_terrain = TerrainData.new()
		_wall_terrain.name = "Wall"
		_wall_terrain.walkable = false

		_setup_world()
		_test_trace_ray()
		_teardown_world()
		_setup_world()
		_test_destination_candidates()
		_teardown_world()
		_setup_world()
		_test_teleport_cast_three_targets()
		_teardown_world()
		_setup_world()
		_test_teleport_filters()
		_teardown_world()
		_setup_world()
		_test_teleport_no_candidates_and_empty_ray()
		_teardown_world()
		_setup_world()
		_test_teleport_self()
		_teardown_world()
		_setup_world()
		_test_teleport_validation()
		_teardown_world()

	if failures.is_empty():
		print("Wand teleport tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _setup_world() -> void:
	_teardown_world()
	_level = Level.new()
	_board = Board.new()
	_board.name = "Board"
	_level.add_child(_board)
	_ground_layer = _make_floor_layer("Ground")
	_level.add_child(_ground_layer)
	_above_layer = _make_floor_layer("AboveGround")
	_level.add_child(_above_layer)
	add_child(_level)
	_level.ensure_references()
	_actions = EntityActions.new()
	add_child(_actions)


func _teardown_world() -> void:
	Journal.speaker = null
	if is_instance_valid(_actions):
		_actions.free()
	_actions = null
	if is_instance_valid(_level):
		_level.free()
	_level = null
	_board = null
	_ground_layer = null
	_above_layer = null
	for base: Base in _created_bases:
		if is_instance_valid(base):
			base.free()
	_created_bases.clear()


func _test_trace_ray() -> void:
	var caster: Entity = _make_entity("Aria", Vector2i(0, 0))
	var first_entity: Entity = _make_entity("Goblin", Vector2i(1, 0))
	var crate: Crate = _make_crate(Vector2i(2, 0))
	var second_entity: Entity = _make_entity("Orc", Vector2i(3, 0))
	var item: Item = _make_ground_item("Sword", Vector2i(4, 0))
	var corpse: Corpse = _make_corpse(Vector2i(4, 0))
	_board.set_terrain(Vector2i(5, 0), _wall_terrain)
	var beyond_wall: Entity = _make_entity("Troll", Vector2i(6, 0))

	_expect(_board.is_projectile_solid(Vector2i(2, 0)),
			"A non-walkable crate should stop a projectile.")
	_expect(not _board.is_ray_solid(Vector2i(2, 0)),
			"A teleportable crate should not stop a ray.")
	_expect(_board.is_ray_solid(Vector2i(5, 0)),
			"A wall should stop a ray.")
	_expect(Board.is_teleportable_element(crate)
			and Board.is_teleportable_element(item)
			and Board.is_teleportable_element(corpse),
			"Crates, items and corpses should be teleportable elements.")
	_expect(not Board.is_teleportable_element(first_entity),
			"Living entities are not teleportable elements.")

	var trace: Dictionary = _board.trace_ray(
			Vector2i(0, 0), Vector2i.RIGHT, 10, caster)
	var path: Array[Vector2i] = trace.get("path")
	_expect(path == [Vector2i(1, 0), Vector2i(2, 0), Vector2i(3, 0),
			Vector2i(4, 0)],
			"A ray should pass entities and a crate and stop at the wall.")
	_expect(not path.has(Vector2i(0, 0)),
			"A ray should never include its origin tile.")
	var entities: Array[Entity] = trace.get("entities")
	_expect(entities.size() == 2 and entities[0] == first_entity
			and entities[1] == second_entity,
			"A ray should collect living entities in path order.")
	_expect(not entities.has(caster) and not entities.has(beyond_wall),
			"A ray should exclude the caster and entities beyond walls.")
	var elements: Array[Base] = trace.get("elements")
	_expect(elements.size() == 3 and elements[0] == crate
			and elements[1] == item and elements[2] == corpse,
			"A ray should collect teleportable elements in path order.")

	var short_trace: Dictionary = _board.trace_ray(
			Vector2i(0, 0), Vector2i.RIGHT, 2, caster)
	var short_path: Array[Vector2i] = short_trace.get("path")
	var short_entities: Array[Entity] = short_trace.get("entities")
	var short_elements: Array[Base] = short_trace.get("elements")
	_expect(short_path.size() == 2 and short_entities == [first_entity]
			and short_elements == [crate],
			"A ray should respect its rolled length.")

	var diagonal_caster: Entity = _make_entity("Diagonal", Vector2i(0, 2))
	var diagonal_target: Entity = _make_entity("Pixie", Vector2i(1, 3))
	_board.set_terrain(Vector2i(1, 2), _wall_terrain)
	var blocked_trace: Dictionary = _board.trace_ray(
			Vector2i(0, 2), Vector2i(1, 1), 5, diagonal_caster)
	var blocked_path: Array[Vector2i] = blocked_trace.get("path")
	_expect(blocked_path.is_empty(),
			"A diagonal ray should not cut a solid corner.")
	_board.set_terrain(Vector2i(1, 2), null)
	var diagonal_trace: Dictionary = _board.trace_ray(
			Vector2i(0, 2), Vector2i(1, 1), 5, diagonal_caster)
	var diagonal_path: Array[Vector2i] = diagonal_trace.get("path")
	var diagonal_entities: Array[Entity] = diagonal_trace.get("entities")
	_expect(not diagonal_path.is_empty()
			and diagonal_path[0] == Vector2i(1, 3)
			and diagonal_entities == [diagonal_target],
			"A clear diagonal ray should reach the diagonal tile.")


func _test_destination_candidates() -> void:
	_add_floor_rect(0, 5, 0, 2)
	_remove_ground_cell(Vector2i(5, 0))
	_remove_ground_cell(Vector2i(5, 2))
	_add_above_cell(Vector2i(5, 2))
	_board.set_terrain(Vector2i(2, 0), _wall_terrain)
	var lava_data: TerrainData = load(
			"res://resources/terrain/lava.tres") as TerrainData
	_expect(lava_data != null, "Lava terrain should load.")
	_board.set_terrain(Vector2i(2, 1), lava_data)
	_make_entity("Blocker", Vector2i(3, 0))
	var destination_pad: TeleportPad = TeleportPad.new()
	destination_pad.active = false
	_created_bases.append(destination_pad)
	_make_pad(Vector2i(4, 0), destination_pad)
	_make_stairs(Vector2i(1, 1))
	var mover: Entity = _make_entity("Mover", Vector2i(0, 0))
	var origins: Array[Vector2i] = _board.collect_teleport_origins(mover, _level)
	_expect(not origins.has(Vector2i(0, 0)),
			"Candidates should exclude the mover's own tile.")
	_expect(not origins.has(Vector2i(2, 0)),
			"Candidates should never be a wall tile.")
	_expect(not origins.has(Vector2i(3, 0)),
			"Candidates should never be an occupied tile.")
	_expect(origins.has(Vector2i(4, 0)),
			"A pad tile is ordinary floor for teleport destinations.")
	_expect(not origins.has(Vector2i(1, 1)),
			"Candidates should never be a stairs tile.")
	_expect(not origins.has(Vector2i(2, 1)),
			"Candidates should never be harmful lava for a walker.")
	_expect(not origins.has(Vector2i(5, 0)),
			"Candidates should never be a cell without any floor tile.")
	_expect(origins.has(Vector2i(5, 2)),
			"A cell present only in AboveGround should qualify.")
	_expect(origins.has(Vector2i(0, 1)) and origins.has(Vector2i(5, 1)),
			"Ordinary floor tiles should qualify.")

	var lava_item: Item = _make_ground_item("Rock", Vector2i(5, 1))
	var item_origins: Array[Vector2i] = _board.collect_teleport_origins(
			lava_item, _level)
	_expect(not item_origins.has(Vector2i(2, 1)),
			"Candidates for items should exclude damage terrain.")
	_expect(not item_origins.has(Vector2i(5, 1)),
			"An item's own tile should not qualify for itself.")

	var flight_property: PropertyData = load(
			"res://resources/properties/flight.tres") as PropertyData
	_expect(flight_property != null, "The flight property should load.")
	var flyer: Entity = _make_entity("Flyer", Vector2i(0, 2))
	flyer.added_properties = [flight_property]
	var flyer_origins: Array[Vector2i] = _board.collect_teleport_origins(
			flyer, _level)
	_expect(flyer_origins.has(Vector2i(2, 1)),
			"A flying entity should be allowed onto lava.")

	_add_floor_rect(0, 3, 10, 12)
	_board.set_terrain(Vector2i(1, 10), _wall_terrain)
	_make_entity("BigBlocker", Vector2i(3, 12))
	var big_mover: Entity = _make_entity("Big", Vector2i(0, 10), 2)
	var big_origins: Array[Vector2i] = _board.collect_teleport_origins(
			big_mover, _level)
	_expect(big_origins.has(Vector2i(2, 10))
			and big_origins.has(Vector2i(0, 11))
			and big_origins.has(Vector2i(1, 11)),
			"A 2x2 mover should get fully qualifying footprints.")
	_expect(not big_origins.has(Vector2i(0, 10))
			and not big_origins.has(Vector2i(1, 10))
			and not big_origins.has(Vector2i(2, 11)),
			"A 2x2 mover should avoid its own tile, walls and blockers.")


func _test_teleport_cast_three_targets() -> void:
	_add_floor_rect(0, 5, 0, 2)
	var caster: Entity = _make_entity("Aria", Vector2i(0, 0))
	var goblin: Entity = _make_entity("Goblin", Vector2i(1, 0))
	var crate: Crate = _make_crate(Vector2i(2, 0))
	var sword: Item = _make_ground_item("Sword", Vector2i(3, 0))
	var blocker: Entity = _make_entity("Blocker", Vector2i(5, 2))
	var carried: Item = _make_item("Potion")
	goblin.inventory.append(carried)
	var wand: Wand = _make_teleport_wand(true, true, 8,
			Helper.SpellTarget.DIRECTION, 4)
	_equip(caster, _main_hand, wand)
	var targets: Array[Base] = [goblin, crate, sword]
	var originals: Array[Vector2i] = []
	for target: Base in targets:
		originals.append(_board.get_origin(target))
	_begin_action(caster)
	Journal.clear()
	seed(1234)
	_expect(_actions.zap_wand(caster, wand, Vector2i.RIGHT),
			"A teleport zap with targets should succeed.")
	_expect(_actions.has_acted(), "A teleport zap should spend the turn.")
	_expect(wand.get_charges() == 3,
			"A teleport zap should consume one charge.")
	_expect(_board.get_origin(caster) == Vector2i(0, 0),
			"A DIRECTION teleport should not move the caster.")
	var seen: Dictionary[Vector2i, bool] = {}
	for index: int in targets.size():
		var target: Base = targets[index]
		var destination: Vector2i = _board.get_origin(target)
		_expect(destination != originals[index],
				"Every teleport target should move: %s." % target.name)
		_expect(not seen.has(destination),
				"Teleport destinations should be distinct.")
		seen[destination] = true
		_expect(destination != Vector2i(5, 2),
				"No target should land on the blocker.")
		_expect(_board.get_elements_at(destination).has(target),
				"A teleported target should be registered at its destination.")
		_expect(target.position == Board.tile_to_world(destination, target.tile_size),
				"A teleported target should snap to its destination.")
	_expect(_board.get_origin(blocker) == Vector2i(5, 2),
			"An unrelated entity should stay put.")
	_expect(goblin.inventory.has(carried)
			and not _board.get_all_elements().has(carried),
			"Carried items should never be teleported.")
	_expect(Journal.entries.size() == 4
			and Journal.entries[0] == "Aria zapped the Wand of Teleportation."
			and Journal.entries[1] == "Goblin vanished."
			and Journal.entries[2] == "Crate vanished."
			and Journal.entries[3] == "The Sword vanished.",
			"A teleport zap should journal each relocation in order.")


func _test_teleport_filters() -> void:
	_add_floor_rect(0, 4, 0, 1)
	var caster: Entity = _make_entity("Aria", Vector2i(0, 0))
	var goblin: Entity = _make_entity("Goblin", Vector2i(1, 0))
	var crate: Crate = _make_crate(Vector2i(2, 0))
	var corpse: Corpse = _make_corpse(Vector2i(3, 0))
	var wand: Wand = _make_teleport_wand(false, true, 8,
			Helper.SpellTarget.DIRECTION, 3)
	_equip(caster, _main_hand, wand)
	_begin_action(caster)
	Journal.clear()
	seed(77)
	_expect(_actions.zap_wand(caster, wand, Vector2i.RIGHT),
			"An item-only teleport zap should succeed.")
	_expect(_board.get_origin(goblin) == Vector2i(1, 0),
			"An item-only zap should not move entities.")
	_expect(_board.get_origin(crate) != Vector2i(2, 0),
			"An item-only zap should move the crate.")
	_expect(_board.get_origin(corpse) != Vector2i(3, 0),
			"An item-only zap should move the corpse.")
	_expect(Journal.entries.size() == 3
			and Journal.entries[1] == "Crate vanished."
			and Journal.entries[2] == "Corpse of Goblin vanished.",
			"An item-only zap should journal the crate and corpse.")

	_setup_world()
	_add_floor_rect(0, 4, 0, 1)
	caster = _make_entity("Aria", Vector2i(0, 0))
	goblin = _make_entity("Goblin", Vector2i(1, 0))
	crate = _make_crate(Vector2i(2, 0))
	wand = _make_teleport_wand(true, false, 8,
			Helper.SpellTarget.DIRECTION, 3)
	_equip(caster, _main_hand, wand)
	_begin_action(caster)
	Journal.clear()
	seed(78)
	_expect(_actions.zap_wand(caster, wand, Vector2i.RIGHT),
			"An entity-only teleport zap should succeed.")
	_expect(_board.get_origin(goblin) != Vector2i(1, 0),
			"An entity-only zap should move the entity.")
	_expect(_board.get_origin(crate) == Vector2i(2, 0),
			"An entity-only zap should not move the crate.")
	_expect(Journal.entries.size() == 2
			and Journal.entries[1] == "Goblin vanished.",
			"An entity-only zap should only journal the entity.")


func _test_teleport_no_candidates_and_empty_ray() -> void:
	_add_floor_rect(0, 2, 0, 0)
	_board.set_terrain(Vector2i(2, 0), _wall_terrain)
	var caster: Entity = _make_entity("Aria", Vector2i(0, 0))
	var goblin: Entity = _make_entity("Goblin", Vector2i(1, 0))
	var wand: Wand = _make_teleport_wand(true, true, 8,
			Helper.SpellTarget.DIRECTION, 4)
	_equip(caster, _main_hand, wand)
	_begin_action(caster)
	Journal.clear()
	seed(55)
	_expect(_actions.zap_wand(caster, wand, Vector2i.RIGHT),
			"A teleport zap with nowhere to go should still succeed.")
	_expect(_board.get_origin(goblin) == Vector2i(1, 0),
			"A target with no candidates should stay put.")
	_expect(wand.get_charges() == 3,
			"A teleport zap with no candidates should consume a charge.")
	_expect(Journal.entries.size() == 3
			and Journal.entries[0] == "Aria zapped the Wand of Teleportation."
			and Journal.entries[1]
					== "Aria zapped the Wand of Teleportation, but it had no effect on Goblin."
			and Journal.entries[2] == "Nothing happened.",
			"A target with no candidates should journal no effect then nothing.")

	_setup_world()
	_add_floor_rect(0, 2, 0, 1)
	caster = _make_entity("Aria", Vector2i(0, 0))
	wand = _make_teleport_wand(true, true, 8,
			Helper.SpellTarget.DIRECTION, 4)
	_equip(caster, _main_hand, wand)
	_begin_action(caster)
	Journal.clear()
	_expect(_actions.zap_wand(caster, wand, Vector2i.RIGHT),
			"A teleport zap on an empty ray should succeed.")
	_expect(_actions.has_acted(),
			"An empty-ray teleport zap should spend the turn.")
	_expect(wand.get_charges() == 3,
			"Charge should be consumed when nothing is on the ray.")
	_expect(_board.get_origin(caster) == Vector2i(0, 0),
			"An empty-ray zap should not move the caster.")
	_expect(Journal.entries.size() == 2
			and Journal.entries[0] == "Aria zapped the Wand of Teleportation."
			and Journal.entries[1] == "Nothing happened.",
			"An empty ray should journal the zap then nothing happened.")


func _test_teleport_self() -> void:
	_add_floor_rect(0, 3, 0, 2)
	var caster: Entity = _make_entity("Aria", Vector2i(1, 1))
	var wand: Wand = _make_teleport_wand(true, false, 8,
			Helper.SpellTarget.SELF, 3)
	_equip(caster, _main_hand, wand)
	Journal.speaker = caster
	_begin_action(caster)
	Journal.clear()
	seed(31)
	_expect(_actions.zap_wand(caster, wand, Vector2i.ZERO),
			"A SELF teleport zap should succeed.")
	_expect(_board.get_origin(caster) != Vector2i(1, 1),
			"A SELF teleport should move the caster.")
	_expect(wand.get_charges() == 2,
			"A SELF teleport should consume a charge.")
	_expect(Journal.entries.size() == 2
			and Journal.entries[0] == "Aria zapped the Wand of Teleportation."
			and Journal.entries[1] == "You vanish.",
			"A SELF teleport by the speaker should journal \"You vanish.\"")

	# A DIRECTION wand aimed at the caster's own tile (zero direction)
	# teleports the caster and the teleportable elements sharing the tile.
	_setup_world()
	_add_floor_rect(0, 4, 0, 2)
	caster = _make_entity("Aria", Vector2i(1, 1))
	var sword: Item = _make_ground_item("Sword", Vector2i(1, 1))
	var crate: Crate = _make_crate(Vector2i(1, 1))
	wand = _make_teleport_wand(true, true, 8,
			Helper.SpellTarget.DIRECTION, 4)
	_equip(caster, _main_hand, wand)
	caster.face(Vector2i.LEFT)
	var facing_before: Helper.Facing = caster.facing
	Journal.speaker = caster
	_begin_action(caster)
	Journal.clear()
	seed(31)
	_expect(_actions.zap_wand(caster, wand, Vector2i.ZERO),
			"A DIRECTION teleport aimed at self should succeed.")
	_expect(_actions.has_acted() and wand.get_charges() == 3,
			"A self teleport should spend the turn and a charge.")
	_expect(_board.get_origin(caster) != Vector2i(1, 1),
			"A DIRECTION self teleport should move the caster.")
	_expect(_board.get_origin(sword) != Vector2i(1, 1)
			and _board.get_origin(crate) != Vector2i(1, 1),
			"Teleportable elements on the caster's tile should go along.")
	_expect(caster.facing == facing_before,
			"A self teleport should not change the caster's facing.")
	_expect(Journal.entries.size() == 4
			and Journal.entries[0] == "Aria zapped the Wand of Teleportation."
			and Journal.entries[1] == "You vanish."
			and Journal.entries[2] == "The Sword vanished."
			and Journal.entries[3] == "Crate vanished.",
			"A DIRECTION self teleport should journal the caster and "
			+ "each element leaving the tile.")


func _test_teleport_validation() -> void:
	_add_floor_rect(0, 3, 0, 2)
	var caster: Entity = _make_entity("Aria", Vector2i(0, 0))
	var wand: Wand = _make_teleport_wand(true, true, 8,
			Helper.SpellTarget.DIRECTION, 4)
	_equip(caster, _main_hand, wand)
	_begin_action(caster)
	Journal.clear()
	_expect(_actions.zap_wand(caster, wand, Vector2i.ZERO),
			"A DIRECTION teleport aimed at self should succeed.")
	_expect(_actions.has_acted() and wand.get_charges() == 3,
			"A self teleport should spend the turn and a charge.")
	_expect(_board.get_origin(caster) != Vector2i(0, 0),
			"A self teleport should move the caster off the origin tile.")
	_board.place(caster, Vector2i.ZERO)

	_board.set_terrain(Vector2i(1, 0), _wall_terrain)
	_begin_action(caster)
	Journal.clear()
	_expect(not _actions.zap_wand(caster, wand, Vector2i(1, 1)),
			"A diagonal teleport past a corner wall should be rejected.")
	_expect(not _actions.has_acted() and wand.get_charges() == 3,
			"Corner validation should happen before spending a charge.")
	_expect(Journal.entries.size() == 1
			and Journal.entries[0] == "Nothing happened.",
			"Corner validation should journal nothing happened.")


func _make_floor_layer(layer_name: String) -> TileMapLayer:
	var layer: TileMapLayer = TileMapLayer.new()
	layer.name = layer_name
	var texture: GradientTexture2D = GradientTexture2D.new()
	texture.width = 8
	texture.height = 8
	var source: TileSetAtlasSource = TileSetAtlasSource.new()
	source.texture = texture
	source.texture_region_size = Vector2i(8, 8)
	source.create_tile(Vector2i.ZERO)
	var tileset: TileSet = TileSet.new()
	tileset.add_source(source, 0)
	layer.tile_set = tileset
	return layer


func _add_floor_rect(min_x: int, max_x: int, min_y: int, max_y: int) -> void:
	for x: int in range(min_x, max_x + 1):
		for y: int in range(min_y, max_y + 1):
			var cell: Vector2i = Vector2i(x, y)
			_ground_layer.set_cell(cell, 0, Vector2i.ZERO)
			_board.set_terrain(cell, _floor_terrain)


func _remove_ground_cell(cell: Vector2i) -> void:
	_ground_layer.erase_cell(cell)
	_board.set_terrain(cell, null)


func _add_above_cell(cell: Vector2i) -> void:
	_above_layer.set_cell(cell, 0, Vector2i.ZERO)


func _make_entity(entity_display_name: String, origin: Vector2i,
		entity_tile_size: int = 1) -> Entity:
	var entity: Entity = Entity.new()
	entity.data = _caster_data
	entity.display_name = entity_display_name
	entity.max_hit_points = 50
	entity.hit_points = 50
	entity.walkable = false
	entity.tile_size = entity_tile_size
	_level.add_child(entity)
	_board.place(entity, origin)
	return entity


func _make_ground_item(item_display_name: String, origin: Vector2i) -> Item:
	var item: Item = _make_item(item_display_name)
	_board.place(item, origin)
	return item


func _make_item(item_display_name: String) -> Item:
	var item_data: ItemData = ItemData.new()
	item_data.name = item_display_name
	var item: Item = Item.new()
	item.data = item_data
	_created_bases.append(item)
	return item


func _make_crate(origin: Vector2i) -> Crate:
	var crate: Crate = Crate.new()
	crate.name = "Crate"
	crate.walkable = false
	crate.pushable = true
	_created_bases.append(crate)
	_board.place(crate, origin)
	return crate


func _make_corpse(origin: Vector2i) -> Corpse:
	var corpse: Corpse = Corpse.new()
	corpse.display_name = "Corpse of Goblin"
	_created_bases.append(corpse)
	_board.place(corpse, origin)
	return corpse


func _make_stairs(origin: Vector2i) -> Stairs:
	var stairs: Stairs = Stairs.new()
	stairs.name = "Stairs"
	_created_bases.append(stairs)
	_board.place(stairs, origin)
	return stairs


func _make_pad(origin: Vector2i, destination_pad: TeleportPad) -> TeleportPad:
	var pad: TeleportPad = TeleportPad.new()
	pad.name = "TeleportPad"
	pad.destination = destination_pad
	pad.active = true
	_created_bases.append(pad)
	_board.place(pad, origin)
	return pad


func _make_teleport_wand(teleport_entities: bool, teleport_items: bool,
		range_value: int, effect_target: Helper.SpellTarget,
		initial_charges: int) -> Wand:
	var effect: MysticEffectData = MysticEffectData.new()
	effect.kind = MagicEffectData.Kind.TELEPORT
	effect.target_kind = effect_target
	effect.min_range = range_value
	effect.max_range = range_value
	effect.teleport_entity = teleport_entities
	effect.teleport_item = teleport_items
	var wand_data: WandData = WandData.new()
	wand_data.name = "Wand of Teleportation"
	wand_data.max_charges = 10
	var effects: Array[MysticEffectData] = [effect]
	wand_data.effects = effects
	var wand: Wand = Wand.new()
	wand.data = wand_data
	wand.charges = initial_charges
	_created_bases.append(wand)
	return wand


func _equip(entity: Entity, part: AnatomyData, item: Item) -> void:
	var slot_items: Array = entity.equipment.get(part, [])
	slot_items.append(item)
	entity.equipment[part] = slot_items
	item.is_equipped = true


func _begin_action(actor: Entity) -> void:
	_actions.begin_turn(actor)
	_actions.board = _board


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
