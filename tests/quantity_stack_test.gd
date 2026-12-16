extends Node

## Quantity stacks (phase 1): only stackable data carries a quantity above
## 1, the active quantity tier follows the amount with the equipped set
## taking precedence, splits/merges conserve copies and stack identity,
## and panel previews draw the active tier. Expectations are derived from
## the authored gold scene/data, never from retunable content values.

var failures: PackedStringArray = []
var _gold_data: ItemData = null
var _gold_scene: PackedScene = null
var _ax_scene: PackedScene = null
var _wand_scene: PackedScene = null
var _created_items: Array[Item] = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_gold_data = load(
			"res://resources/items/currencies/gold_piece.tres") as ItemData
	_gold_scene = load(
			"res://scenes/items/currencies/gold_piece.tscn") as PackedScene
	_ax_scene = load("res://scenes/items/weapons/ax.tscn") as PackedScene
	_wand_scene = load(
			"res://scenes/items/wands/iron_wand.tscn") as PackedScene
	_expect(_gold_data != null and _gold_scene != null and _ax_scene != null
			and _wand_scene != null,
			"Quantity stack test content should load.")
	if _gold_data and _gold_scene and _ax_scene and _wand_scene:
		_expect(_gold_data.stackable,
				"The authored gold data should be stackable.")
		await _test_quantity_clamping_and_masking()
		await _test_tier_selection()
		await _test_equipped_precedence()
		await _test_split_and_merge()
		await _test_weight_and_identity()
		await _test_hud_preview()
		await _test_items_without_tiers()

	for item: Item in _created_items:
		if is_instance_valid(item):
			item.free()
	await get_tree().process_frame
	if failures.is_empty():
		print("Quantity stack tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _test_quantity_clamping_and_masking() -> void:
	var gold: Item = _make_scene_item(_gold_scene)
	add_child(gold)
	await get_tree().process_frame
	_expect(gold.is_stackable(), "Gold should report stackable.")
	_expect(gold.quantity == 1, "A fresh stackable item should hold 1.")

	var changes: Array[int] = [0]
	gold.quantity_changed.connect(func() -> void: changes[0] += 1)
	gold.quantity = 0
	_expect(gold.quantity == 1, "Quantity should clamp up to 1.")
	gold.quantity = -7
	_expect(gold.quantity == 1, "Negative quantity should clamp up to 1.")
	gold.quantity = 14
	_expect(gold.quantity == 14, "A stackable item should keep its amount.")
	gold.quantity = 14
	_expect(changes[0] == 1,
			"quantity_changed should fire once for a real change only.")

	# Assigning before the data arrives must not lose the amount: the
	# getter masks to 1 while the data says non-stackable.
	var late_data: Item = Item.new()
	_created_items.append(late_data)
	late_data.quantity = 7
	_expect(late_data.quantity == 1,
			"A dataless item should mask quantity to 1.")
	late_data.data = _gold_data
	_expect(late_data.quantity == 7,
			"Stackable data should unmask the assigned amount.")
	add_child(late_data)
	await get_tree().process_frame
	_expect(late_data.quantity == 7,
			"The amount should survive entering the tree.")

	# All items stack by default (wands excepted below), even without
	# authored quantity-tier visuals.
	var ax: Item = _make_scene_item(_ax_scene)
	add_child(ax)
	await get_tree().process_frame
	ax.quantity = 9
	_expect(ax.is_stackable() and ax.quantity == 9,
			"A tierless scene item should keep its stacked quantity.")
	var unstackable: Item = Item.new()
	_created_items.append(unstackable)
	var unstackable_data: ItemData = _gold_data.duplicate() as ItemData
	unstackable_data.stackable = false
	unstackable.data = unstackable_data
	unstackable.quantity = 5
	_expect(not unstackable.is_stackable() and unstackable.quantity == 1,
			"Explicitly non-stackable data should mask quantity to 1.")
	var wand: Item = _make_scene_item(_wand_scene)
	add_child(wand)
	await get_tree().process_frame
	wand.quantity = 4
	_expect(not wand.is_stackable() and wand.quantity == 1,
			"A wand should never stack, whatever its data says.")


func _test_tier_selection() -> void:
	var gold: Item = _make_scene_item(_gold_scene)
	add_child(gold)
	await get_tree().process_frame
	var thresholds: Array[int] = _authored_thresholds(gold)
	_expect(not thresholds.is_empty(),
			"The gold scene should author quantity tiers.")
	if thresholds.is_empty():
		return
	_expect(thresholds[0] == 1,
			"The lowest gold tier should cover a single piece.")

	var amounts: Array[int] = []
	for threshold: int in thresholds:
		amounts.append(threshold)
		if threshold > 1:
			amounts.append(threshold - 1)
	amounts.append(thresholds[thresholds.size() - 1] + 12345)
	for amount: int in amounts:
		gold.quantity = amount
		var expected: int = _expected_threshold(amount, thresholds)
		var expected_node: Node2D = _tier_node(gold, expected)
		_expect(expected_node != null and expected_node.visible,
				"Amount %d should show tier %d." % [amount, expected])
		_expect(_visible_threshold(gold, thresholds) == expected,
				"Amount %d should show exactly tier %d." % [amount, expected])
		var tier_polygon: Polygon2D = _tier_polygon(expected_node)
		_expect(gold.polygon == tier_polygon,
				"Amount %d should point the animated polygon at tier %d."
				% [amount, expected])
		var active: Array[Polygon2D] = gold.get_active_polygons()
		_expect(active.size() == 1 and active[0] == tier_polygon,
				"Amount %d should expose tier %d's polygon for previews."
				% [amount, expected])


func _test_equipped_precedence() -> void:
	# Gold has no EquippedVisual: equipped wins only when the slot does not
	# draw regular visuals, and the tier returns afterwards.
	var gold: Item = _make_scene_item(_gold_scene)
	add_child(gold)
	await get_tree().process_frame
	var thresholds: Array[int] = _authored_thresholds(gold)
	var amount: int = thresholds[thresholds.size() - 1]
	gold.quantity = amount
	gold.is_equipped = true
	gold.set_equipped_visual_visible(false)
	_expect(not (gold.get_node("QuantityVisuals") as Node2D).visible,
			"Equipped in a non-drawing slot should hide the tiers.")
	gold.set_equipped_visual_visible(true)
	_expect((gold.get_node("QuantityVisuals") as Node2D).visible
			and _visible_threshold(gold, thresholds) == amount,
			"Equipped in a drawing slot should show the tier without an "
			+ "EquippedVisual.")
	gold.is_equipped = false
	_expect(_visible_threshold(gold, thresholds) == amount,
			"Unequipping should restore the same tier.")

	# A stackable item with an EquippedVisual: the equipped set replaces
	# the tier entirely, while previews keep using the tier.
	var synthetic: Item = _make_synthetic_stack()
	add_child(synthetic)
	await get_tree().process_frame
	synthetic.quantity = 10
	var tier_10: Node2D = synthetic.get_node_or_null("QuantityVisuals/10")
	var equipped_visual: Node2D = synthetic.get_node_or_null("EquippedVisual")
	_expect(tier_10 != null and tier_10.visible and not equipped_visual.visible,
			"A carried tiered item should show its tier, not equipped art.")
	synthetic.is_equipped = true
	synthetic.set_equipped_visual_visible(true)
	_expect(equipped_visual.visible
			and not (synthetic.get_node("QuantityVisuals") as Node2D).visible,
			"Equipped with its own art should replace the tiers.")
	var active: Array[Polygon2D] = synthetic.get_active_polygons()
	_expect(active.size() == 1 and tier_10.is_ancestor_of(active[0]),
			"Previews should keep using the tier while equipped.")
	synthetic.set_equipped_visual_visible(false)
	_expect(not equipped_visual.visible
			and not (synthetic.get_node("QuantityVisuals") as Node2D).visible,
			"A non-drawing slot should hide both visual sets.")
	synthetic.is_equipped = false
	_expect(tier_10.visible and not equipped_visual.visible,
			"Unequipping should restore the tier and hide equipped art.")


func _test_split_and_merge() -> void:
	var gold: Item = _make_scene_item(_gold_scene)
	add_child(gold)
	await get_tree().process_frame
	gold.enchantment_level = 2
	gold.mystic_modifier = Helper.MysticModifier.BLESSED
	gold.mystic_known = true
	var start_amount: int = 100
	gold.quantity = start_amount

	var piece: Item = gold.split(40)
	_expect(piece != null, "A partial split should produce a new item.")
	if piece == null:
		return
	_created_items.append(piece)
	_expect(gold.quantity == start_amount - 40 and piece.quantity == 40,
			"A split should conserve copies between the two stacks.")
	_expect(not piece.is_equipped and piece.get_parent() == null,
			"A split piece should start unequipped and out of the tree.")
	_expect(piece.get_item_data() == gold.get_item_data()
			and piece.enchantment_level == gold.enchantment_level
			and piece.mystic_modifier == gold.mystic_modifier
			and piece.mystic_known == gold.mystic_known,
			"A split piece should share the source stack identity.")
	var thresholds: Array[int] = _authored_thresholds(gold)
	_expect(_visible_threshold(piece, thresholds)
			== _expected_threshold(40, thresholds),
			"A split piece should show its own tier before entering the tree.")

	for invalid: int in [0, -1, gold.quantity, gold.quantity + 1]:
		_expect(gold.split(invalid) == null,
				"Split of %d from %d should be refused."
				% [invalid, gold.quantity])
	_expect(gold.quantity == start_amount - 40 and piece.quantity == 40,
			"Refused splits should change nothing.")

	# Merging respects identity: enchantment is part of it.
	var mismatched: Item = _make_scene_item(_gold_scene)
	mismatched.enchantment_level = 3
	mismatched.mystic_modifier = gold.mystic_modifier
	mismatched.quantity = 15
	_expect(gold.merge_from(mismatched) == 0 and gold.quantity == 60,
			"Different enchantment levels should not merge.")
	mismatched.enchantment_level = gold.enchantment_level
	_expect(gold.merge_from(mismatched) == 15 and gold.quantity == 75
			and mismatched.quantity == 15,
			"Matching stacks should merge, leaving the source for the "
			+ "caller to dispose of.")
	_expect(gold.merge_from(gold) == 0, "A stack should not merge into itself.")

	add_child(piece)
	await get_tree().process_frame
	_expect(_visible_threshold(piece, thresholds)
			== _expected_threshold(40, thresholds),
			"A split piece should keep its tier in the tree.")


func _test_weight_and_identity() -> void:
	var weighted_data: ItemData = _gold_data.duplicate() as ItemData
	weighted_data.weight = 2.5
	var stack: Item = Item.new()
	_created_items.append(stack)
	stack.data = weighted_data
	stack.quantity = 4
	add_child(stack)
	await get_tree().process_frame
	_expect(is_equal_approx(stack.get_total_weight(),
			weighted_data.weight * float(stack.quantity)),
			"Stack weight should be unit weight times quantity.")

	var single: Item = Item.new()
	_created_items.append(single)
	single.data = weighted_data
	add_child(single)
	await get_tree().process_frame
	_expect(is_equal_approx(single.get_total_weight(), weighted_data.weight),
			"A single copy should weigh exactly its unit weight.")

	# Identity ignores quantity but not modifier/enchantment, so merges
	# can never mix different stacks (the rule phase 2 merging relies on).
	var other: Item = _make_scene_item(_gold_scene)
	other.quantity = 99
	_expect(other.is_same_stack_as(other) and other.quantity == 99,
			"Fixture stack should carry its amount.")
	var plain: Item = _make_scene_item(_gold_scene)
	plain.quantity = 2
	_expect(plain.is_same_stack_as(other),
			"Quantity should not be part of stack identity.")
	plain.enchantment_level = other.enchantment_level + 1
	_expect(not plain.is_same_stack_as(other),
			"Enchantment level should be part of stack identity.")
	plain.enchantment_level = other.enchantment_level
	plain.mystic_modifier = Helper.MysticModifier.CURSED
	_expect(not plain.is_same_stack_as(other),
			"Mystic modifier should be part of stack identity.")


func _test_hud_preview() -> void:
	var gold: Item = _make_scene_item(_gold_scene)
	add_child(gold)
	await get_tree().process_frame
	var thresholds: Array[int] = _authored_thresholds(gold)
	if thresholds.is_empty():
		return
	var amount: int = thresholds[thresholds.size() - 1]
	gold.quantity = amount
	var tier_polygon: Polygon2D = _tier_polygon(_tier_node(gold, amount))

	var visual: HudItemVisual = HudItemVisual.new()
	add_child(visual)
	await get_tree().process_frame
	visual.setup(gold)
	_expect(visual._preview != null and visual._preview.get_child_count() == 1,
			"The preview should draw exactly the active tier's polygon.")
	if visual._preview != null and visual._preview.get_child_count() == 1:
		var preview_polygon: Polygon2D = (
				visual._preview.get_child(0) as Polygon2D)
		_expect(preview_polygon != null
				and preview_polygon.texture == tier_polygon.texture,
				"The preview should use tier %d's texture." % amount)
	visual.free()


func _test_items_without_tiers() -> void:
	var ax: Item = _make_scene_item(_ax_scene)
	add_child(ax)
	await get_tree().process_frame
	_expect(ax.get_node_or_null("QuantityVisuals") == null,
			"The ax fixture should author no quantity tiers.")
	var active: Array[Polygon2D] = ax.get_active_polygons()
	_expect(not active.is_empty(),
			"A tierless item should still expose its regular polygons.")
	var uses_equipped: bool = false
	for polygon: Polygon2D in active:
		var cursor: Node = polygon.get_parent()
		while cursor != null and cursor != ax:
			if cursor.name == &"EquippedVisual":
				uses_equipped = true
			cursor = cursor.get_parent()
	_expect(not uses_equipped,
			"A tierless item's active polygons should exclude equipped art.")
	var before: Array[Polygon2D] = ax.get_active_polygons()
	ax.quantity = 5
	_expect(ax.quantity == 5 and ax.get_active_polygons() == before,
			"Quantity on a tierless item should stick without changing "
			+ "its default visuals.")


func _make_synthetic_stack() -> Item:
	var item: Item = Item.new()
	_created_items.append(item)
	item.data = _gold_data
	var root: Node2D = Node2D.new()
	root.name = "QuantityVisuals"
	item.add_child(root)
	for threshold: int in [1, 10]:
		var tier: Node2D = Node2D.new()
		tier.name = str(threshold)
		var tier_polygon: Polygon2D = Polygon2D.new()
		tier_polygon.polygon = PackedVector2Array([
			Vector2(-8, -8), Vector2(8, -8), Vector2(8, 8), Vector2(-8, 8),
		])
		tier.add_child(tier_polygon)
		root.add_child(tier)
	var equipped_visual: Node2D = Node2D.new()
	equipped_visual.name = "EquippedVisual"
	var equipped_polygon: Polygon2D = Polygon2D.new()
	equipped_polygon.polygon = PackedVector2Array([
		Vector2(-4, -4), Vector2(4, -4), Vector2(4, 4), Vector2(-4, 4),
	])
	equipped_visual.add_child(equipped_polygon)
	item.add_child(equipped_visual)
	return item


func _make_scene_item(item_scene: PackedScene) -> Item:
	var item: Item = item_scene.instantiate() as Item
	_created_items.append(item)
	return item


func _authored_thresholds(gold: Item) -> Array[int]:
	var result: Array[int] = []
	var root: Node = gold.get_node_or_null("QuantityVisuals")
	if root == null:
		return result
	for child: Node in root.get_children():
		if String(child.name).is_valid_int():
			result.append(String(child.name).to_int())
	result.sort()
	return result


func _expected_threshold(amount: int, thresholds: Array[int]) -> int:
	var expected: int = -1
	for threshold: int in thresholds:
		if threshold <= amount:
			expected = threshold
	return expected


func _tier_node(gold: Item, threshold: int) -> Node2D:
	if threshold < 0:
		return null
	return gold.get_node_or_null("QuantityVisuals/%d" % threshold) as Node2D


func _visible_threshold(gold: Item, thresholds: Array[int]) -> int:
	var visible_count: int = 0
	var visible_threshold: int = -1
	for threshold: int in thresholds:
		var tier: Node2D = _tier_node(gold, threshold)
		if tier != null and tier.visible:
			visible_count += 1
			visible_threshold = threshold
	if visible_count != 1:
		return -1
	return visible_threshold


func _tier_polygon(tier: Node2D) -> Polygon2D:
	if tier == null:
		return null
	for child: Node in tier.get_children():
		if child is Polygon2D:
			return child as Polygon2D
	return null


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)
