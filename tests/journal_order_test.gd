extends Node

## Journal order around item use: taking precedes the Beatitude sense line,
## and the drank/read announcement (revealing the mystic modifier for
## playable entities only) precedes every result line. Refused reads
## announce and reveal nothing.

var failures: PackedStringArray = []

var _literacy_skill: SkillData = null
var _human_race: RaceData = null
var _beatitude: PropertyData = null
var _blindness: PropertyData = null
var _sword_data: WeaponData = null
var _confusion_data: ConsumableData = null
var _flask_scene: PackedScene = null
var _level: Level = null
var _board: Board = null
var _actions: EntityActions = null
var _created_entities: Array[Entity] = []
var _created_items: Array[Item] = []
var _inventory_changed_count: int = 0


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_literacy_skill = load(
			"res://resources/skills/literacy.tres") as SkillData
	_human_race = load("res://resources/races/human.tres") as RaceData
	_beatitude = load(
			"res://resources/properties/beatitude.tres") as PropertyData
	_blindness = load(
			"res://resources/properties/blindness.tres") as PropertyData
	_sword_data = load(
			"res://resources/items/weapons/long_sword.tres") as WeaponData
	_confusion_data = load(
			"res://resources/items/potions/potion_of_confusion.tres"
			) as ConsumableData
	_flask_scene = load(
			"res://scenes/items/tools/glass_flask.tscn") as PackedScene
	_expect(_literacy_skill != null and _human_race != null
			and _beatitude != null and _blindness != null
			and _sword_data != null and _confusion_data != null
			and _flask_scene != null,
			"Skills, race, properties, sword, potion and flask should load.")
	if not (_literacy_skill and _human_race and _beatitude and _blindness
			and _sword_data and _confusion_data and _flask_scene):
		_report_and_finish()
		return
	Journal.speaker = null

	_level = Level.new()
	add_child(_level)
	_board = Board.new()
	_board.name = "Board"
	_level.add_child(_board)
	_level.board = _board
	_actions = EntityActions.new()
	add_child(_actions)

	_test_take_before_sense_beatitude()
	_test_take_without_beatitude_reveals_nothing()
	_test_drink_reveals_and_precedes_results()
	_test_nonplayable_drinker_does_not_reveal()
	_test_read_reveals_and_precedes_results()
	_test_nonplayable_reader_does_not_reveal()
	_test_refused_read_neither_announces_nor_reveals()

	for item: Item in _created_items:
		if is_instance_valid(item):
			item.free()
	for entity: Entity in _created_entities:
		if is_instance_valid(entity):
			entity.free()
	_actions.free()
	_level.free()
	Journal.speaker = null
	_report_and_finish()


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _report_and_finish() -> void:
	if failures.is_empty():
		print("Journal order tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _test_take_before_sense_beatitude() -> void:
	var actor: Entity = _make_actor("Aria", Vector2i(0, 0), true)
	actor.add_property(_beatitude)
	_expect(actor.has_property_id(_beatitude.id),
			"The fixture actor should hold Beatitude.")
	var sword: Item = _make_ground_item(_sword_data, Vector2i(0, 0))
	sword.mystic_modifier = Helper.MysticModifier.CURSED
	_inventory_changed_count = 0
	actor.inventory_changed.connect(_record_inventory_changed)
	_begin_action(actor)
	Journal.clear()
	_expect(_actions.take(actor, sword),
			"A Beatitude holder should take the cursed sword.")
	var took_index: int = _index_of_containing(" took ")
	var sense_index: int = _index_of_containing("is cursed")
	_expect(took_index >= 0 and sense_index > took_index,
			"The took line should precede the sense line (got %s)."
			% str(Journal.entries))
	_expect(
			not Journal.entries[took_index].contains("cursed")
			and Journal.entries[sense_index].contains(
					sword.get_display_name()),
			"The took line should carry no modifier word; the sense line "
			+ "should name the sword and announce the curse.")
	_expect(sword.mystic_known and actor.inventory.has(sword),
			"The sword should be known as cursed after the take.")
	_expect(
			_inventory_changed_count >= 2,
			"The deferred refresh should notify again after learning, so "
			+ "HUD rows pick up the modifier (got %d)."
			% _inventory_changed_count)
	var groups: Array[Dictionary] = HudItemRows.group_items(
			actor.inventory, [], true)
	_expect(
			groups.size() == 1
			and HudItemRows.make_group_row(groups[0]).get("suffix")
					== "Cursed",
			"The inventory row should show the Cursed suffix afterwards.")
	actor.inventory_changed.disconnect(_record_inventory_changed)


func _test_take_without_beatitude_reveals_nothing() -> void:
	var actor: Entity = _make_actor("Bryn", Vector2i(10, 0), true)
	var sword: Item = _make_ground_item(_sword_data, Vector2i(10, 0))
	sword.mystic_modifier = Helper.MysticModifier.CURSED
	_begin_action(actor)
	Journal.clear()
	_expect(_actions.take(actor, sword),
			"A plain actor should take the cursed sword.")
	_expect(
			_index_of_containing(" took ") >= 0
			and _index_of_containing("is cursed") == -1
			and not sword.mystic_known,
			"Without Beatitude, taking an unequipped sword should reveal "
			+ "nothing.")
	var groups: Array[Dictionary] = HudItemRows.group_items(
			actor.inventory, [], true)
	_expect(
			groups.size() == 1
			and HudItemRows.make_group_row(groups[0]).get("suffix") == "",
			"The inventory row should show no modifier suffix.")


func _test_drink_reveals_and_precedes_results() -> void:
	var actor: Entity = _make_actor("Aria", Vector2i(20, 0), true)
	var flask: GlassFlask = _make_flask(
			_confusion_data, Helper.MysticModifier.CURSED, actor)
	_begin_action(actor)
	Journal.clear()
	_expect(_actions.drink(actor, flask),
			"A playable actor should drink the cursed potion.")
	_expect(
			Journal.entries.size() > 1
			and Journal.entries[0] == "Aria drank the cursed %s."
					% _confusion_data.name,
			"The drank line should come first, name the liquid still "
			+ "inside and carry the revealed modifier (got %s)."
			% str(Journal.entries))
	_expect(
			flask.mystic_known and flask.liquid_amount == 0,
			"Drinking should reveal the modifier and empty the flask.")
	_expect(
			actor.has_property_id(&"confusion")
			and _index_of_containing("talent of Confusion") > 0,
			"The confusion result should follow the drank line (got %s)."
			% str(Journal.entries))


func _test_nonplayable_drinker_does_not_reveal() -> void:
	var actor: Entity = _make_actor("Bryn", Vector2i(30, 0), false)
	var flask: GlassFlask = _make_flask(
			_confusion_data, Helper.MysticModifier.CURSED, actor)
	Journal.clear()
	_expect(actor.drink(flask),
			"A non-playable actor should still drink.")
	_expect(
			Journal.entries.size() == 1
			and Journal.entries[0] == "Bryn drank the %s."
					% _confusion_data.name
			and not flask.mystic_known
			and actor.has_property_id(&"confusion"),
			"A non-playable drinker should journal without the modifier "
			+ "word and reveal nothing (got %s)." % str(Journal.entries))


func _test_read_reveals_and_precedes_results() -> void:
	var actor: Entity = _make_actor("Aria", Vector2i(40, 0), true)
	actor.hit_points = 30
	var scroll: Item = _make_healing_scroll(
			Helper.MysticModifier.CURSED, actor)
	_begin_action(actor)
	Journal.clear()
	_expect(_actions.read(actor, scroll),
			"A playable actor should read the cursed scroll.")
	_expect(
			not Journal.entries.is_empty()
			and Journal.entries[0]
					== "Aria read the cursed Scroll of Healing.",
			"The read line should come first and carry the revealed "
			+ "modifier (got %s)." % str(Journal.entries))
	_expect(
			actor.hit_points == 32
			and _index_of_containing("healed 2") > 0
			and scroll.mystic_known,
			"The healing result should follow the read line, and the "
			+ "scroll should end known.")


func _test_nonplayable_reader_does_not_reveal() -> void:
	var actor: Entity = _make_actor("Bryn", Vector2i(50, 0), false)
	actor.hit_points = 30
	var scroll: Item = _make_healing_scroll(
			Helper.MysticModifier.CURSED, actor)
	_begin_action(actor)
	Journal.clear()
	_expect(_actions.read(actor, scroll),
			"A non-playable actor should still read the cursed scroll.")
	_expect(
			not Journal.entries.is_empty()
			and Journal.entries[0] == "Bryn read the Scroll of Healing."
			and actor.hit_points == 32
			and not scroll.mystic_known,
			"A non-playable reader should journal without the modifier "
			+ "word and reveal nothing (got %s)." % str(Journal.entries))


func _test_refused_read_neither_announces_nor_reveals() -> void:
	var actor: Entity = _make_actor("Aria", Vector2i(60, 0), true)
	actor.hit_points = 30
	actor.add_property(_blindness)
	var scroll: Item = _make_healing_scroll(
			Helper.MysticModifier.CURSED, actor)
	_begin_action(actor)
	Journal.clear()
	_expect(not _actions.read(actor, scroll),
			"A blind actor should not read the cursed scroll.")
	_expect(
			_index_of_containing(" read the ") == -1
			and not scroll.mystic_known
			and actor.inventory.has(scroll)
			and actor.hit_points == 30,
			"A refused read should write no read line, reveal nothing "
			+ "and keep the scroll.")


func _record_inventory_changed() -> void:
	_inventory_changed_count += 1


func _make_actor(actor_display_name: String, origin: Vector2i,
		playable: bool) -> Entity:
	var entity_data: EntityData = EntityData.new()
	entity_data.race = _human_race
	var actor: Entity = Entity.new()
	actor.data = entity_data
	actor.display_name = actor_display_name
	actor.is_playable = playable
	actor.walkable = false
	_level.add_child(actor)
	# _ready recomputes pools from abilities, so set the test pool after it.
	actor.max_hit_points = 50
	actor.hit_points = 30
	actor.skills[_literacy_skill] = SkillProgression.min_value()
	_board.place(actor, origin)
	_created_entities.append(actor)
	return actor


func _make_ground_item(item_data: ItemData, origin: Vector2i) -> Item:
	var item: Item = Item.new()
	item.data = item_data
	_level.add_child(item)
	_board.place(item, origin)
	_created_items.append(item)
	return item


func _make_flask(liquid_data: ConsumableData,
		modifier: Helper.MysticModifier, owner: Entity) -> GlassFlask:
	var flask: GlassFlask = _flask_scene.instantiate() as GlassFlask
	flask.data = liquid_data
	flask.mystic_modifier = modifier
	_level.add_child(flask)
	owner.inventory.append(flask)
	_created_items.append(flask)
	return flask


func _make_healing_scroll(modifier: Helper.MysticModifier,
		owner: Entity) -> Item:
	var effect: MysticEffectData = MysticEffectData.new()
	effect.kind = MagicEffectData.Kind.HEALING
	effect.mystic_modifier = modifier
	effect.dice = 2
	effect.sides = 1
	var scroll_data: ScrollData = ScrollData.new()
	scroll_data.name = "Scroll of Healing"
	scroll_data.effects = [effect]
	var item: Item = Item.new()
	item.data = scroll_data
	item.mystic_modifier = modifier
	owner.inventory.append(item)
	_created_items.append(item)
	return item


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
