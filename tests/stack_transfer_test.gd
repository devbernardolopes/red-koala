extends Node

## Stack transfers (phase 2): taking merges stackable copies into one
## carried stack (and can split partially), dropping splits partially and
## merges into matching ground piles, and HUD rows/journal/weight count
## copies rather than nodes. Expectations derive from the authored gold
## data/scene and each fixture's own quantities.

var failures: PackedStringArray = []
var _gold_data: ItemData = null
var _gold_scene: PackedScene = null
var _ax_data: ItemData = null
var _purse: AnatomyData = null
var _level: Level = null
var _board: Board = null
var _actions: EntityActions = null
var _tile_counter: int = 0


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_gold_data = load(
			"res://resources/items/currencies/gold_piece.tres") as ItemData
	_gold_scene = load(
			"res://scenes/items/currencies/gold_piece.tscn") as PackedScene
	_ax_data = load(
			"res://resources/items/weapons/ax.tres") as ItemData
	_purse = load(
			"res://resources/bodyparts/shared/purse.tres") as AnatomyData
	_expect(_gold_data != null and _gold_scene != null and _ax_data != null
			and _purse != null,
			"Stack transfer test content should load.")
	if _gold_data and _gold_scene and _ax_data and _purse:
		_level = Level.new()
		add_child(_level)
		_board = Board.new()
		_level.add_child(_board)
		_level.board = _board
		_actions = EntityActions.new()
		_actions.perception = Perception.new(_board)
		await _test_entity_take_quantity()
		await _test_take_items_merges()
		await _test_carried_weight()
		await _test_take_amount()
		await _test_drop_partial_and_whole()
		await _test_drop_identity_mismatch()
		await _test_drop_cursed_refused()
		await _test_death_drops_merge()
		await _test_hud_rows()
	if failures.is_empty():
		print("Stack transfer tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _test_entity_take_quantity() -> void:
	var actor: Entity = _make_actor()
	await get_tree().process_frame

	# Whole take with nothing carried moves the source node itself.
	var whole: Item = _make_gold(_next_tile(), 10)
	_expect(actor.take_quantity(whole, 10) == 10
			and actor.inventory.has(whole) and whole.quantity == 10
			and whole.get_parent() == null,
			"A whole take without a match should move the source node.")
	actor.inventory.clear()
	whole.free()

	# Partial take without a match splits; the ground node keeps the rest.
	var partial_source: Item = _make_gold(_next_tile(), 10)
	var ground_tile: Vector2i = _board.get_origin(partial_source)
	_expect(actor.take_quantity(partial_source, 4) == 4
			and partial_source.quantity == 6
			and partial_source.get_parent() == _level,
			"A partial take should leave the remainder on the ground.")
	var carried_pieces: Array[Item] = _inventory_gold(actor, [])
	_expect(carried_pieces.size() == 1 and carried_pieces[0] != partial_source
			and carried_pieces[0].quantity == 4,
			"A partial take should carry one split piece of 4.")
	_expect(_board.get_elements_at(ground_tile).has(partial_source),
			"The ground remainder should stay registered.")

	# Whole take into a matching carried stack merges and frees the source.
	var carried: Item = carried_pieces[0]
	var merge_source: Item = _make_gold(_next_tile(), 7)
	_expect(actor.take_quantity(merge_source, 7) == 7
			and carried.quantity == 11 and merge_source.get_parent() == null,
			"A whole take into a match should merge quantities.")
	await get_tree().process_frame
	_expect(not is_instance_valid(merge_source),
			"A fully merged source should be freed.")

	# Partial take into a match adjusts both stacks in place.
	var partial_merge: Item = _make_gold(_next_tile(), 10)
	_expect(actor.take_quantity(partial_merge, 3) == 3
			and carried.quantity == 14 and partial_merge.quantity == 7
			and partial_merge.get_parent() == _level,
			"A partial take into a match should move only the amount.")

	# A different enchantment level is a different stack: no merge.
	var mismatched: Item = _make_gold(_next_tile(), 5)
	mismatched.enchantment_level = 1
	_expect(actor.take_quantity(mismatched, 5) == 5
			and carried.quantity == 14
			and actor.inventory.has(mismatched),
			"Different enchantment should carry as its own stack.")

	# Non-stackable items move whole, node and all.
	var ax: Item = Item.new()
	ax.data = _ax_data
	_level.add_child(ax)
	_expect(actor.take_quantity(ax, 1) == 1 and actor.inventory.has(ax),
			"A non-stackable take should move the node itself.")


func _test_take_items_merges() -> void:
	var actor: Entity = _make_actor()
	await get_tree().process_frame
	var first: Item = _make_gold(_next_tile(), 2)
	var second: Item = _make_gold(_next_tile(), 3)
	var transferred: Array[Item] = actor.take_items([first, second])
	await get_tree().process_frame
	var gold: Array[Item] = _inventory_gold(actor, [])
	_expect(transferred.size() == 2 and gold.size() == 1
			and gold[0].quantity == 5,
			"take_items over two piles should land as one stack of 5.")


func _test_carried_weight() -> void:
	var actor: Entity = _make_actor()
	await get_tree().process_frame
	var weighted: ItemData = _gold_data.duplicate() as ItemData
	weighted.weight = 2.0
	var stack: Item = Item.new()
	stack.data = weighted
	stack.quantity = 4
	actor.inventory = [stack]
	_expect(is_equal_approx(actor.get_carried_weight(),
			weighted.weight * 4.0),
			"Carried weight should count every copy in the stack.")


func _test_take_amount() -> void:
	var actor: Entity = _make_actor()
	var tile: Vector2i = _next_tile()
	_board.place(actor, tile)
	await get_tree().process_frame
	var ground: Item = _make_gold(tile, 100)
	Journal.clear()
	Journal.speaker = actor
	_actions.begin_turn(actor)
	_expect(_actions.take_amount(actor, ground, 30),
			"A partial take should succeed.")
	_expect(_actions.has_acted() and ground.quantity == 70
			and _board.get_elements_at(tile).has(ground),
			"A partial take should spend the turn and leave 70 behind.")
	var carried: Array[Item] = _inventory_gold(actor, [])
	_expect(carried.size() == 1 and carried[0].quantity == 30
			and carried[0] != ground,
			"A partial take should carry a split stack of 30.")
	_expect(_journal_has("took") and _journal_has("x 30"),
			"The journal should report the amount taken.")

	# Taking the rest merges into the carried stack and clears the tile.
	Journal.clear()
	_actions.begin_turn(actor)
	_expect(_actions.take_amount(actor, ground, 70)
			and carried[0].quantity == 100,
			"Taking the remainder should merge into the carried stack.")
	await get_tree().process_frame
	_expect(not is_instance_valid(ground) and _ground_gold(tile).is_empty(),
			"A fully taken ground stack should leave the board.")

	# Zero is refused free; an amount past the stack takes it whole.
	var excess: Item = _make_gold(tile, 10)
	_actions.begin_turn(actor)
	_expect(not _actions.take_amount(actor, excess, 0)
			and not _actions.has_acted() and excess.quantity == 10,
			"Taking zero should be refused without spending the turn.")
	_actions.begin_turn(actor)
	_expect(_actions.take_amount(actor, excess, 999)
			and carried[0].quantity == 110,
			"Taking past the stack should take (and merge) it whole.")
	await get_tree().process_frame
	_expect(not is_instance_valid(excess),
			"An over-taken ground stack should merge away.")


func _test_drop_partial_and_whole() -> void:
	var actor: Entity = _make_actor()
	var tile: Vector2i = _next_tile()
	_board.place(actor, tile)
	await get_tree().process_frame
	var pile: Item = _make_gold(tile, 8)
	var carried: Item = _make_carried_gold(100)
	actor.inventory = [carried]
	Journal.clear()
	Journal.speaker = actor
	_actions.begin_turn(actor)
	_expect(_actions.drop(actor, carried, 50),
			"A partial drop should succeed.")
	_expect(carried.quantity == 50 and actor.inventory.has(carried),
			"A partial drop should keep the remainder carried.")
	await get_tree().process_frame
	_expect(pile.quantity == 58
			and _ground_gold(tile).size() == 1,
			"A partial drop should merge into the ground pile.")
	_expect(_journal_has("dropped") and _journal_has("x 50"),
			"The journal should report the amount dropped.")

	# Dropping the whole stack merges the rest into the same pile.
	Journal.clear()
	_actions.begin_turn(actor)
	_expect(_actions.drop(actor, carried) and not actor.inventory.has(carried),
			"A whole drop should leave the inventory.")
	await get_tree().process_frame
	_expect(pile.quantity == 108 and _ground_gold(tile).size() == 1,
			"A whole drop should merge into the ground pile.")
	_expect(_journal_has("x 50"),
			"The journal should report the whole-stack amount.")

	# Zero is refused free; a partial drop with no pile lands its own node.
	var lone: Item = _make_carried_gold(33)
	actor.inventory = [lone]
	_actions.begin_turn(actor)
	_expect(not _actions.drop(actor, lone, 0) and not _actions.has_acted()
			and lone.quantity == 33 and actor.inventory.has(lone),
			"Dropping zero should be refused without spending the turn.")
	var empty_tile: Vector2i = _next_tile()
	_board.place(actor, empty_tile)
	_actions.begin_turn(actor)
	_expect(_actions.drop(actor, lone, 20) and lone.quantity == 13,
			"A partial drop onto an empty tile should split off 20.")
	var landed: Array[Item] = _ground_gold(empty_tile)
	_expect(landed.size() == 1 and landed[0].quantity == 20
			and landed[0] != lone,
			"The split piece should land as its own ground stack.")


func _test_drop_identity_mismatch() -> void:
	var actor: Entity = _make_actor()
	var tile: Vector2i = _next_tile()
	_board.place(actor, tile)
	await get_tree().process_frame
	var pile: Item = _make_gold(tile, 8)
	var carried: Item = _make_carried_gold(50)
	carried.enchantment_level = 1
	actor.inventory = [carried]
	_actions.begin_turn(actor)
	_expect(_actions.drop(actor, carried),
			"Dropping a differing stack should still succeed.")
	await get_tree().process_frame
	_expect(pile.quantity == 8 and _ground_gold(tile).size() == 2,
			"Different enchantment should land beside the pile, not merge.")


func _test_drop_cursed_refused() -> void:
	var actor: Entity = _make_actor([_purse])
	await get_tree().process_frame
	var gold: Item = _make_carried_gold(10)
	actor.inventory = [gold]
	gold.mystic_modifier = Helper.MysticModifier.CURSED
	_expect(actor.equip(gold) == Entity.EquipResult.EQUIPPED,
			"The cursed fixture should equip into the purse.")
	_actions.begin_turn(actor)
	_expect(not _actions.drop(actor, gold, 1) and not _actions.has_acted()
			and gold.quantity == 10 and actor.inventory.has(gold),
			"Dropping part of a cursed equipped stack should be refused.")


func _test_death_drops_merge() -> void:
	var actor: Entity = _make_actor()
	var tile: Vector2i = _next_tile()
	_board.place(actor, tile)
	await get_tree().process_frame
	var pile: Item = _make_gold(tile, 3)
	var carried: Item = _make_carried_gold(7)
	actor.inventory = [carried]
	_actions.drop_all_on_death(actor)
	await get_tree().process_frame
	_expect(pile.quantity == 10 and _ground_gold(tile).size() == 1
			and actor.inventory.is_empty(),
			"Death drops should merge into the ground pile.")


func _test_hud_rows() -> void:
	var weighted: ItemData = _gold_data.duplicate() as ItemData
	weighted.weight = 0.5
	var stack: Item = Item.new()
	stack.data = weighted
	stack.quantity = 14
	var groups: Array[Dictionary] = HudItemRows.group_items([stack], [], false)
	_expect(groups.size() == 1, "One stack node should group as one row.")
	var row: Dictionary = HudItemRows.make_group_row(groups[0])
	_expect(String(row.get("suffix", "")) == "×14",
			"A stack row suffix should count copies, not nodes.")
	_expect(is_equal_approx(float(row.get("weight", -1.0)),
			weighted.weight * 14.0),
			"A stack row weight should count every copy.")
	var equipped_row: Dictionary = HudItemRows.make_equipped_row(
			stack, "Purse", [stack])
	_expect(String(equipped_row.get("suffix", "")) == "×14",
			"An equipped stack row should also count copies.")


func _make_actor(extra_parts: Array[AnatomyData] = []) -> Entity:
	var actor: Entity = Entity.new()
	actor.name = "Bryn"
	actor.walkable = false
	actor.is_playable = true
	var part: AnatomyData = AnatomyData.new()
	part.id = &"test_part"
	part.can_take_items = true
	part.can_throw_items = true
	var anatomy: Array[AnatomyData] = [part]
	anatomy.append_array(extra_parts)
	var body: BodyData = BodyData.new()
	body.anatomy = anatomy
	var race: RaceData = RaceData.new()
	race.body = body
	var abilities: AbilityScores = AbilityScores.new()
	abilities.strength = 10
	var entity_data: EntityData = EntityData.new()
	entity_data.race = race
	entity_data.base_abilities = abilities
	entity_data.race = race
	actor.data = entity_data
	_level.add_child(actor)
	return actor


func _make_gold(tile: Vector2i, amount: int) -> Item:
	var gold: Item = _gold_scene.instantiate() as Item
	gold.quantity = amount
	_level.add_child(gold)
	_board.place(gold, tile)
	return gold


## A carried (parentless, board-free) gold stack, as real takes leave them.
func _make_carried_gold(amount: int) -> Item:
	var gold: Item = _gold_scene.instantiate() as Item
	gold.quantity = amount
	_level.add_child(gold)
	_level.remove_child(gold)
	return gold


func _inventory_gold(actor: Entity, excluding: Array[Item]) -> Array[Item]:
	var result: Array[Item] = []
	for item: Item in actor.inventory:
		if (is_instance_valid(item) and item.is_stackable()
				and not excluding.has(item)):
			result.append(item)
	return result


func _ground_gold(tile: Vector2i) -> Array[Item]:
	var result: Array[Item] = []
	for element: Base in _board.get_elements_at(tile):
		if element is Item and (element as Item).is_stackable():
			result.append(element as Item)
	return result


func _next_tile() -> Vector2i:
	_tile_counter += 1
	return Vector2i(_tile_counter * 4, 0)


func _journal_has(text: String) -> bool:
	for entry: String in Journal.entries:
		if entry.to_lower().contains(text.to_lower()):
			return true
	return false


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)
