extends Node

var failures: PackedStringArray = []

var _universe: Universe = null
var _level: Level = null
var _board: Board = null
var _system: VolatileSystem = null
var _fog: FogOfWar = null
var _floor: TerrainData = null
var _lava: TerrainData = null
var _blaze: VolatileData = null
var _paper: MaterialData = null
var _iron: MaterialData = null
var _fire: ResistanceData = null
var _player: Entity = null


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_setup_world()
	_test_paper_stack_burns()
	_test_steel_dagger_survives()
	_test_corpse_burns()
	_test_flammable_only_and_weak_only()
	_test_blaze_cap()
	_test_lava_cell()
	_test_arrival_and_tick_sweep()
	_test_inventory_untouched()
	_test_journal_gating()
	Journal.speaker = null
	_universe.free()
	if failures.is_empty():
		print("Burning item tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _setup_world() -> void:
	_floor = load("res://resources/terrain/dungeon_floor.tres") as TerrainData
	_lava = load("res://resources/terrain/lava.tres") as TerrainData
	_blaze = load("res://resources/volatiles/blaze.tres") as VolatileData
	_paper = load("res://resources/materials/paper.tres") as MaterialData
	_iron = load("res://resources/materials/iron.tres") as MaterialData
	_fire = load("res://resources/resistances/fire.tres") as ResistanceData
	_universe = Universe.new()
	_level = Level.new()
	_universe.add_child(_level)
	_board = Board.new()
	_board.name = "Board"
	_level.add_child(_board)
	_level.board = _board
	var ground: TileMapLayer = TileMapLayer.new()
	ground.name = "Ground"
	ground.tile_set = load("res://resources/tilesets/terrain.tres") as TileSet
	for x: int in range(-2, 12):
		for y: int in range(-2, 8):
			ground.set_cell(Vector2i(x, y), 0, Vector2i(1, 0))
			_board.set_terrain(Vector2i(x, y), _floor)
	_level.add_child(ground)
	_level.ensure_references()
	_system = VolatileSystem.new()
	_universe.add_child(_system)
	_system.setup(_universe)
	_universe.volatile_system = _system
	_system.connect_board(_board)
	_player = _make_entity(Vector2i.ZERO, true)


func _test_paper_stack_burns() -> void:
	var cell: Vector2i = Vector2i(2, 2)
	var stack: Item = _make_item(cell, _paper, 5, "Paper Scroll")
	_expect(Burning.is_burnable(stack) and Burning.is_flammable(stack),
			"Paper should be burnable and flammable.")
	# Spawning the Blaze burns the whole stack and leaves one more Blaze.
	_system.spawn(_level, cell, _blaze)
	_expect(not _board.get_elements_at(cell).has(stack as Base),
			"A paper stack (qty 5) on a Blaze cell should be destroyed whole.")
	_expect(_blaze_count(cell) == 2,
			"A flammable stack should leave exactly one new Blaze (got %d)."
			% _blaze_count(cell))


func _test_steel_dagger_survives() -> void:
	var cell: Vector2i = Vector2i(3, 2)
	var dagger: Item = _make_item(cell, _iron, 1, "Iron Dagger")
	_system.spawn(_level, cell, _blaze)
	_system.tick_round()
	_expect(_board.get_elements_at(cell).has(dagger as Base),
			"A non-burnable iron dagger should survive a Blaze cell.")
	_expect(not Burning.is_burnable(dagger),
			"Iron should not be burnable.")


func _test_corpse_burns() -> void:
	var cell: Vector2i = Vector2i(4, 2)
	var corpse: Corpse = Corpse.new()
	corpse.display_name = "Corpse of Goblin"
	_level.add_child(corpse)
	_board.place(corpse, cell)
	var before: int = _blaze_count(cell)
	_system.spawn(_level, cell, _blaze)
	_expect(not _board.get_elements_at(cell).has(corpse as Base),
			"A flesh corpse on a Blaze cell should burn.")
	_expect(_blaze_count(cell) == before + 2,
			"A burning flesh corpse should leave one Blaze beyond the spawned one.")


func _test_flammable_only_and_weak_only() -> void:
	var flammable_only: MaterialData = MaterialData.new()
	flammable_only.id = &"test_flammable"
	flammable_only.flammable = true
	var cell_a: Vector2i = Vector2i(5, 2)
	var item_a: Item = _make_item(cell_a, flammable_only, 2, "Flammable Thing")
	_system.spawn(_level, cell_a, _blaze)
	_expect(not _board.get_elements_at(cell_a).has(item_a as Base)
			and _blaze_count(cell_a) == 2,
			"A flammable-only item should burn and leave a Blaze.")

	var weak_only: MaterialData = MaterialData.new()
	weak_only.id = &"test_fire_weak"
	weak_only.flammable = false
	weak_only.weakness = [_fire]
	var cell_b: Vector2i = Vector2i(6, 2)
	var item_b: Item = _make_item(cell_b, weak_only, 2, "Fire-Weak Thing")
	_expect(Burning.is_burnable(item_b) and not Burning.is_flammable(item_b),
			"A fire-weak-only item should be burnable but not flammable.")
	_system.spawn(_level, cell_b, _blaze)
	_expect(not _board.get_elements_at(cell_b).has(item_b as Base)
			and _blaze_count(cell_b) == 1,
			"A fire-weak-only item should burn without leaving a Blaze.")


func _test_blaze_cap() -> void:
	var cell: Vector2i = Vector2i(7, 2)
	var items: Array[Item] = []
	for index: int in 5:
		items.append(_make_item(cell, _paper, 1, "Paper Scrap %d" % index))
	_system.spawn(_level, cell, _blaze)
	var remaining: int = 0
	for item: Item in items:
		if _board.get_elements_at(cell).has(item as Base):
			remaining += 1
	_expect(remaining == 0,
			"All five flammable stacks should burn (got %d left)." % remaining)
	_expect(_blaze_count(cell) == 3,
			"Blaze count should cap at 3 (got %d)." % _blaze_count(cell))


func _test_lava_cell() -> void:
	var cell: Vector2i = Vector2i(8, 2)
	_board.set_terrain(cell, _lava)
	var item: Item = _make_item(cell, _paper, 3, "Paper on Lava")
	# Arrival on lava burns at once (registration hook), leaving a Blaze.
	_expect(not _board.get_elements_at(cell).has(item as Base),
			"A flammable item arriving on lava should burn immediately.")
	_expect(_blaze_count(cell) == 1,
			"A flammable item on lava should leave a Blaze on the lava.")


func _test_arrival_and_tick_sweep() -> void:
	# Arrival: an item placed onto an existing Blaze burns on arrival.
	var cell: Vector2i = Vector2i(9, 2)
	_system.spawn(_level, cell, _blaze)
	var late: Item = _make_item(cell, _paper, 1, "Late Paper")
	_expect(not _board.get_elements_at(cell).has(late as Base),
			"An item arriving on a Blaze cell should burn on arrival.")
	# Tick sweep: terrain turns to lava under a resting item.
	var sweep_cell: Vector2i = Vector2i(2, 4)
	var resting: Item = _make_item(sweep_cell, _iron, 1, "Resting Iron")
	_board.set_terrain(sweep_cell, _floor)
	_board.set_terrain(sweep_cell, _lava)
	_system.tick_round()
	# Iron is not burnable; use a paper item for the sweep itself.
	_expect(_board.get_elements_at(sweep_cell).has(resting as Base),
			"Non-burnable iron should survive the lava tick sweep.")
	var sweep_paper: Item = _make_item(Vector2i(3, 4), _paper, 1,
			"Sweep Paper")
	_board.set_terrain(Vector2i(3, 4), _lava)
	_system.tick_round()
	_expect(not _board.get_elements_at(Vector2i(3, 4)).has(sweep_paper as Base),
			"The round sweep should burn items resting on lava.")


func _test_inventory_untouched() -> void:
	var held: Item = Item.new()
	var held_data: ItemData = ItemData.new()
	held_data.name = "Carried Paper"
	held_data.material = _paper
	held.data = held_data
	held.quantity = 4
	_player.inventory.append(held)
	var cell: Vector2i = Vector2i(1, 0)
	_system.spawn(_level, cell, _blaze)
	_board.move_element(_player, cell)
	_system.apply_round_effects(_player)
	_system.tick_round()
	_expect(_player.inventory.has(held),
			"Inventory items should not burn in v1.")


func _test_journal_gating() -> void:
	_fog = FogOfWar.new()
	_fog.name = "FogOfWar"
	_level.add_child(_fog)
	var fog_full: TileMapLayer = TileMapLayer.new()
	fog_full.name = "FogFull"
	fog_full.tile_set = load("res://resources/tilesets/dungeon_fog.tres") as TileSet
	fog_full.set_cell(Vector2i.ZERO, 0, Vector2i.ZERO)
	_fog.add_child(fog_full)
	_level.fog_of_war = _fog
	_board.move_element(_player, Vector2i.ZERO)
	_fog.setup(_level)
	_fog.refresh()
	Journal.clear()
	Journal.speaker = _player
	var near_cell: Vector2i = Vector2i(1, 2)
	_make_item(near_cell, _paper, 1, "Paper Scroll")
	_system.spawn(_level, near_cell, _blaze)
	_expect(Journal.entries.has("The Paper Scroll burns up."),
			"A visible burning stack should journal (got %s)."
			% str(Journal.entries))
	Journal.clear()
	var far_cell: Vector2i = Vector2i(10, 6)
	_make_item(far_cell, _paper, 1, "Far Paper")
	_system.spawn(_level, far_cell, _blaze)
	_expect(not Journal.entries.has("The Far Paper burns up."),
			"A burning stack outside sight should not journal.")


func _make_entity(cell: Vector2i, playable: bool) -> Entity:
	var entity: Entity = Entity.new()
	entity.walkable = false
	entity.is_playable = playable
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


func _make_item(cell: Vector2i, material: MaterialData, quantity: int,
		display_name: String) -> Item:
	var item: Item = Item.new()
	var item_data: ItemData = ItemData.new()
	item_data.name = display_name
	item_data.material = material
	item.data = item_data
	item.quantity = quantity
	_level.add_child(item)
	_board.place(item, cell)
	return item


func _blaze_count(cell: Vector2i) -> int:
	var count: int = 0
	for volatile: Volatile in _board.get_volatiles_at(cell):
		var data: VolatileData = volatile.get_volatile_data()
		if data and data.id == &"blaze":
			count += 1
	return count


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
