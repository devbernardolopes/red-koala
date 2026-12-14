extends Node

## PropertyGate: one acquisition check (already held, anatomy, immunity)
## for durable, consumable, transient and equipment grants, runtime
## suppression in get_properties, and purging of what a newly acquired
## immunity property immunises.

var failures: PackedStringArray = []

var _mind: AnatomyData = null
var _enlightened_mind_part: AnatomyData = null
var _main_hand: AnatomyData = null
var _confusion: PropertyData = null
var _clarity: PropertyData = null
var _fear: PropertyData = null
var _level: Level = null
var _created_entities: Array[Entity] = []
var _created_items: Array[Item] = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_mind = load(
			"res://resources/bodyparts/shared/mind.tres") as AnatomyData
	_enlightened_mind_part = load(
			"res://resources/bodyparts/shared/enlightened_mind.tres") as AnatomyData
	_main_hand = load(
			"res://resources/bodyparts/shared/main_hand.tres") as AnatomyData
	_confusion = load(
			"res://resources/properties/confusion.tres") as PropertyData
	_clarity = load(
			"res://resources/properties/clarity.tres") as PropertyData
	_fear = load(
			"res://resources/properties/fear.tres") as PropertyData
	_expect(_mind != null and _enlightened_mind_part != null
			and _main_hand != null and _confusion != null
			and _clarity != null and _fear != null,
			"Body parts and properties should load.")
	if not (_mind and _enlightened_mind_part and _main_hand
			and _confusion and _clarity and _fear):
		_report_and_finish()
		return
	_expect(_confusion.required_anatomy_flag == &"can_be_confused"
			and not _confusion.missing_anatomy_label.is_empty(),
			"Authored confusion should require a can_be_confused part.")
	_expect(_mind.can_be_confused,
			"The authored mind should be confusable.")
	_expect(not _enlightened_mind_part.can_be_confused
			and not _main_hand.can_be_confused,
			"The enlightened mind and main hand should not be confusable.")
	_expect(_immunity_ids(_clarity).has(_confusion.id)
			and _immunity_ids(_clarity).has(_fear.id),
			"Authored clarity should immunise confusion and fear.")

	_level = Level.new()
	add_child(_level)
	_test_gate_direct_checks()
	_test_potion_immune()
	_test_anatomy_blocks()
	_test_clarity_purges_added()
	_test_clarity_from_equipment_purges_added()
	_test_clarity_transient_purges_added()
	_test_item_confusion_suppressed_and_returns()
	_test_mixed_transient_on_immune()
	await _test_transient_block_labels_stagger()

	for item: Item in _created_items:
		if is_instance_valid(item):
			item.free()
	for entity: Entity in _created_entities:
		if is_instance_valid(entity):
			entity.free()
	_level.free()
	_report_and_finish()


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _report_and_finish() -> void:
	if failures.is_empty():
		print("Property gate tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _test_gate_direct_checks() -> void:
	var mindless: Entity = _make_entity("Mindless", [_main_hand])
	var labels_before: Array[String] = _floating_label_texts(_level)
	_expect(
			PropertyGate.check(mindless, _confusion)
					== PropertyGate.Block.ANATOMY,
			"A body with no confusable part should answer ANATOMY.")
	_expect(
			PropertyGate.label_for(
					mindless, _confusion, PropertyGate.Block.ANATOMY)
					== _confusion.missing_anatomy_label,
			"A mindless block should use the authored label.")
	_expect(not mindless.can_acquire_property(_confusion),
			"A mindless entity should not be able to acquire confusion.")
	_expect(
			_floating_label_texts(_level) == labels_before,
			"The gate checks themselves should show no labels.")

	var enlightened: Entity = _make_entity("Illithid", [_enlightened_mind_part])
	_expect(
			PropertyGate.check(enlightened, _confusion)
					== PropertyGate.Block.ANATOMY,
			"An enlightened mind should answer ANATOMY for confusion.")
	_expect(
			PropertyGate.label_for(
					enlightened, _confusion, PropertyGate.Block.ANATOMY)
					== "NO EFFECT",
			"An enlightened mind should read NO EFFECT, not MINDLESS.")

	var human: Entity = _make_entity("Aria", [_mind, _main_hand])
	_expect(
			PropertyGate.check(human, _confusion) == PropertyGate.Block.NONE,
			"A minded body should pass the gate for confusion.")
	_expect(
			PropertyGate.label_for(human, _confusion, PropertyGate.Block.NONE)
					== "",
			"A passing gate should have no label.")
	human.add_property(_clarity)
	_expect(
			PropertyGate.check(human, _confusion)
					== PropertyGate.Block.IMMUNE,
			"Clarity should answer IMMUNE for confusion.")
	_expect(
			PropertyGate.label_for(
					human, _confusion, PropertyGate.Block.IMMUNE)
					== "IMMUNE",
			"An immune block should read IMMUNE.")
	_expect(
			PropertyGate.check(human, _clarity)
					== PropertyGate.Block.ALREADY_HAS,
			"Holding clarity should answer ALREADY_HAS for clarity.")
	_expect(
			PropertyGate.label_for(
					human, _clarity, PropertyGate.Block.ALREADY_HAS)
					== "",
			"An already-held property should be silent.")
	_expect(not human.can_acquire_property(_clarity),
			"An already-held property cannot be newly acquired.")


func _test_potion_immune() -> void:
	var entity: Entity = _make_entity("Aria", [_mind, _main_hand])
	entity.add_property(_clarity)
	var liquid: ConsumableData = ConsumableData.new()
	liquid.properties = [_confusion]
	var labels_before: Array[String] = _floating_label_texts(_level)
	_expect(
			not entity.apply_consumable_effects(
					liquid, Helper.MysticModifier.NONE),
			"A potion of confusion should apply nothing to a clarity holder.")
	_expect(
			not entity.has_property_id(_confusion.id)
			and not entity.added_properties.has(_confusion)
			and entity.active_transient_effects.is_empty(),
			"A blocked potion property should store nothing.")
	var labels_after: Array[String] = _floating_label_texts(_level)
	_expect(
			labels_after.size() == labels_before.size() + 1
			and labels_after[labels_after.size() - 1] == "IMMUNE",
			"A potion blocked by immunity should label IMMUNE.")


func _test_anatomy_blocks() -> void:
	var mindless: Entity = _make_entity("Mindless", [_main_hand])
	var labels_before: Array[String] = _floating_label_texts(_level)
	mindless.add_property(_confusion)
	_expect(
			not mindless.has_property_id(_confusion.id)
			and not mindless.added_properties.has(_confusion),
			"A mindless entity should not gain confusion.")
	var labels_after: Array[String] = _floating_label_texts(_level)
	_expect(
			labels_after.size() == labels_before.size() + 1
			and labels_after[labels_after.size() - 1]
					== _confusion.missing_anatomy_label,
			"A mindless refusal should label with the authored text.")

	var enlightened: Entity = _make_entity("Illithid", [_enlightened_mind_part])
	labels_before = _floating_label_texts(_level)
	enlightened.add_property(_confusion)
	_expect(
			not enlightened.has_property_id(_confusion.id)
			and not enlightened.added_properties.has(_confusion),
			"An enlightened mind should not gain confusion.")
	labels_after = _floating_label_texts(_level)
	_expect(
			labels_after.size() == labels_before.size() + 1
			and labels_after[labels_after.size() - 1] == "NO EFFECT",
			"An enlightened refusal should label NO EFFECT.")


func _test_clarity_purges_added() -> void:
	var entity: Entity = _make_entity("Aria", [_mind, _main_hand])
	entity.add_property(_confusion)
	_expect(entity.has_property_id(_confusion.id),
			"Fixture entity should start confused.")
	entity.add_property(_clarity)
	_expect(
			entity.has_property_id(_clarity.id)
			and not entity.has_property_id(_confusion.id)
			and not entity.added_properties.has(_confusion),
			"Gaining clarity should purge added confusion.")


func _test_clarity_from_equipment_purges_added() -> void:
	var entity: Entity = _make_entity("Aria", [_mind, _main_hand])
	entity.add_property(_confusion)
	var clarity_item: Item = _make_property_item(_clarity, "Charm of Clarity")
	_equip(entity, _main_hand, clarity_item)
	_expect(
			entity.has_property_id(_clarity.id)
			and not entity.has_property_id(_confusion.id)
			and not entity.added_properties.has(_confusion),
			"Equipping clarity should purge added confusion.")


func _test_clarity_transient_purges_added() -> void:
	var entity: Entity = _make_entity("Aria", [_mind, _main_hand])
	entity.add_property(_confusion)
	var effect: TransientEffectData = _make_effect([_clarity], 3)
	_expect(entity.apply_transient_effects([effect]),
			"A clarity transient should apply to a confused entity.")
	_expect(
			entity.has_property_id(_clarity.id)
			and not entity.has_property_id(_confusion.id)
			and not entity.added_properties.has(_confusion)
			and entity.active_transient_effects.size() == 1,
			"A clarity transient should purge added confusion.")


func _test_item_confusion_suppressed_and_returns() -> void:
	var entity: Entity = _make_entity("Aria", [_mind, _main_hand])
	var confusion_item: Item = _make_property_item(
			_confusion, "Crown of Confusion")
	_equip(entity, _main_hand, confusion_item)
	_expect(entity.has_property_id(_confusion.id),
			"Item-granted confusion should be effective.")
	var clarity_item: Item = _make_property_item(_clarity, "Charm of Clarity")
	_equip(entity, _main_hand, clarity_item)
	_expect(
			entity.has_property_id(_clarity.id)
			and not entity.has_property_id(_confusion.id),
			"Equipped clarity should suppress item-granted confusion.")
	_expect(
			confusion_item.is_equipped
			and entity.get_equipped_items().has(confusion_item),
			"Suppressed confusion should stay equipped, not be removed.")
	_unequip(entity, _main_hand, clarity_item)
	_expect(
			entity.has_property_id(_confusion.id)
			and not entity.has_property_id(_clarity.id),
			"Removing clarity should let item confusion return.")


func _test_mixed_transient_on_immune() -> void:
	var entity: Entity = _make_entity("Aria", [_mind, _main_hand])
	entity.add_property(_clarity)
	var other: PropertyData = _make_property(&"other_gift", "Other Gift")
	var effect: TransientEffectData = _make_effect([_confusion, other], 3)
	var labels_before: Array[String] = _floating_label_texts(_level)
	_expect(entity.apply_transient_effects([effect]),
			"A mixed transient should store when one property passes.")
	_expect(
			entity.active_transient_effects.size() == 1
			and entity.has_property_id(other.id)
			and not entity.has_property_id(_confusion.id),
			"The passing property should work and the blocked one not.")
	_expect(
			effect.properties.has(_confusion),
			"The shared effect resource should not be mutated.")
	var labels_after: Array[String] = _floating_label_texts(_level)
	_expect(
			labels_after.size() == labels_before.size() + 1
			and labels_after[labels_after.size() - 1] == "IMMUNE",
			"The blocked property should label IMMUNE exactly once.")


func _test_transient_block_labels_stagger() -> void:
	var entity: Entity = _make_entity("Aria", [_mind, _main_hand])
	entity.add_property(_clarity)
	var other: PropertyData = _make_property(&"other_gift", "Other Gift")
	var effect: TransientEffectData = _make_effect(
			[_confusion, _fear, other], 3)
	var labels_before: Array[String] = _floating_label_texts(_level)
	_expect(entity.apply_transient_effects([effect]),
			"A transient with a passing property should store.")
	_expect(
			_floating_label_texts(_level).size() == labels_before.size() + 1,
			"Only the first blocked label should show immediately.")
	await get_tree().create_timer(0.35).timeout
	var labels_after: Array[String] = _floating_label_texts(_level)
	_expect(
			labels_after.size() == labels_before.size() + 2
			and labels_after[labels_after.size() - 2] == "IMMUNE"
			and labels_after[labels_after.size() - 1] == "IMMUNE",
			"The second blocked label should arrive staggered.")


func _make_entity(entity_display_name: String,
		parts: Array[AnatomyData]) -> Entity:
	var race: RaceData = RaceData.new()
	var body: BodyData = BodyData.new()
	body.anatomy = parts
	race.body = body
	var entity_data: EntityData = EntityData.new()
	entity_data.race = race
	var entity: Entity = Entity.new()
	entity.data = entity_data
	entity.display_name = entity_display_name
	entity.is_playable = true
	_level.add_child(entity)
	_created_entities.append(entity)
	return entity


func _make_property_item(property: PropertyData, item_name: String) -> Item:
	var item_data: ItemData = ItemData.new()
	item_data.name = item_name
	item_data.properties = [property]
	var item: Item = Item.new()
	item.data = item_data
	_created_items.append(item)
	return item


func _equip(entity: Entity, part: AnatomyData, item: Item) -> void:
	var slot_items: Array = entity.equipment.get(part, [])
	slot_items.append(item)
	entity.equipment[part] = slot_items
	item.is_equipped = true
	entity._update_properties()


func _unequip(entity: Entity, part: AnatomyData, item: Item) -> void:
	var slot_items: Array = entity.equipment.get(part, [])
	slot_items.erase(item)
	if slot_items.is_empty():
		entity.equipment.erase(part)
	else:
		entity.equipment[part] = slot_items
	item.is_equipped = false
	entity._update_properties()


func _make_property(property_id: StringName,
		display_name: String) -> PropertyData:
	var property: PropertyData = PropertyData.new()
	property.id = property_id
	property.name = display_name
	return property


func _make_effect(properties: Array[PropertyData],
		duration: int) -> TransientEffectData:
	var effect: TransientEffectData = TransientEffectData.new()
	effect.properties = properties
	effect.min_turns = duration
	effect.max_turns = duration
	return effect


func _immunity_ids(property: PropertyData) -> Array[StringName]:
	var ids: Array[StringName] = []
	for immunity: PropertyData in property.immunities:
		if immunity:
			ids.append(immunity.id)
	return ids


func _floating_label_texts(the_level: Level) -> Array[String]:
	var texts: Array[String] = []
	for child: Node in the_level.get_children():
		if child is FloatingLabel:
			texts.append((child.get_node("%Label") as Label).text)
	return texts


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
