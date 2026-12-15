extends Node

## Scroll behaviours: blank paper, confused MAGIC paths (empty fizzles,
## authored confused effects resolve), the confused Enchantment clearing
## and stripping, stub refusals, and empty-innate safety. Existing calm
## MAGIC behaviour is covered by scroll_test.gd.

var failures: PackedStringArray = []

var _literacy_skill: SkillData = null
var _human_body: BodyData = null
var _left_finger: AnatomyData = null
var _confusion: PropertyData = null
var _dark_vision: PropertyData = null
var _see_invisible: PropertyData = null
var _clairvoyance: PropertyData = null
var _telepathy: PropertyData = null
var _warning: PropertyData = null
var _acid: ResistanceData = null
var _fire: ResistanceData = null
var _cold: ResistanceData = null
var _nits: AfflictionData = null
var _poisoning: AfflictionData = null
var _blank_data: ScrollData = null
var _enchantment_data: ScrollData = null
var _remove_curse_data: ScrollData = null
var _charging_data: ScrollData = null
var _level: Level = null
var _board: Board = null
var _actions: EntityActions = null
var _created_entities: Array[Entity] = []
var _created_items: Array[Item] = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_literacy_skill = load(
			"res://resources/skills/literacy.tres") as SkillData
	_human_body = load(
			"res://resources/bodies/human_flesh.tres") as BodyData
	_left_finger = load(
			"res://resources/bodyparts/flesh/left_finger.tres") as AnatomyData
	_confusion = load(
			"res://resources/properties/confusion.tres") as PropertyData
	_dark_vision = load(
			"res://resources/properties/dark_vision.tres") as PropertyData
	_see_invisible = load(
			"res://resources/properties/see_invisible.tres") as PropertyData
	_clairvoyance = load(
			"res://resources/properties/clairvoyance.tres") as PropertyData
	_telepathy = load(
			"res://resources/properties/telepathy.tres") as PropertyData
	_warning = load(
			"res://resources/properties/warning.tres") as PropertyData
	_acid = load("res://resources/resistances/acid.tres") as ResistanceData
	_fire = load("res://resources/resistances/fire.tres") as ResistanceData
	_cold = load("res://resources/resistances/cold.tres") as ResistanceData
	_nits = load("res://resources/afflictions/nits.tres") as AfflictionData
	_poisoning = load(
			"res://resources/afflictions/poisoning.tres") as AfflictionData
	_blank_data = load(
			"res://resources/items/scrolls/scroll_of_blank_paper.tres") as ScrollData
	_enchantment_data = load(
			"res://resources/items/scrolls/scroll_of_enchantment.tres") as ScrollData
	_remove_curse_data = load(
			"res://resources/items/scrolls/scroll_of_remove_curse.tres") as ScrollData
	_charging_data = load(
			"res://resources/items/scrolls/scroll_of_charging.tres") as ScrollData
	_expect(_literacy_skill != null and _human_body != null
			and _confusion != null and _dark_vision != null
			and _see_invisible != null and _clairvoyance != null
			and _telepathy != null and _warning != null
			and _acid != null and _fire != null and _cold != null
			and _nits != null and _poisoning != null
			and _blank_data != null and _enchantment_data != null
			and _remove_curse_data != null and _charging_data != null,
			"Skills, bodies, properties, resistances and scrolls load.")
	if not (_literacy_skill and _human_body and _confusion
			and _dark_vision and _see_invisible and _clairvoyance
			and _telepathy and _warning and _acid and _fire and _cold
			and _nits and _poisoning and _blank_data and _enchantment_data
			and _remove_curse_data and _charging_data):
		_report_and_finish()
		return
	_expect(_blank_data.behavior == ScrollData.Behavior.BLANK
			and _enchantment_data.behavior
					== ScrollData.Behavior.ENCHANTMENT
			and _remove_curse_data.behavior
					== ScrollData.Behavior.REMOVE_CURSE
			and _charging_data.behavior == ScrollData.Behavior.CHARGING,
			"Authored scrolls should carry their behaviours.")
	Journal.speaker = null

	_level = Level.new()
	add_child(_level)
	_board = Board.new()
	_board.name = "Board"
	_level.add_child(_board)
	_level.board = _board
	_actions = EntityActions.new()
	add_child(_actions)

	_test_blank_paper()
	_test_confused_magic_empty_fizzles()
	_test_confused_magic_uses_confused_effects()
	_test_confused_enchantment_full()
	_test_confused_enchantment_clears_transient_confusion()
	_test_confused_enchantment_nothing_to_remove()
	_test_empty_candidate_refusals()

	for item: Item in _created_items:
		if is_instance_valid(item):
			item.free()
	for entity: Entity in _created_entities:
		if is_instance_valid(entity):
			entity.free()
	_actions.free()
	_level.free()
	_report_and_finish()


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _report_and_finish() -> void:
	if failures.is_empty():
		print("Scroll behaviour tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _test_blank_paper() -> void:
	var actor: Entity = _make_actor("Aria", Vector2i(0, 0), _make_entity_data())
	var blank: Item = _make_scroll_item(_blank_data, actor)
	_expect(
			actor.check_read(blank) == Entity.ReadBlock.BLANK,
			"Blank paper should report BLANK at the pure check.")
	for source: ItemActions.Source in [
			ItemActions.Source.GROUND, ItemActions.Source.INVENTORY]:
		var offers_read: bool = false
		for choice: Dictionary in ItemActions.get_choices(actor, blank, source):
			if choice.get("meta") == &"read":
				offers_read = true
		_expect(not offers_read,
				"Blank paper should offer no Read choice (source %d)."
				% source)
	_begin_action(actor)
	Journal.clear()
	_expect(not _actions.read(actor, blank),
			"Blank paper should refuse to read.")
	_expect(
			not _actions.has_acted()
			and actor.inventory.has(blank)
			and actor.get_skill_level(_literacy_skill)
					== SkillProgression.min_value()
			and Journal.entries.has("Aria finds nothing written."),
			"Blank paper should keep the scroll, turn and XP, and journal "
			+ "the nothing-written line.")


func _test_confused_magic_empty_fizzles() -> void:
	var actor: Entity = _make_actor("Aria", Vector2i(10, 0), _make_entity_data())
	actor.add_property(_confusion)
	var scroll: Item = _make_scroll_item(
			_make_magic_scroll([_make_healing_effect(2, 1)], []), actor)
	_begin_action(actor)
	Journal.clear()
	_expect(actor.check_read(scroll) == Entity.ReadBlock.NONE,
			"A confused MAGIC scroll should pass the pure check.")
	_expect(_actions.read(actor, scroll),
			"A confused MAGIC scroll with no confused effects fizzles "
			+ "but still resolves as a read.")
	_expect(
			_actions.has_acted() and actor.hit_points == 30
			and not actor.inventory.has(scroll)
			and Journal.entries.has("Nothing happened."),
			"The fizzle should spend the turn, keep HP, consume the "
			+ "scroll and journal nothing happening.")
	_expect(
			actor.get_skill_level(_literacy_skill)
					== SkillProgression.min_value() + 1,
			"The fizzle should still exercise Literacy.")
	_expect(
			_index_of_containing("read the") >= 0
			and _index_of_containing("read the")
					< _index_of_containing("Nothing happened"),
			"The read line should precede the fizzle line.")


func _test_confused_magic_uses_confused_effects() -> void:
	var actor: Entity = _make_actor("Aria", Vector2i(20, 0), _make_entity_data())
	actor.add_property(_confusion)
	var scroll: Item = _make_scroll_item(
			_make_magic_scroll(
					[_make_healing_effect(2, 1)],
					[_make_healing_effect(3, 1)]),
			actor)
	_begin_action(actor)
	Journal.clear()
	_expect(_actions.read(actor, scroll),
			"A confused MAGIC scroll with confused effects should read.")
	_expect(
			actor.hit_points == 33 and not actor.inventory.has(scroll),
			"The confused effect (3) should resolve, not the normal one (2).")
	_expect(
			_index_of_containing("read the") >= 0
			and _index_of_containing("read the")
					< _index_of_containing("healed 3"),
			"The read line should precede the confused healing result.")


func _test_confused_enchantment_full() -> void:
	var entity_data: EntityData = _make_entity_data()
	var actor: Entity = _make_actor("Aria", Vector2i(30, 0), entity_data)
	var bystander: Entity = _make_actor("Bryn", Vector2i(40, 0), entity_data)
	actor.add_property(_confusion)
	actor.add_property(_warning)
	_expect(actor.add_affliction(_nits) == Entity.AfflictResult.ADDED
			and actor.add_affliction(_poisoning)
					== Entity.AfflictResult.ADDED,
			"Fixture afflictions should be addable.")
	var cold_effect: TransientEffectData = TransientEffectData.new()
	cold_effect.resistances = [_cold]
	cold_effect.min_turns = 5
	cold_effect.max_turns = 5
	_expect(actor.apply_transient_effects([cold_effect]),
			"Fixture resistance transient should apply.")
	_expect(actor.get_resistance(_cold.id) == 100,
			"Fixture cold transient should grant full resistance.")
	var ring: Item = _make_item_with_property(_telepathy, actor)
	_equip(actor, ring)
	_expect(actor.has_property_id(_telepathy.id),
			"Fixture ring should grant telepathy before the read.")
	var scroll: Item = _make_scroll_item(_enchantment_data, actor)
	_begin_action(actor)
	Journal.clear()
	_expect(_actions.read(actor, scroll),
			"A confused Enchantment read should resolve.")
	_expect(
			_actions.has_acted() and not actor.inventory.has(scroll)
			and actor.get_skill_level(_literacy_skill)
					== SkillProgression.min_value() + 1,
			"The confused Enchantment read should consume, spend one "
			+ "action and exercise Literacy once.")
	_expect(actor.get_afflictions().is_empty(),
			"The confused Enchantment should clear every affliction.")
	_expect(
			actor.active_transient_effects.is_empty()
			and actor.get_resistance(_cold.id) == 0,
			"The confused Enchantment should clear every transient.")
	_expect(actor.has_property_id(_confusion.id),
			"Added (non-transient) confusion should remain afterwards.")
	_expect(actor.lost_innate_property_ids.size() == 1,
			"Exactly one innate talent should be lost.")
	if actor.lost_innate_property_ids.size() == 1:
		var lost_id: StringName = actor.lost_innate_property_ids[0]
		_expect(
				not actor.has_innate_property_id(lost_id)
				and not actor.has_property_id(lost_id),
				"The lost talent should no longer be innate or effective.")
		_expect(
				bystander.has_innate_property_id(lost_id)
				and bystander.lost_innate_property_ids.is_empty(),
				"The shared-data bystander should keep the talent.")
	_expect(
			actor.has_property_id(_telepathy.id)
			and actor.has_property_id(_warning.id),
			"Item-granted and added properties should remain.")
	_expect(actor.lost_innate_resistances.size() == 1,
			"Exactly one innate resistance should be lost.")
	if actor.lost_innate_resistances.size() == 1:
		var lost_entry: ResistanceEntry = actor.lost_innate_resistances[0]
		var acid_lost: bool = lost_entry.type == _acid
		_expect(
				(actor.get_resistance(_acid.id) == 0) == acid_lost
				and (actor.get_resistance(_fire.id) == 0) == (not acid_lost),
				"Only the lost resistance should drop.")
		_expect(
				bystander.get_resistance(_acid.id) == 50
				and bystander.get_resistance(_fire.id) == 25,
				"The bystander's innate resistances should be unaffected.")
	_expect(
			(entity_data.race.talents.size() == 2
					and entity_data.properties.size() == 1
					and entity_data.resistances.size() == 1
					and entity_data.race.resistances.size() == 1),
			"The shared authored resources should be unedited.")
	_expect(
			Journal.entries.size() == 5,
			"The full confused Enchantment should journal the read line "
			+ "plus one line per category that removed something "
			+ "(got %d: %s)."
			% [Journal.entries.size(), str(Journal.entries)])
	if Journal.entries.size() == 5:
		_expect(
				Journal.entries[0].contains("read the Scroll of Enchantment")
				and Journal.entries[1].contains("afflictions are cleared")
				and Journal.entries[2].contains("transient effects fade")
				and Journal.entries[3].contains("lost the talent of")
				and Journal.entries[4].contains("lost resistance to"),
				"The read line should precede the four category lines, "
				+ "which should arrive in order.")


func _test_confused_enchantment_clears_transient_confusion() -> void:
	var actor: Entity = _make_actor("Aria", Vector2i(50, 0), _make_entity_data())
	var confusion_effect: TransientEffectData = TransientEffectData.new()
	confusion_effect.properties = [_confusion]
	confusion_effect.min_turns = 5
	confusion_effect.max_turns = 5
	_expect(actor.apply_transient_effects([confusion_effect]),
			"Fixture transient confusion should apply.")
	_expect(actor.has_property_id(_confusion.id),
			"Fixture actor should be transiently confused.")
	var scroll: Item = _make_scroll_item(_enchantment_data, actor)
	_begin_action(actor)
	Journal.clear()
	_expect(_actions.read(actor, scroll),
			"A transiently confused Enchantment read should resolve.")
	_expect(
			not actor.has_property_id(_confusion.id)
			and actor.active_transient_effects.is_empty(),
			"Clearing transients should end a transient confusion.")


func _test_confused_enchantment_nothing_to_remove() -> void:
	var plain_data: EntityData = EntityData.new()
	var plain_race: RaceData = RaceData.new()
	plain_race.body = _human_body
	plain_data.race = plain_race
	var actor: Entity = _make_actor("Aria", Vector2i(60, 0), plain_data)
	actor.add_property(_confusion)
	var scroll: Item = _make_scroll_item(_enchantment_data, actor)
	_begin_action(actor)
	Journal.clear()
	_expect(_actions.read(actor, scroll),
			"An Enchantment read with nothing to remove should resolve.")
	_expect(
			_actions.has_acted() and not actor.inventory.has(scroll)
			and actor.get_skill_level(_literacy_skill)
					== SkillProgression.min_value() + 1
			and Journal.entries.size() == 1
			and Journal.entries[0].contains("read the Scroll of Enchantment"),
			"It should consume, spend one action and exercise Literacy, "
			+ "with only the read line and no category lines.")


func _test_empty_candidate_refusals() -> void:
	var actor: Entity = _make_actor("Aria", Vector2i(70, 0), _make_entity_data())
	var calm_enchantment: Item = _make_scroll_item(_enchantment_data, actor)
	_begin_action(actor)
	Journal.clear()
	_expect(not _actions.read(actor, calm_enchantment),
			"A calm Enchantment read with no candidates should refuse.")
	_expect(
			not _actions.has_acted() and actor.inventory.has(calm_enchantment)
			and actor.get_skill_level(_literacy_skill)
					== SkillProgression.min_value()
			and Journal.entries.size() == 1
			and Journal.entries[0].contains("has nothing to enchant"),
			"The empty-candidate refusal should keep the scroll, turn "
			+ "and XP.")
	var curse_scroll: Item = _make_scroll_item(_remove_curse_data, actor)
	_begin_action(actor)
	Journal.clear()
	_expect(not _actions.read(actor, curse_scroll)
			and actor.inventory.has(curse_scroll)
			and not _actions.has_acted()
			and Journal.entries.size() == 1
			and Journal.entries[0].contains("has nothing to target"),
			"A calm Remove Curse read with no known cursed items should "
			+ "refuse and keep the scroll.")
	actor.add_property(_confusion)
	var charging_scroll: Item = _make_scroll_item(_charging_data, actor)
	_begin_action(actor)
	Journal.clear()
	_expect(_actions.read(actor, charging_scroll)
			and not actor.inventory.has(charging_scroll)
			and _actions.has_acted(),
			"A confused Charging read should resolve and consume the "
			+ "scroll (its full paths are covered by the charging tests).")


func _make_entity_data() -> EntityData:
	var race: RaceData = RaceData.new()
	race.body = _human_body
	race.talents = [_dark_vision, _see_invisible]
	var fire_entry: ResistanceEntry = ResistanceEntry.new()
	fire_entry.type = _fire
	fire_entry.percent = 25
	race.resistances = [fire_entry]
	var entity_data: EntityData = EntityData.new()
	entity_data.race = race
	entity_data.properties = [_clairvoyance]
	var acid_entry: ResistanceEntry = ResistanceEntry.new()
	acid_entry.type = _acid
	acid_entry.percent = 50
	entity_data.resistances = [acid_entry]
	return entity_data


func _make_actor(actor_display_name: String, origin: Vector2i,
		entity_data: EntityData) -> Entity:
	var actor: Entity = Entity.new()
	actor.data = entity_data
	actor.display_name = actor_display_name
	actor.is_playable = true
	actor.walkable = false
	_level.add_child(actor)
	# _ready recomputes pools from abilities, so set the test pool after it.
	actor.max_hit_points = 50
	actor.hit_points = 30
	actor.skills[_literacy_skill] = SkillProgression.min_value()
	_board.place(actor, origin)
	_created_entities.append(actor)
	return actor


func _make_scroll_item(scroll_data_value: ScrollData,
		owner: Entity) -> Item:
	var item: Item = Item.new()
	item.data = scroll_data_value
	owner.inventory.append(item)
	_created_items.append(item)
	return item


func _make_item_with_property(property: PropertyData, owner: Entity) -> Item:
	var item_data: ItemData = ItemData.new()
	item_data.name = "Ring of Telepathy"
	item_data.properties = [property]
	item_data.equipped_on = [_left_finger]
	var item: Item = Item.new()
	item.data = item_data
	owner.inventory.append(item)
	_created_items.append(item)
	return item


func _make_magic_scroll(normal_effects: Array[MysticEffectData],
		confused_effects_value: Array[MysticEffectData]) -> ScrollData:
	var scroll: ScrollData = ScrollData.new()
	scroll.name = "Test Scroll"
	scroll.effects = normal_effects
	scroll.confused_effects = confused_effects_value
	return scroll


func _make_healing_effect(dice_count: int, sides_count: int) -> MysticEffectData:
	var effect: MysticEffectData = MysticEffectData.new()
	effect.kind = MagicEffectData.Kind.HEALING
	effect.mystic_modifier = Helper.MysticModifier.NONE
	effect.dice = dice_count
	effect.sides = sides_count
	return effect


func _equip(entity: Entity, item: Item) -> void:
	for part: AnatomyData in item.get_item_data().equipped_on:
		var slot_items: Array = entity.equipment.get(part, [])
		if not slot_items.has(item):
			slot_items.append(item)
		entity.equipment[part] = slot_items
	item.is_equipped = true
	entity._update_properties()


func _begin_action(actor: Entity) -> void:
	_actions.begin_turn(actor)
	_actions.board = _board


func _index_of_containing(text: String) -> int:
	for index: int in Journal.entries.size():
		if Journal.entries[index].contains(text):
			return index
	return -1


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
