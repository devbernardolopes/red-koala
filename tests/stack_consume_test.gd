extends Node

## Stack consumption (phase 4): every item stacks by default (wands stay
## unique), and using a stack consumes one copy -- drinking, reading,
## firing ammo and throwing split or decrement a single copy, and
## enchanting rolls per copy so only destroyed copies leave the stack.

var failures: PackedStringArray = []
var _healing_data: ConsumableData = null
var _flask_scene: PackedScene = null
var _scroll_scene: PackedScene = null
var _ax_scene: PackedScene = null
var _bow_scene: PackedScene = null
var _arrow_scene: PackedScene = null
var _main_hand: AnatomyData = null
var _offhand: AnatomyData = null
var _quiver: AnatomyData = null
var _literacy: SkillData = null
var _level: Level = null
var _board: Board = null
var _actions: EntityActions = null
var _tile_counter: int = 0


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_healing_data = load(
			"res://resources/items/potions/potion_of_healing.tres"
			) as ConsumableData
	_flask_scene = load(
			"res://scenes/items/tools/glass_flask.tscn") as PackedScene
	_scroll_scene = load(
			"res://scenes/items/scrolls/scroll_of_healing.tscn") as PackedScene
	_ax_scene = load("res://scenes/items/weapons/ax.tscn") as PackedScene
	_bow_scene = load("res://scenes/items/weapons/bow.tscn") as PackedScene
	_arrow_scene = load(
			"res://scenes/items/weapons/arrow.tscn") as PackedScene
	_main_hand = load(
			"res://resources/bodyparts/shared/main_hand.tres") as AnatomyData
	_offhand = load(
			"res://resources/bodyparts/shared/offhand.tres") as AnatomyData
	_quiver = load(
			"res://resources/bodyparts/shared/quiver.tres") as AnatomyData
	_literacy = load("res://resources/skills/literacy.tres") as SkillData
	_expect(_healing_data != null and _flask_scene != null
			and _scroll_scene != null and _ax_scene != null
			and _bow_scene != null and _arrow_scene != null
			and _main_hand != null and _offhand != null and _quiver != null
			and _literacy != null,
			"Stack consumption test content should load.")
	if (_healing_data and _flask_scene and _scroll_scene and _ax_scene
			and _bow_scene and _arrow_scene and _main_hand and _offhand
			and _quiver and _literacy):
		_level = Level.new()
		add_child(_level)
		_board = Board.new()
		_level.add_child(_board)
		_level.board = _board
		_actions = EntityActions.new()
		_actions.perception = Perception.new(_board)
		await _test_take_merges_tierless_items()
		await _test_drink_stacked_potions()
		await _test_read_stacked_scroll()
		await _test_fire_ranged_splits_ammo()
		await _test_throw_splits_flask()
		await _test_enchant_stack_copies()
	if failures.is_empty():
		print("Stack consumption tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _test_take_merges_tierless_items() -> void:
	var actor: Entity = _make_actor()
	await get_tree().process_frame
	var first: Item = _make_ground_item(_ax_scene, _next_tile(), 2)
	_expect(actor.take_quantity(first, 2) == 2 and first.quantity == 2,
			"A tierless stackable item should take as a stack.")
	var second: Item = _make_ground_item(_ax_scene, _next_tile(), 3)
	_expect(actor.take_quantity(second, 3) == 3 and first.quantity == 5,
			"A second tierless stack should merge into the carried one.")
	await get_tree().process_frame
	_expect(_inventory_items(actor, first.get_item_data()).size() == 1
			and not is_instance_valid(second),
			"Tierless merging should leave one carried stack node.")


func _test_drink_stacked_potions() -> void:
	var actor: Entity = _make_actor()
	await get_tree().process_frame
	var flask: GlassFlask = _make_flask(2)
	actor.inventory = [flask]
	_expect(actor.drink(flask) and flask.quantity == 1
			and flask.liquid_amount == 100 and flask.data == _healing_data,
			"Drinking one stacked potion should leave a full potion.")
	_expect(actor.drink(flask) and flask.quantity == 1
			and flask.liquid_amount == 0 and flask.data == null
			and actor.inventory.has(flask),
			"Drinking the last stacked potion should leave the empty flask.")


func _test_read_stacked_scroll() -> void:
	var actor: Entity = _make_actor()
	actor.skills[_literacy] = 0
	await get_tree().process_frame
	var scroll: Item = _scroll_scene.instantiate() as Item
	scroll.quantity = 2
	_level.add_child(scroll)
	_level.remove_child(scroll)
	actor.inventory = [scroll]
	_actions.begin_turn(actor)
	_expect(_actions.read(actor, scroll) and scroll.quantity == 1
			and actor.inventory.has(scroll),
			"Reading one stacked scroll should keep the other carried.")
	_actions.begin_turn(actor)
	_expect(_actions.read(actor, scroll),
			"Reading the last stacked scroll should succeed.")
	await get_tree().process_frame
	_expect(not is_instance_valid(scroll) and actor.inventory.is_empty(),
			"The last scroll copy should be consumed by its read.")


func _test_fire_ranged_splits_ammo() -> void:
	var actor: Entity = _make_actor(10, [_main_hand, _offhand, _quiver])
	await get_tree().process_frame
	var bow: Item = _bow_scene.instantiate() as Item
	var arrow: Item = _arrow_scene.instantiate() as Item
	arrow.quantity = 3
	actor.inventory = [bow, arrow]
	_expect(actor.equip(bow) == Entity.EquipResult.EQUIPPED
			and actor.equip(arrow) == Entity.EquipResult.EQUIPPED,
			"Bow and arrow stack should both equip.")
	var tile: Vector2i = _next_tile()
	_board.place(actor, tile)
	_actions.begin_turn(actor)
	_expect(_actions.fire_ranged(actor, Vector2i.RIGHT),
			"Firing a stacked quiver should succeed.")
	_expect(arrow.quantity == 2 and arrow.is_equipped
			and actor.get_equipped_items_in_slot(_quiver).has(arrow),
			"Firing should leave the equipped stack with one less arrow.")
	var arrow_data: WeaponData = arrow.data as WeaponData
	if not arrow_data.gets_destroyed:
		var landing: Vector2i = tile + Vector2i.RIGHT * arrow_data.max_distance
		var landed: Array[Item] = []
		for element: Base in _board.get_elements_at(landing):
			if element is Item and (element as Item).data == arrow.data:
				landed.append(element as Item)
		_expect(landed.size() == 1 and landed[0] != arrow
				and landed[0].quantity == 1,
				"The fired arrow should land as its own single copy.")


func _test_throw_splits_flask() -> void:
	var actor: Entity = _make_actor(40)
	await get_tree().process_frame
	var flask: GlassFlask = _make_flask(3)
	actor.inventory = [flask]
	var tile: Vector2i = _next_tile()
	_board.place(actor, tile)
	_actions.begin_turn(actor)
	_expect(_actions.throw_item(actor, flask, tile + Vector2i(2, 0)),
			"Throwing a stacked flask should succeed.")
	# Strength 40 breaks thrown flasks certainly, so the thrown copy is
	# gone while the carried stack keeps the rest.
	_expect(flask.quantity == 2 and actor.inventory.has(flask),
			"Throwing should split off one flask and keep the stack.")
	await get_tree().process_frame
	var ground_flasks: int = 0
	for element: Base in _board.get_elements_at(tile + Vector2i(2, 0)):
		if element is GlassFlask:
			ground_flasks += 1
	_expect(ground_flasks == 0,
			"The certain-break thrown flask should not land intact.")


func _test_enchant_stack_copies() -> void:
	var actor: Entity = _make_actor()
	await get_tree().process_frame
	var ax_data: ItemData = (_ax_scene.instantiate() as Item).get_item_data()
	_expect(ax_data != null, "The ax fixture should carry item data.")
	if ax_data == null:
		return

	var stack: Item = _ax_scene.instantiate() as Item
	stack.quantity = 3
	actor.inventory = [stack]
	var success: Enchanting.EnchantResult = Enchanting.apply(
			actor, [stack], 1, RandomNumberGenerator.new())
	_expect(stack.enchantment_level == 1 and stack.quantity == 3
			and success.enchanted_copies == 3
			and success.destroyed_copies == 0
			and int(success.final_levels.get(stack, -1)) == 1,
			"A safe enchant should raise the whole stack together.")

	# Certain destruction: enough steps that every copy must fail.
	var doomed: Item = _ax_scene.instantiate() as Item
	doomed.quantity = 3
	doomed.enchantment_level = ax_data.max_enchantment
	actor.inventory = [doomed]
	var failure: Enchanting.EnchantResult = Enchanting.apply(
			actor, [doomed], 10, RandomNumberGenerator.new())
	_expect(failure.destroyed_copies == 3 and failure.enchanted_copies == 0
			and failure.destroyed.has(doomed) and failure.damage > 0,
			"Certain-failure steps should destroy every stacked copy.")
	await get_tree().process_frame
	_expect(not is_instance_valid(doomed) and actor.inventory.is_empty(),
			"A fully destroyed stack should leave the inventory cleanly.")

	# Partial destruction: search a seed whose mirrored rolls destroy
	# exactly one of three copies over two risky steps.
	var partial_seed: int = _find_partial_enchant_seed(ax_data.max_enchantment)
	_expect(partial_seed >= 0, "A partial-destruction seed should exist.")
	if partial_seed < 0:
		return
	var partial: Item = _ax_scene.instantiate() as Item
	partial.quantity = 3
	partial.enchantment_level = ax_data.max_enchantment
	actor.inventory = [partial]
	var partial_rng: RandomNumberGenerator = RandomNumberGenerator.new()
	partial_rng.seed = partial_seed
	var partial_result: Enchanting.EnchantResult = Enchanting.apply(
			actor, [partial], 2, partial_rng)
	_expect(partial_result.destroyed_copies == 1
			and partial_result.enchanted_copies == 2
			and partial.quantity == 2
			and partial.enchantment_level == ax_data.max_enchantment + 2,
			"A partial failure should enchant survivors and lose one copy.")


## Mirrors [Enchanting.apply]'s draw order for one stack node so the test
## can pick a seed with a known partial outcome; returns -1 if none exist.
func _find_partial_enchant_seed(max_level: int) -> int:
	for seed: int in range(500):
		var rng: RandomNumberGenerator = RandomNumberGenerator.new()
		rng.seed = seed
		var destroyed: int = 0
		for _copy_index: int in 3:
			var level_before: int = max_level
			for _step: int in 2:
				var target: int = level_before + 1
				var chance: float = clampf(
						0.1 * float(target - max_level), 0.0, 1.0)
				if chance > 0.0 and rng.randf() < chance:
					for _die: int in level_before:
						rng.randi_range(1, Enchanting.EXPLOSION_SIDES)
					destroyed += 1
					break
				level_before = target
		if destroyed == 1:
			return seed
	return -1


func _make_actor(strength: int = 10,
		extra_parts: Array[AnatomyData] = []) -> Entity:
	var actor: Entity = Entity.new()
	actor.name = "Bryn"
	actor.walkable = false
	actor.is_playable = true
	var part: AnatomyData = AnatomyData.new()
	part.id = &"test_part"
	part.can_take_items = true
	part.can_throw_items = true
	part.can_see = true
	var anatomy: Array[AnatomyData] = [part]
	anatomy.append_array(extra_parts)
	var body: BodyData = BodyData.new()
	body.anatomy = anatomy
	var race: RaceData = RaceData.new()
	race.body = body
	# Uncapped scores clamp at HARD_MAX 30 in Entity, so raise the test
	# race caps to let the STR 40 flask thrower really break certainly.
	race.ability_caps = AbilityScores.new()
	for code: StringName in AbilityScores.CODES:
		race.ability_caps.set_score(code, 50)
	var abilities: AbilityScores = AbilityScores.new()
	abilities.strength = strength
	var entity_data: EntityData = EntityData.new()
	entity_data.race = race
	entity_data.base_abilities = abilities
	actor.data = entity_data
	_level.add_child(actor)
	return actor


func _make_flask(amount: int) -> GlassFlask:
	var flask: GlassFlask = _flask_scene.instantiate() as GlassFlask
	flask.set_liquid(_healing_data)
	flask.quantity = amount
	_level.add_child(flask)
	_level.remove_child(flask)
	return flask


func _make_ground_item(item_scene: PackedScene, tile: Vector2i,
		amount: int) -> Item:
	var item: Item = item_scene.instantiate() as Item
	item.quantity = amount
	_level.add_child(item)
	_board.place(item, tile)
	return item


func _inventory_items(actor: Entity, item_data: ItemData) -> Array[Item]:
	var result: Array[Item] = []
	for item: Item in actor.inventory:
		if is_instance_valid(item) and item.get_item_data() == item_data:
			result.append(item)
	return result


func _next_tile() -> Vector2i:
	_tile_counter += 1
	return Vector2i(_tile_counter * 4, 0)


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)
