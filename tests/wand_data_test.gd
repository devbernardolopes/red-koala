extends Node

var failures: PackedStringArray = []
var _charges_changed_count: int = 0


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	var healing_data: WandData = load(
			"res://resources/items/wands/wand_of_healing.tres") as WandData
	var teleport_data: WandData = load(
			"res://resources/items/wands/wand_of_teleportation.tres") as WandData
	var fireball_data: WandData = load(
			"res://resources/items/wands/wand_of_fireball.tres") as WandData
	var lightning_data: WandData = load(
			"res://resources/items/wands/wand_of_lightning.tres") as WandData
	_expect(healing_data != null, "Wand of Healing data should load.")
	_expect(teleport_data != null, "Wand of Teleportation data should load.")
	_expect(fireball_data != null, "Wand of Fireball data should load.")
	_expect(lightning_data != null, "Wand of Lightning data should load.")

	if healing_data:
		_expect(healing_data.effects.size() == 3,
				"Wand of Healing should have three effects.")
		_expect_effect_for(healing_data, Helper.MysticModifier.CURSED,
				Helper.MysticModifier.CURSED, 1, 2, "Healing cursed")
		_expect_effect_for(healing_data, Helper.MysticModifier.NONE,
				Helper.MysticModifier.NONE, 2, 4, "Healing none")
		_expect_effect_for(healing_data, Helper.MysticModifier.BLESSED,
				Helper.MysticModifier.BLESSED, 3, 6, "Healing blessed")
		_expect_kind(healing_data, MagicEffectData.Kind.HEALING,
				"Wand of Healing")
		for effect: MysticEffectData in healing_data.effects:
			if effect:
				_expect(effect.get_target_kind() == Helper.SpellTarget.SELF,
						"Healing effects should target SELF.")
	if teleport_data:
		_expect(teleport_data.effects.size() == 1,
				"Wand of Teleportation should have one effect.")
		_expect_effect_for(teleport_data, Helper.MysticModifier.CURSED,
				Helper.MysticModifier.NONE, 0, 0, "Teleportation cursed")
		_expect_effect_for(teleport_data, Helper.MysticModifier.NONE,
				Helper.MysticModifier.NONE, 0, 0, "Teleportation none")
		_expect_effect_for(teleport_data, Helper.MysticModifier.BLESSED,
				Helper.MysticModifier.NONE, 0, 0, "Teleportation blessed")
		var cursed_teleport: MysticEffectData = teleport_data.get_effect_for(
				Helper.MysticModifier.CURSED)
		var blessed_teleport: MysticEffectData = teleport_data.get_effect_for(
				Helper.MysticModifier.BLESSED)
		_expect(cursed_teleport != null and cursed_teleport == blessed_teleport,
				"Teleportation should fall back to its single effect.")
		_expect_kind(teleport_data, MagicEffectData.Kind.TELEPORT,
				"Wand of Teleportation")
	if fireball_data:
		_expect(fireball_data.effects.size() == 3,
				"Wand of Fireball should have three effects.")
		_expect_effect_for(fireball_data, Helper.MysticModifier.CURSED,
				Helper.MysticModifier.CURSED, 4, 4, "Fireball cursed")
		_expect_effect_for(fireball_data, Helper.MysticModifier.NONE,
				Helper.MysticModifier.NONE, 6, 4, "Fireball none")
		_expect_effect_for(fireball_data, Helper.MysticModifier.BLESSED,
				Helper.MysticModifier.BLESSED, 8, 4, "Fireball blessed")
		_expect_kind(fireball_data, MagicEffectData.Kind.DAMAGE,
				"Wand of Fireball")
	if lightning_data:
		_expect(lightning_data.effects.size() == 3,
				"Wand of Lightning should have three effects.")
		_expect_effect_for(lightning_data, Helper.MysticModifier.CURSED,
				Helper.MysticModifier.CURSED, 5, 2, "Lightning cursed")
		_expect_effect_for(lightning_data, Helper.MysticModifier.NONE,
				Helper.MysticModifier.NONE, 6, 2, "Lightning none")
		_expect_effect_for(lightning_data, Helper.MysticModifier.BLESSED,
				Helper.MysticModifier.BLESSED, 7, 2, "Lightning blessed")
		_expect_kind(lightning_data, MagicEffectData.Kind.DAMAGE,
				"Wand of Lightning")
		for effect: MysticEffectData in lightning_data.effects:
			_expect(effect != null and effect.reflectable
					and effect.get_target_kind()
							== Helper.SpellTarget.DIRECTION,
					"Every Lightning effect should be reflectable.")

	for wand_data: WandData in [
			healing_data, teleport_data, fireball_data, lightning_data]:
		if wand_data:
			for effect: MysticEffectData in wand_data.effects:
				if effect:
					_check_roll_bounds(effect)
					_check_roll_range_bounds(effect)

	var synthetic_healing: MysticEffectData = MysticEffectData.new()
	synthetic_healing.kind = MagicEffectData.Kind.HEALING
	synthetic_healing.target_kind = Helper.SpellTarget.DIRECTION
	_expect(synthetic_healing.get_kind() == MagicEffectData.Kind.HEALING,
			"A healing effect should be HEALING.")
	_expect(synthetic_healing.get_target_kind() == Helper.SpellTarget.SELF,
			"Healing should target SELF even when authored as DIRECTION.")
	var synthetic_empty: MysticEffectData = MysticEffectData.new()
	_expect(synthetic_empty.get_kind() == MagicEffectData.Kind.NONE,
			"An effect with no kind condition should be NONE.")
	_expect(synthetic_empty.roll() == 0,
			"Rolling with no dice should return 0.")
	synthetic_empty.dice = 3
	_expect(synthetic_empty.roll() == 0,
			"Rolling with no sides should return 0.")
	var reversed_range: MysticEffectData = MysticEffectData.new()
	reversed_range.min_range = 8
	reversed_range.max_range = 3
	_check_roll_range_bounds(reversed_range)

	var fallback_data: WandData = WandData.new()
	var fallback_effect: MysticEffectData = MysticEffectData.new()
	fallback_effect.mystic_modifier = Helper.MysticModifier.BLESSED
	var fallback_effects: Array[MysticEffectData] = []
	fallback_effects.append(null)
	fallback_effects.append(fallback_effect)
	fallback_data.effects = fallback_effects
	_expect(fallback_data.get_effect_for(Helper.MysticModifier.BLESSED)
			== fallback_effect,
			"get_effect_for should skip null entries and find an exact match.")
	_expect(fallback_data.get_effect_for(Helper.MysticModifier.CURSED) == null,
			"get_effect_for should return null without an exact or NONE match.")

	_test_wand_items(healing_data)
	_test_transient_effects()

	if failures.is_empty():
		print("Wand data tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _test_wand_items(healing_data: WandData) -> void:
	var sentinel_wand: Wand = Wand.new()
	sentinel_wand.data = healing_data
	_expect(sentinel_wand.charges == -1,
			"A new wand should start with the uninitialised sentinel.")
	_expect(sentinel_wand.get_charges() == healing_data.max_charges,
			"The sentinel should resolve to WandData.max_charges.")
	_expect(sentinel_wand.charges == healing_data.max_charges,
			"Resolving charges should cache the sentinel value.")
	_expect(sentinel_wand.get_display_name() == "Wand of Healing",
			"A wand's display name should stay unchanged.")
	_expect(sentinel_wand.get_panel_name() == "Wand of Healing",
			"An unused wand's panel name should have no charge suffix.")
	_charges_changed_count = 0
	sentinel_wand.charges_changed.connect(_on_wand_charges_changed)
	_expect(sentinel_wand.has_charges(), "A full wand should have charges.")
	_expect(sentinel_wand.consume_charge(),
			"Consuming a charge from a full wand should succeed.")
	_expect(sentinel_wand.get_charges() == healing_data.max_charges - 1,
			"Consuming a charge should decrement the count.")
	_expect(sentinel_wand.has_been_used,
			"Consuming a charge should mark the wand used.")
	_expect(_charges_changed_count == 1,
			"Consuming a charge should emit charges_changed once.")
	_expect(sentinel_wand.get_panel_name()
			== "Wand of Healing (%d)" % (healing_data.max_charges - 1),
			"A used wand's panel name should show its remaining charges.")

	var explicit_wand: Wand = Wand.new()
	explicit_wand.data = healing_data
	explicit_wand.charges = 3
	_expect(explicit_wand.get_charges() == 3,
			"An explicit charge count should be kept.")

	var plain_data: ItemData = ItemData.new()
	plain_data.name = "Plain Wand"
	var plain_wand: Wand = Wand.new()
	plain_wand.data = plain_data
	_expect(plain_wand.get_charges() == 10,
			"A wand without WandData should fall back to 10 charges.")

	var empty_wand: Wand = Wand.new()
	empty_wand.data = healing_data
	empty_wand.charges = 0
	_charges_changed_count = 0
	empty_wand.charges_changed.connect(_on_wand_charges_changed)
	_expect(not empty_wand.has_charges(),
			"An empty wand should report no charges.")
	_expect(not empty_wand.consume_charge(),
			"Consuming a charge from an empty wand should fail.")
	_expect(empty_wand.get_charges() == 0,
			"A failed consume should not change the charge count.")
	_expect(not empty_wand.has_been_used,
			"A failed consume should not mark the wand used.")
	_expect(_charges_changed_count == 0,
			"A failed consume should not emit charges_changed.")
	_expect(empty_wand.get_panel_name() == "Wand of Healing",
			"An untried empty wand should have no charge suffix.")
	empty_wand.mark_used()
	_expect(empty_wand.has_been_used,
			"mark_used should mark the wand used.")
	_expect(_charges_changed_count == 1,
			"mark_used should emit charges_changed when it changes state.")
	_expect(empty_wand.get_panel_name() == "Wand of Healing (0)",
			"A tried empty wand should show \"(0)\" in its panel name.")
	empty_wand.mark_used()
	_expect(_charges_changed_count == 1,
			"mark_used should not emit again when already used.")

	var other_wand: Wand = Wand.new()
	other_wand.data = healing_data
	_expect(not sentinel_wand.is_same_stack_as(other_wand),
			"Two wands of the same data should not stack.")
	_expect(not other_wand.is_same_stack_as(sentinel_wand),
			"Wands should not stack in either direction.")
	_expect(sentinel_wand.is_same_stack_as(sentinel_wand),
			"A wand should be the same stack only as itself.")

	sentinel_wand.free()
	explicit_wand.free()
	plain_wand.free()
	empty_wand.free()
	other_wand.free()


func _test_transient_effects() -> void:
	var quickness: PropertyData = _make_property(&"quickness", "Quickness")
	var granting_effect: TransientEffectData = _make_transient(
			[quickness], 3)
	var entity: Entity = Entity.new()
	var effects: Array[TransientEffectData] = [granting_effect]
	_expect(entity.apply_transient_effects(effects),
			"A property-granting effect should apply.")
	_expect(entity.active_transient_effects.size() == 1,
			"apply_transient_effects should append one entry.")
	if entity.active_transient_effects.size() == 1:
		var entry: Dictionary = entity.active_transient_effects[0]
		_expect(entry.get("effect") == granting_effect,
				"The appended entry should hold the applied effect.")
		_expect(int(entry.get("turns_remaining", 0)) == 3,
				"The appended entry should use the rolled duration.")
		_expect(bool(entry.get("fresh", false)),
				"The appended entry should start fresh.")

	var twin_effect: TransientEffectData = _make_transient([quickness], 3)
	_expect(entity.apply_transient_effects([twin_effect]),
			"A distinct effect granting the same property should apply.")
	_expect(entity.active_transient_effects.size() == 1
			and int(entity.active_transient_effects[0].get(
					"turns_remaining", 0)) == 6,
			"Same-property effects should consolidate into one entry "
			+ "with summed turns.")
	var property_sources: Array[Dictionary] = entity.get_property_sources()
	var quickness_turns: PackedInt32Array = []
	for source: Dictionary in property_sources:
		if (source["property"] as PropertyData).id == &"quickness":
			quickness_turns = source["turns_remaining"]
	_expect(quickness_turns.size() == 1 and quickness_turns[0] == 6,
			"Property sources should report the consolidated duration "
			+ "as a single turns value.")

	var null_entity: Entity = Entity.new()
	var with_null: Array[TransientEffectData] = []
	with_null.append(null)
	with_null.append(granting_effect)
	_expect(null_entity.apply_transient_effects(with_null),
			"apply_transient_effects should skip null entries.")
	_expect(null_entity.active_transient_effects.size() == 1,
			"Null entries should not append active effects.")

	var non_granting: TransientEffectData = _make_transient([], 3)
	var empty_entity: Entity = Entity.new()
	_expect(not empty_entity.apply_transient_effects([non_granting]),
			"An effect granting nothing should not apply.")
	_expect(empty_entity.active_transient_effects.is_empty(),
			"A non-granting effect should not append an entry.")

	var innate: PropertyData = _make_property(&"innate_gift", "Innate Gift")
	var innate_data: EntityData = EntityData.new()
	var innate_properties: Array[PropertyData] = [innate]
	innate_data.properties = innate_properties
	var innate_entity: Entity = Entity.new()
	innate_entity.data = innate_data
	_expect(not innate_entity.apply_transient_effects(
			[_make_transient([innate], 3)]),
			"An effect granting only an innate property should not apply.")

	var rare_effect: TransientEffectData = _make_transient(
			[quickness], 2, 0.01)
	var rare_entity: Entity = Entity.new()
	seed(20261210)
	var applied_count: int = 0
	for _try: int in 2000:
		if rare_entity.apply_transient_effect(rare_effect, true):
			applied_count += 1
	_expect(applied_count > 0,
			"A 1% effect should apply at least once in 2000 rolls.")
	_expect(applied_count < 100,
			"A 1% effect rolled over 2000 tries should rarely apply.")
	var rare_turns: int = 0
	if rare_entity.active_transient_effects.size() == 1:
		rare_turns = int(
				rare_entity.active_transient_effects[0].get("turns_remaining", 0))
	_expect(rare_entity.active_transient_effects.size() == 1
			and rare_turns == applied_count * 2,
			"Probability rolls that succeed should consolidate into one "
			+ "entry with summed durations.")
	var always_applied: bool = true
	for _try: int in 20:
		if not rare_entity.apply_transient_effect(rare_effect, false):
			always_applied = false
	_expect(always_applied,
			"apply_transient_effect should always apply without rolling.")
	rare_turns = 0
	if rare_entity.active_transient_effects.size() == 1:
		rare_turns = int(
				rare_entity.active_transient_effects[0].get("turns_remaining", 0))
	_expect(rare_entity.active_transient_effects.size() == 1
			and rare_turns == (applied_count + 20) * 2,
			"Unrolled applications should each add their duration to "
			+ "the single entry.")

	var drink_effect: TransientEffectData = _make_transient([quickness], 3)
	var drink_entity: Entity = Entity.new()
	var drink_flask: GlassFlask = _make_flask(_make_liquid([drink_effect]))
	_expect(drink_entity.drink(drink_flask),
			"A flask with a matching transient should be drunk.")
	_expect(drink_entity.active_transient_effects.size() == 1,
			"drink() should still add a matching transient effect.")
	_expect(drink_flask.data == null,
			"drink() should still consume the liquid.")

	var mismatch_effect: TransientEffectData = _make_transient(
			[quickness], 3)
	mismatch_effect.mystic_modifier = Helper.MysticModifier.BLESSED
	var mismatch_entity: Entity = Entity.new()
	var mismatch_flask: GlassFlask = _make_flask(
			_make_liquid([mismatch_effect]))
	_expect(mismatch_entity.drink(mismatch_flask),
			"A flask with a mismatched transient should still be drunk.")
	_expect(mismatch_entity.active_transient_effects.is_empty(),
			"drink() should keep filtering by mystic modifier.")

	entity.free()
	null_entity.free()
	empty_entity.free()
	innate_entity.free()
	rare_entity.free()
	drink_entity.free()
	drink_flask.free()
	mismatch_entity.free()
	mismatch_flask.free()


func _expect_effect_for(wand_data: WandData,
		modifier: Helper.MysticModifier,
		expected_return_modifier: Helper.MysticModifier,
		expected_dice: int, expected_sides: int, label: String) -> void:
	var effect: MysticEffectData = wand_data.get_effect_for(modifier)
	_expect(effect != null, "%s should return an effect." % label)
	if effect:
		_expect(effect.mystic_modifier == expected_return_modifier,
				"%s should return the expected entry." % label)
		_expect(effect.dice == expected_dice and effect.sides == expected_sides,
				"%s should be %dd%d."
				% [label, expected_dice, expected_sides])


func _expect_kind(wand_data: WandData, expected_kind: MagicEffectData.Kind,
		label: String) -> void:
	for effect: MysticEffectData in wand_data.effects:
		if effect:
			_expect(effect.get_kind() == expected_kind,
					"%s effects should have the expected kind." % label)


func _check_roll_bounds(effect: MysticEffectData) -> void:
	for _iteration: int in 500:
		var rolled: int = effect.roll()
		if effect.dice <= 0 or effect.sides <= 0:
			if rolled != 0:
				_expect(false, "Rolling no dice should return 0, got %d." % rolled)
				return
		elif rolled < effect.dice or rolled > effect.dice * effect.sides:
			_expect(false, "Roll %d outside [%d, %d]."
					% [rolled, effect.dice, effect.dice * effect.sides])
			return


func _check_roll_range_bounds(effect: MysticEffectData) -> void:
	var range_low: int = maxi(0, mini(effect.min_range, effect.max_range))
	var range_high: int = maxi(range_low, maxi(effect.min_range, effect.max_range))
	for _iteration: int in 500:
		var rolled: int = effect.roll_range()
		if rolled < range_low or rolled > range_high:
			_expect(false, "Rolled range %d outside [%d, %d]."
					% [rolled, range_low, range_high])
			return


func _on_wand_charges_changed() -> void:
	_charges_changed_count += 1


func _make_property(property_id: StringName,
		display_name: String) -> PropertyData:
	var property: PropertyData = PropertyData.new()
	property.id = property_id
	property.name = display_name
	return property


func _make_transient(properties: Array[PropertyData], duration: int,
		probability_value: float = 1.0) -> TransientEffectData:
	var effect: TransientEffectData = TransientEffectData.new()
	effect.properties = properties
	effect.min_turns = duration
	effect.max_turns = duration
	effect.probability = probability_value
	return effect


func _make_liquid(
		effects: Array[TransientEffectData]) -> ConsumableData:
	var liquid: ConsumableData = ConsumableData.new()
	liquid.transient_effects = effects
	return liquid


func _make_flask(liquid: ConsumableData) -> GlassFlask:
	var flask: GlassFlask = GlassFlask.new()
	flask.data = liquid
	flask.liquid_amount = 100
	return flask


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
