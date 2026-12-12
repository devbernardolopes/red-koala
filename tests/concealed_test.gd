extends Node

## Concealment: [[Base.concealed]] hides non-fog elements directly, while
## items, corpses and entities stay hidden through FogOfWar (party members
## exempt). Reveal restores presentation under the same rules.

class RevealCounter:
	extends Hole

	var revealed_count: int = 0

	func _on_revealed() -> void:
		revealed_count += 1


var failures: PackedStringArray = []
var concealment_events: Array[bool] = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_default_element_concealment()
	_test_fog_managed_concealment()
	if failures.is_empty():
		print("Concealed tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _record_concealment(is_concealed: bool) -> void:
	concealment_events.append(is_concealed)


func _test_default_element_concealment() -> void:
	var hole: RevealCounter = RevealCounter.new()
	hole.concealed_changed.connect(_record_concealment)
	hole.concealed = true
	_expect(not hole.visible, "A concealed hole should hide before ready.")
	hole.concealed = true
	_expect(
			concealment_events == [true],
			"Reassigning the same concealment should not emit again.")
	hole.reveal()
	_expect(
			not hole.concealed and hole.visible,
			"Reveal should unconceal and show a hole immediately.")
	_expect(
			hole.revealed_count == 1,
			"Reveal should run the revealed hook once.")
	hole.reveal()
	_expect(
			hole.revealed_count == 1,
			"Revealing a visible hole should not run the hook again.")
	hole.toggle_concealment(true)
	_expect(
			concealment_events == [true, false, true],
			"Concealment changes should emit in order.")
	_expect(not hole.visible, "toggle_concealment should hide again.")

	var pad: TeleportPad = TeleportPad.new()
	pad.toggle_light(true)
	_expect(
			is_instance_valid(pad.light) and pad.light.enabled,
			"A lit pad should shine while unconcealed.")
	pad.concealed = true
	_expect(
			not pad.light.enabled,
			"A concealed pad's light should not shine.")
	pad.toggle_light(true)
	_expect(
			not pad.light.enabled,
			"Requesting light while concealed should stay dark.")
	pad.reveal()
	_expect(
			pad.light.enabled,
			"Revealing should restore the requested light.")
	pad.concealed = true
	add_child(pad)
	_expect(
			not pad.visible,
			"Concealment should survive entering the tree.")
	pad.reveal()
	_expect(
			pad.visible,
			"Reveal in the tree should show the pad.")
	pad.free()
	hole.free()

	var level_scene: PackedScene = load(
			"res://scenes/levels/level_01.tscn") as PackedScene
	_expect(level_scene != null, "Level 01 should load.")
	if level_scene:
		var authored_level: Node = level_scene.instantiate()
		var circular_hole: Node2D = authored_level.get_node_or_null(
				"Decals/CircularHole") as Node2D
		var concealed_circular_hole: Node2D = authored_level.get_node_or_null(
				"Decals/CircularHole2") as Node2D
		var deep_hole: Node2D = authored_level.get_node_or_null(
				"Decals/DeepHole") as Node2D
		var concealed_deep_hole: Node2D = authored_level.get_node_or_null(
				"Decals/DeepHole2") as Node2D
		_expect(
				circular_hole != null and circular_hole.visible
				and deep_hole != null and deep_hole.visible,
				"Unconcealed authored holes should be drawn.")
		_expect(
				concealed_circular_hole != null
				and not concealed_circular_hole.visible
				and concealed_deep_hole != null
				and not concealed_deep_hole.visible,
				"Authored concealed holes should not be drawn in play.")
		authored_level.free()


func _test_fog_managed_concealment() -> void:
	var universe: Universe = Universe.new()
	var level: Level = Level.new()
	universe.add_child(level)
	var board: Board = Board.new()
	level.add_child(board)
	level.board = board
	var ground: TileMapLayer = TileMapLayer.new()
	ground.name = "Ground"
	ground.tile_set = load("res://resources/tilesets/terrain.tres") as TileSet
	for x: int in range(-1, 6):
		for y: int in range(-1, 3):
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
	board.place(player, Vector2i.ZERO)
	var monster: Entity = _make_entity(level, false)
	board.place(monster, Vector2i.RIGHT)
	var item: Item = _make_item(level)
	board.place(item, Vector2i(2, 0))
	var corpse: Corpse = Corpse.new()
	var corpse_visual: CorpseVisual = CorpseVisual.new()
	corpse.add_child(corpse_visual)
	corpse.corpse_visual = corpse_visual
	level.add_child(corpse)
	board.place(corpse, Vector2i(3, 0))

	universe.party = [player]
	universe.active_level = level
	universe.current_player_entity = player
	fog.setup(level)
	fog.refresh()

	_expect(
			monster.visible and item.visible and corpse.visible
			and corpse_visual.visible,
			"Lit elements should show before concealment.")

	item.concealed = true
	_expect(fog._dirty, "Item concealment should mark the fog dirty.")
	fog.refresh()
	fog._dirty = false
	_expect(not item.visible, "A concealed item should hide through fog.")
	item.reveal()
	fog.refresh()
	_expect(item.visible, "Revealing an item in sight should show it again.")

	monster.concealed = true
	_expect(fog._dirty, "Entity concealment should mark the fog dirty.")
	fog.refresh()
	fog._dirty = false
	_expect(not monster.visible, "A concealed monster should hide through fog.")
	monster.reveal()
	fog.refresh()
	_expect(monster.visible, "Revealing a monster in sight should show it.")

	player.concealed = true
	fog.refresh()
	_expect(
			player.visible,
			"A concealed party member should never hide from its party.")
	player.reveal()
	fog.refresh()

	corpse.concealed = true
	_expect(fog._dirty, "Corpse concealment should mark the fog dirty.")
	fog.refresh()
	fog._dirty = false
	_expect(
			not corpse.visible and not corpse_visual.visible,
			"A concealed corpse and its visual should hide through fog.")
	corpse.reveal()
	fog.refresh()
	_expect(
			corpse.visible and corpse_visual.visible,
			"Revealing a corpse in sight should show it and its visual.")

	# Elements registered after fog setup get the same wiring.
	var late_item: Item = _make_item(level)
	board.place(late_item, Vector2i(0, 1))
	fog.refresh()
	_expect(late_item.visible, "A late-registered lit item should show.")
	late_item.concealed = true
	_expect(
			fog._dirty,
			"Late-registered item concealment should mark the fog dirty.")
	fog.refresh()
	_expect(not late_item.visible, "A concealed late item should hide.")

	# Concealed items stay out of the ground listing even if forced visible.
	item.concealed = true
	item.visible = true
	_expect(
			universe._visible_items_at(Vector2i(2, 0)).is_empty(),
			"The ground panel should not list concealed items.")
	item.reveal()
	item.visible = true
	_expect(
			universe._visible_items_at(Vector2i(2, 0)).has(item),
			"The ground panel should list a revealed item.")

	Journal.speaker = null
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
	item.data = item_data
	the_level.add_child(item)
	return item


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
