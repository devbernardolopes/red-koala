extends Node

var failures: PackedStringArray = []

var _universe: Universe = null
var _level: Level = null
var _board: Board = null
var _system: VolatileSystem = null
var _fog: FogOfWar = null
var _floor: TerrainData = null
var _healing_scroll: ScrollData = null
var _blank_paper: ScrollData = null
var _player: Entity = null
var _inventory_changes: int = 0


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_setup_world()
	# First, while no other blanking volatile exists to consume rolls.
	_test_single_roll()
	_test_ground_conversion_and_merge()
	_test_inventory_conversion_and_merge()
	_test_rate()
	_test_never_reconverts_and_non_scrolls()
	Journal.speaker = null
	_universe.free()
	if failures.is_empty():
		print("Steam scroll tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _setup_world() -> void:
	_floor = load("res://resources/terrain/dungeon_floor.tres") as TerrainData
	_healing_scroll = load(
			"res://resources/items/scrolls/scroll_of_healing.tres") as ScrollData
	_blank_paper = load(
			"res://resources/items/scrolls/scroll_of_blank_paper.tres") as ScrollData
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
	_fog = FogOfWar.new()
	_fog.name = "FogOfWar"
	_level.add_child(_fog)
	var fog_full: TileMapLayer = TileMapLayer.new()
	fog_full.name = "FogFull"
	fog_full.tile_set = load("res://resources/tilesets/dungeon_fog.tres") as TileSet
	fog_full.set_cell(Vector2i.ZERO, 0, Vector2i.ZERO)
	_fog.add_child(fog_full)
	_level.ensure_references()
	_system = VolatileSystem.new()
	_universe.add_child(_system)
	_system.setup(_universe)
	_universe.volatile_system = _system
	_system.connect_board(_board)
	_player = _make_entity(Vector2i.ZERO, true)
	_player.inventory_changed.connect(
			func() -> void: _inventory_changes += 1)
	_fog.setup(_level)
	_fog.refresh()


func _test_ground_conversion_and_merge() -> void:
	_expect(_healing_scroll != null and _blank_paper != null,
			"Scroll fixtures should load.")
	# Cursed stack of 5 beside a cursed blank stack of 2: whole stack
	# converts and merges (2 + 5), keeping the modifier.
	var cell: Vector2i = Vector2i(2, 2)
	_make_ground_item(cell, _healing_scroll, 5,
			Helper.MysticModifier.CURSED, true)
	_make_ground_item(cell, _blank_paper, 2,
			Helper.MysticModifier.CURSED, false)
	_system.spawn(_level, cell, _make_steam(1.0))
	Journal.clear()
	_system.tick_round()
	var blanks: Array[Item] = _items_at(cell, _blank_paper)
	_expect(blanks.size() == 1 and blanks[0].quantity == 7
			and blanks[0].mystic_modifier == Helper.MysticModifier.CURSED,
			"A ground stack should convert whole and merge with the "
			+ "same-modifier blank stack (got %d stacks)." % blanks.size())
	_expect(_items_at(cell, _healing_scroll).is_empty(),
			"The converted scroll stack should be gone from the ground.")
	_expect(Journal.entries.has("The scroll turns blank in the steam."),
			"A visible ground conversion should journal (got %s)."
			% str(Journal.entries))
	# A blessed blank stack must not absorb a cursed conversion.
	var split_cell: Vector2i = Vector2i(3, 2)
	_make_ground_item(split_cell, _healing_scroll, 3,
			Helper.MysticModifier.CURSED, false)
	_make_ground_item(split_cell, _blank_paper, 1,
			Helper.MysticModifier.BLESSED, false)
	_system.spawn(_level, split_cell, _make_steam(1.0))
	_system.tick_round()
	var split_blanks: Array[Item] = _items_at(split_cell, _blank_paper)
	_expect(split_blanks.size() == 2,
			"Blank stacks of a different modifier should not merge (got %d)."
			% split_blanks.size())
	# Unmerged conversion preserves quantity, modifier and known state.
	var known_cell: Vector2i = Vector2i(4, 2)
	_make_ground_item(known_cell, _healing_scroll, 4,
			Helper.MysticModifier.BLESSED, true)
	_system.spawn(_level, known_cell, _make_steam(1.0))
	_system.tick_round()
	var known_blanks: Array[Item] = _items_at(known_cell, _blank_paper)
	_expect(known_blanks.size() == 1 and known_blanks[0].quantity == 4
			and known_blanks[0].mystic_modifier == Helper.MysticModifier.BLESSED
			and known_blanks[0].mystic_known,
			"An unmerged conversion should keep quantity, modifier and "
			+ "known state.")


func _test_inventory_conversion_and_merge() -> void:
	# The player stands in Steam with a blessed stack of 3 beside a
	# blessed blank stack of 1.
	var scroll: Item = _make_inventory_item(_player, _healing_scroll, 3,
			Helper.MysticModifier.BLESSED, true)
	_make_inventory_item(_player, _blank_paper, 1,
			Helper.MysticModifier.BLESSED, false)
	_system.spawn(_level, Vector2i.ZERO, _make_steam(1.0))
	var changes_before: int = _inventory_changes
	Journal.clear()
	_system.tick_round()
	_expect(not _player.inventory.has(scroll),
			"The carried scroll stack should be replaced in inventory.")
	var blanks: Array[Item] = []
	for item: Item in _player.inventory:
		if item.get_item_data() == _blank_paper \
				and item.mystic_modifier == Helper.MysticModifier.BLESSED:
			blanks.append(item)
	_expect(blanks.size() == 1 and blanks[0].quantity == 4,
			"Inventory conversion should merge into the matching blank "
			+ "stack (got %d stacks)." % blanks.size())
	# (Known state is preserved on the replacement stack itself; a
	# merge keeps the target stack's state, like normal stacking.
	# The unmerged case is checked in the ground test below.)
	_expect(_inventory_changes > changes_before,
			"Inventory conversion should emit inventory_changed.")
	_expect(Journal.entries.has("Your scrolls turn blank in the steam."),
			"A playable owner's conversion should journal (got %s)."
			% str(Journal.entries))
	# A CPU entity's scrolls convert silently.
	var cpu: Entity = _make_entity(Vector2i(5, 4), false)
	_make_inventory_item(cpu, _healing_scroll, 2,
			Helper.MysticModifier.NONE, false)
	_system.spawn(_level, Vector2i(5, 4), _make_steam(1.0))
	Journal.clear()
	_system.tick_round()
	var cpu_converted: bool = cpu.inventory.size() == 1 \
			and cpu.inventory[0].get_item_data() == _blank_paper
	_expect(cpu_converted, "A CPU entity's scroll should convert too.")
	_expect(not Journal.entries.has("Your scrolls turn blank in the steam."),
			"A CPU conversion should be silent.")


func _test_rate() -> void:
	# Rate: chance 0.05 over many ticks, resetting each conversion.
	var cell: Vector2i = Vector2i(7, 4)
	_system.spawn(_level, cell, _make_steam(0.05))
	_make_ground_item(cell, _healing_scroll, 1,
			Helper.MysticModifier.NONE, false)
	Dice.seed_rng(777)
	var conversions: int = 0
	var rounds: int = 2000
	for _round: int in rounds:
		_system.tick_round()
		var blanks_now: Array[Item] = _items_at(cell, _blank_paper)
		if not blanks_now.is_empty():
			conversions += 1
			for blank: Item in blanks_now:
				_board.unregister(blank)
				blank.queue_free()
			_make_ground_item(cell, _healing_scroll, 1,
					Helper.MysticModifier.NONE, false)
	var rate: float = float(conversions) / float(rounds)
	_expect(rate >= 0.03 and rate <= 0.07,
			"Chance 0.05 should convert near 5%% of rounds (got %.3f)."
			% rate)


## One roll per stack per tick even when the carrier covers two
## Steam cells: pick a seed whose first roll fails at 0.5 but whose
## second would succeed, then verify no conversion happened.
func _test_single_roll() -> void:
	var big: Entity = _make_entity(Vector2i(8, 4), false, 2)
	_make_inventory_item(big, _healing_scroll, 1,
			Helper.MysticModifier.NONE, false)
	_system.spawn(_level, Vector2i(8, 4), _make_steam(0.5))
	_system.spawn(_level, Vector2i(9, 4), _make_steam(0.5))
	var seed_found: int = _find_single_roll_seed()
	_expect(seed_found > 0, "A single-roll seed should exist.")
	Dice.seed_rng(seed_found)
	_system.tick_round()
	_expect(big.inventory.size() == 1
			and big.inventory[0].get_item_data() == _healing_scroll,
			"A stack covered by two Steam cells should roll only once.")


func _test_never_reconverts_and_non_scrolls() -> void:
	var cell: Vector2i = Vector2i(2, 6)
	var blank: Item = _make_ground_item(cell, _blank_paper, 2,
			Helper.MysticModifier.NONE, false)
	var plain_item: Item = _make_ground_item(cell, null, 1,
			Helper.MysticModifier.NONE, false)
	_system.spawn(_level, cell, _make_steam(1.0))
	for _round: int in 3:
		_system.tick_round()
	_expect(_board.get_elements_at(cell).has(blank)
			and blank.get_item_data() == _blank_paper
			and blank.quantity == 2,
			"Blank paper should never reconvert.")
	_expect(_board.get_elements_at(cell).has(plain_item),
			"Non-scroll items should be untouched by Steam.")
	# Scrolls outside Steam never change.
	var calm_cell: Vector2i = Vector2i(3, 6)
	var calm: Item = _make_ground_item(calm_cell, _healing_scroll, 1,
			Helper.MysticModifier.NONE, false)
	_system.tick_round()
	_expect(_board.get_elements_at(calm_cell).has(calm)
			and calm.get_item_data() == _healing_scroll,
			"Scrolls outside Steam should not change.")


## A seed whose first randf is >= 0.5 and second is < 0.5, so a
## double roll would convert where a single roll must not.
func _find_single_roll_seed() -> int:
	for seed_value: int in range(1, 10000):
		var reference: RandomNumberGenerator = RandomNumberGenerator.new()
		reference.seed = seed_value
		var first: float = reference.randf()
		var second: float = reference.randf()
		if first >= 0.5 and second < 0.5:
			return seed_value
	return -1


## An authored-style Steam whose blanking chance is test-controlled
## and which never expires, so ticks only exercise blanking.
func _make_steam(chance: float) -> VolatileData:
	var data: VolatileData = VolatileData.new()
	data.id = &"test_steam"
	data.name = "Test Steam"
	data.scene = load("res://scenes/volatiles/steam.tscn") as PackedScene
	data.layer = VolatileData.Layer.OVERHEAD
	data.stack_mode = VolatileData.StackMode.REFRESH
	data.perennial = true
	var effect: ScrollBlankingEffect = ScrollBlankingEffect.new()
	effect.chance = chance
	data.item_effects = [effect]
	return data


func _make_entity(cell: Vector2i, playable: bool, tile_size: int = 1) -> Entity:
	var entity: Entity = Entity.new()
	entity.walkable = false
	entity.tile_size = tile_size
	entity.is_playable = playable
	entity.max_hit_points = 50
	entity.hit_points = 50
	_level.add_child(entity)
	_board.place(entity, cell)
	if playable:
		_player = entity
		_universe.party = [entity]
		_universe.active_level = _level
		_universe.current_player_entity = entity
		Journal.speaker = entity
	return entity


func _make_ground_item(cell: Vector2i, scroll: ScrollData, quantity: int,
		modifier: Helper.MysticModifier, known: bool) -> Item:
	var item: Item = Item.new()
	if scroll:
		item.data = scroll
	else:
		var plain_data: ItemData = ItemData.new()
		plain_data.name = "Plain Token"
		item.data = plain_data
	item.quantity = quantity
	item.mystic_modifier = modifier
	item.mystic_known = known
	_level.add_child(item)
	_board.place(item, cell)
	return item


func _make_inventory_item(owner: Entity, scroll: ScrollData, quantity: int,
		modifier: Helper.MysticModifier, known: bool) -> Item:
	var item: Item = Item.new()
	item.data = scroll
	item.quantity = quantity
	item.mystic_modifier = modifier
	item.mystic_known = known
	owner.add_child(item)
	owner.inventory.append(item)
	owner._connect_item(item)
	return item


func _items_at(cell: Vector2i, data: ScrollData) -> Array[Item]:
	var result: Array[Item] = []
	for element: Base in _board.get_elements_at(cell):
		if element is Item and (element as Item).get_item_data() == data:
			result.append(element as Item)
	return result


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
