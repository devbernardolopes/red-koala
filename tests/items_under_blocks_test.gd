extends Node

## Items under blocks: a ground item's drawing hides while a block (crate
## or boulder) covers its tile, even under reveal-all, and shows again under
## the normal fog rules once the block moves away or is destroyed. This is
## rendering only; corpses are unaffected.

var failures: PackedStringArray = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_items_under_blocks()
	if failures.is_empty():
		print("Items under blocks tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _test_items_under_blocks() -> void:
	var crate_scene: PackedScene = load(
			"res://scenes/blocks/crate.tscn") as PackedScene
	var boulder_scene: PackedScene = load(
			"res://scenes/blocks/clay_boulder.tscn") as PackedScene
	_expect(crate_scene != null and boulder_scene != null,
			"Crate and boulder scenes should load.")
	if not crate_scene or not boulder_scene:
		return

	var universe: Universe = Universe.new()
	var level: Level = Level.new()
	universe.add_child(level)
	var board: Board = Board.new()
	level.add_child(board)
	level.board = board
	var ground: TileMapLayer = TileMapLayer.new()
	ground.name = "Ground"
	ground.tile_set = load("res://resources/tilesets/terrain.tres") as TileSet
	for x: int in range(-2, 9):
		for y: int in range(-1, 10):
			ground.set_cell(Vector2i(x, y), 0, Vector2i(1, 0))
	level.add_child(ground)
	var fog: FogOfWar = FogOfWar.new()
	fog.name = "FogOfWar"
	level.add_child(fog)
	var fog_full: TileMapLayer = TileMapLayer.new()
	fog_full.name = "FogFull"
	fog_full.tile_set = load("res://resources/tilesets/dungeon_fog.tres") as TileSet
	fog_full.set_cell(Vector2i.ZERO, 0, Vector2i.ZERO)
	fog.add_child(fog_full)

	var player: Entity = _make_entity(level, true)
	board.place(player, Vector2i(0, 0))
	var crate: Crate = crate_scene.instantiate() as Crate
	level.add_child(crate)
	board.place(crate, Vector2i(1, 0))
	var item_a: Item = _make_item(level)
	board.place(item_a, Vector2i(2, 0))
	var item_b: Item = _make_item(level)
	board.place(item_b, Vector2i(3, 0))

	var boulder: Crate = boulder_scene.instantiate() as Crate
	level.add_child(boulder)
	board.place(boulder, Vector2i(1, 2))
	var item_c: Item = _make_item(level)
	board.place(item_c, Vector2i(2, 2))
	var corpse: Corpse = Corpse.new()
	level.add_child(corpse)
	board.place(corpse, Vector2i(2, 2))

	var crate_two: Crate = _make_crate(level)
	board.place(crate_two, Vector2i(1, 4))
	var item_d: Item = _make_item(level)
	board.place(item_d, Vector2i(2, 4))

	var big_crate: Crate = _make_crate(level)
	big_crate.tile_size = 2
	board.place(big_crate, Vector2i(0, 6))
	var item_e: Item = _make_item(level)
	board.place(item_e, Vector2i(1, 7))
	var item_f: Item = _make_item(level)
	board.place(item_f, Vector2i(2, 6))

	universe.party = [player]
	universe.active_level = level
	universe.current_player_entity = player
	fog.setup(level)
	fog.refresh()

	var actions: EntityActions = EntityActions.new()
	actions.perception = Perception.new(board)

	_expect(crate.hides_items_beneath() and boulder.hides_items_beneath()
			and crate_two.hides_items_beneath()
			and not item_a.hides_items_beneath()
			and not player.hides_items_beneath(),
			"Crates and boulders should hide items beneath; items and "
			+ "entities should not.")
	_expect(item_a.visible and item_b.visible and item_c.visible
			and item_d.visible and corpse.visible,
			"Items and the corpse should show before any block covers them.")

	# Push the crate onto item_a: hidden, while the neighbouring item_b
	# beside the block stays visible.
	actions.begin_turn(player)
	_expect(actions.bump(player, Vector2i.RIGHT) and actions.has_acted(),
			"Pushing the crate onto the item should perform and spend.")
	_expect(board.get_origin(crate) == Vector2i(2, 0),
			"The crate should land on the item's tile.")
	_expect(fog._dirty, "Pushing a block onto an item should mark fog dirty.")
	fog.refresh()
	_expect(not item_a.visible and item_b.visible,
			"An item under a pushed crate should hide; its neighbour "
			+ "should stay visible.")

	# Reveal-all does not draw an item under a block.
	fog.set_reveal_all(true)
	_expect(not item_a.visible and item_b.visible,
			"An item under a block should stay hidden with reveal-all.")
	fog.set_reveal_all(false)
	fog.refresh()

	# Push the crate off item_a onto item_b: the first shows again, the
	# second now hides.
	actions.begin_turn(player)
	_expect(actions.bump(player, Vector2i.RIGHT) and actions.has_acted(),
			"Pushing the crate off should perform and spend.")
	_expect(board.get_origin(crate) == Vector2i(3, 0),
			"The crate should move onto the next item's tile.")
	_expect(fog._dirty, "Pushing a block off an item should mark fog dirty.")
	fog.refresh()
	_expect(item_a.visible and not item_b.visible,
			"An item should show again once the block moves off it.")

	# The boulder scene behaves the same, and a corpse under it is
	# unaffected.
	board.place(player, Vector2i(0, 2))
	fog.refresh()
	actions.begin_turn(player)
	_expect(actions.bump(player, Vector2i.RIGHT) and actions.has_acted(),
			"Pushing the boulder onto the item should perform and spend.")
	_expect(board.get_origin(boulder) == Vector2i(2, 2),
			"The boulder should land on the item's tile.")
	fog.refresh()
	_expect(not item_c.visible and corpse.visible,
			"A boulder should hide the item beneath it but not a corpse.")

	# Destroying the block shows the item again.
	board.place(player, Vector2i(0, 4))
	fog.refresh()
	actions.begin_turn(player)
	_expect(actions.bump(player, Vector2i.RIGHT) and actions.has_acted(),
			"Pushing the second crate should perform and spend.")
	fog.refresh()
	_expect(not item_d.visible,
			"The item should hide under the second crate.")
	crate_two.destroy_object()
	_expect(fog._dirty, "Destroying a block should mark fog dirty.")
	fog.refresh()
	_expect(item_d.visible,
			"The item should show again once the crate is destroyed.")

	# A multi-tile block hides every covered cell, and only those.
	board.place(player, Vector2i(0, 5))
	fog.refresh()
	_expect(not item_e.visible and item_f.visible,
			"A 2x2 block should hide the item on a covered cell but not "
			+ "the item just outside its footprint.")

	Journal.speaker = null
	actions.free()
	universe.free()


func _make_entity(the_level: Level, playable: bool) -> Entity:
	var entity: Entity = Entity.new()
	entity.walkable = false
	entity.is_playable = playable
	the_level.add_child(entity)
	return entity


func _make_item(the_level: Level) -> Item:
	var item: Item = Item.new()
	var item_data: ItemData = ItemData.new()
	item_data.name = "Token"
	item_data.id = &"token"
	item.data = item_data
	the_level.add_child(item)
	return item


func _make_crate(the_level: Level) -> Crate:
	var crate: Crate = Crate.new()
	crate.pushable = true
	crate.walkable = false
	the_level.add_child(crate)
	return crate


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
