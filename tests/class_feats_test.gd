extends Node

var failures: PackedStringArray = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_thresholds()
	_test_both_fields_and_stacking()
	_test_level_down_revokes_and_journals()
	_test_level_up_journals_property()
	_test_classless_and_nulls()
	_test_anatomy_suppression()
	_test_panel_annotation()
	_test_challenge_speed()
	_test_duplicate_property_single_effective()
	_test_confused_strips_feat_property_and_resistance()
	_test_manual_loss_sides_are_independent()
	_test_confused_item_duplication_remains()
	_test_confused_added_duplication_remains()
	_test_confused_below_level_not_stripped()
	_test_authored_barbarian()
	_report_and_finish()


func _test_thresholds() -> void:
	var gift: PropertyData = _make_property(&"feat_gift", "Feat Gift")
	var poison: ResistanceData = _make_resistance(&"feat_poison", "Poison")
	var class_data: ClassData = _make_class([
		_make_feat(3, gift),
		_make_feat(2, null, poison, 50),
	])

	var low: Entity = _make_entity(class_data, 1)
	_expect(low.get_unlocked_feats().is_empty(),
			"Level 1 should unlock no feats of levels 2 and 3.")
	_expect(not low.has_property_id(gift.id),
			"Level 1 should not have the level-3 feat property.")
	_expect(low.get_resistance(poison.id) == 0,
			"Level 1 should not have the level-2 feat resistance.")
	low.free()

	var placed: Entity = _make_entity(class_data, 3)
	_expect(placed.get_unlocked_feats().size() == 2,
			"Starting at level 3 should unlock both feats (catch-up).")
	_expect(placed.has_property_id(gift.id),
			"Starting at level 3 should have the level-3 feat property.")
	_expect(placed.get_resistance(poison.id) == 50,
			"Starting at level 3 should have the level-2 feat resistance.")
	placed.free()

	var leveled: Entity = _make_entity(class_data, 1)
	leveled._level_up()
	leveled._level_up()
	_expect(leveled.level == 3 and leveled.has_property_id(gift.id)
			and leveled.get_resistance(poison.id) == 50,
			"Two level-ups should grant both feats as their levels cross.")
	leveled.free()

	var xp_fed: Entity = _make_entity(class_data, 1)
	var xp_to_three: int = (
			int(Helper.LEVEL_CHART.get(3, 0))
			- int(Helper.LEVEL_CHART.get(1, 0)))
	_expect(xp_fed.gain_xp(xp_to_three) == 2 and xp_fed.level == 3
			and xp_fed.has_property_id(gift.id)
			and xp_fed.get_resistance(poison.id) == 50,
			"One XP gain crossing both thresholds should grant both feats.")
	xp_fed.free()


func _test_both_fields_and_stacking() -> void:
	var gift: PropertyData = _make_property(&"feat_stack_gift", "Stack Gift")
	var blaze: ResistanceData = _make_resistance(&"feat_blaze", "Blaze")
	var kind: EntityData = _make_kind()
	var innate_entry: ResistanceEntry = ResistanceEntry.new()
	innate_entry.type = blaze
	innate_entry.percent = 25
	kind.resistances = [innate_entry]
	var class_data: ClassData = _make_class([
		_make_feat(1, gift, blaze, 30),
		_make_feat(1, null, blaze, 100),
	])
	var entity: Entity = _make_entity(class_data, 1, kind)
	_expect(entity.has_property_id(gift.id),
			"A feat with both fields should grant its property.")
	_expect(entity.get_resistance(blaze.id) == 100,
			"Feat percents should sum with innate entries and clamp at 100 (got %d)."
			% entity.get_resistance(blaze.id))
	entity.free()

	var curse: ResistanceData = _make_resistance(&"feat_curse", "Curse")
	var cursed_class: ClassData = _make_class([
		_make_feat(1, null, curse, -50),
	])
	var cursed: Entity = _make_entity(cursed_class, 1)
	_expect(cursed.get_resistance(curse.id) == -50,
			"A negative feat percent should sum as a vulnerability.")
	cursed.free()


func _test_level_down_revokes_and_journals() -> void:
	var gift: PropertyData = _make_property(&"feat_down_gift", "Down Gift")
	var ward: ResistanceData = _make_resistance(&"feat_ward", "Ward")
	var class_data: ClassData = _make_class([
		_make_feat(3, gift, ward, 70),
	])
	var entity: Entity = _make_entity(class_data, 3, null, true)
	_expect(entity.has_property_id(gift.id)
			and entity.get_resistance(ward.id) == 70,
			"Fixture should start with both feat grants at level 3.")
	Journal.clear()
	_expect(entity._lose_one_level() and entity.level == 2,
			"The fixture should lose exactly one level.")
	_expect(not entity.has_property_id(gift.id),
			"Losing a level below the feat should revoke its property.")
	_expect(entity.get_resistance(ward.id) == 0,
			"Losing a level below the feat should revoke its resistance.")
	_expect(_journal_contains("lost the talent of Down Gift"),
			"Revoking a feat property should journal the lost talent.")
	entity.free()


func _test_level_up_journals_property() -> void:
	var gift: PropertyData = _make_property(&"feat_up_gift", "Up Gift")
	var class_data: ClassData = _make_class([_make_feat(3, gift)])
	var entity: Entity = _make_entity(class_data, 2, null, true)
	Journal.clear()
	entity._level_up()
	_expect(entity.has_property_id(gift.id),
			"Level-up to the feat level should grant its property.")
	_expect(_journal_contains("acquired the talent of Up Gift"),
			"Granting a feat property should journal the acquired talent.")
	entity.free()


func _test_classless_and_nulls() -> void:
	var classless: Entity = _make_entity(null, 5)
	_expect(classless.get_unlocked_feats().is_empty()
			and classless.get_resistance(&"anything") == 0,
			"A classless entity should unlock no feats.")
	classless.free()

	var empty_feat: FeatData = _make_feat(1)
	var class_data: ClassData = _make_class([null, empty_feat])
	var entity: Entity = _make_entity(class_data, 5)
	_expect(entity.get_unlocked_feats() == [empty_feat],
			"Null feats should be skipped and field-less feats grant nothing.")
	_expect(entity.get_properties().is_empty(),
			"Field-less feats should grant no properties.")
	entity.free()


func _test_anatomy_suppression() -> void:
	var gift: PropertyData = _make_property(&"feat_anatomy_gift", "Body Gift")
	gift.required_anatomy_flag = &"can_see"
	var class_data: ClassData = _make_class([_make_feat(1, gift)])
	var entity: Entity = _make_entity(class_data, 1)
	_expect(entity.get_unlocked_feats().size() == 1,
			"The feat itself should be unlocked even when suppressed.")
	_expect(not entity.has_property_id(gift.id),
			"A feat property whose anatomy requirement is unmet should be suppressed.")
	entity.free()


func _test_panel_annotation() -> void:
	var feat_gift: PropertyData = _make_property(&"feat_panel_gift", "Panel Gift")
	var innate_gift: PropertyData = _make_property(&"panel_innate", "Innate Gift")
	var kind: EntityData = _make_kind()
	kind.properties = [innate_gift]
	var class_data: ClassData = _make_class([_make_feat(1, feat_gift)])
	var entity: Entity = _make_entity(class_data, 1, kind)
	var sources: Array[Dictionary] = entity.get_property_sources()
	_expect(_details_for(sources, feat_gift).has("feat"),
			"A feat-granted property should be annotated as a feat source.")
	_expect(_details_for(sources, innate_gift).is_empty(),
			"An innate-only property should carry no source annotation.")
	entity.free()


func _test_challenge_speed() -> void:
	var quickness: PropertyData = _make_property(&"quickness", "Quickness")
	var class_data: ClassData = _make_class([_make_feat(1, quickness)])
	var feat_entity: Entity = _make_entity(class_data, 1)
	_expect(is_equal_approx(feat_entity.total_speed, 12.5),
			"A quickness feat should raise total speed by 2.5 (got %f)."
			% feat_entity.total_speed)
	_expect(is_equal_approx(feat_entity.get_challenge_speed(), 12.5),
			"Feat quickness is permanent and should count in challenge speed.")
	feat_entity.free()

	var transient_entity: Entity = _make_entity(null, 1)
	var effect: TransientEffectData = TransientEffectData.new()
	effect.properties = [quickness]
	effect.min_turns = 3
	effect.max_turns = 3
	_expect(transient_entity.apply_transient_effects([effect])
			and is_equal_approx(transient_entity.total_speed, 12.5),
			"Fixture transient quickness should raise total speed.")
	_expect(is_equal_approx(transient_entity.get_challenge_speed(), 10.0),
			"Transient-only quickness should be backed out of challenge speed.")
	transient_entity.free()


func _test_duplicate_property_single_effective() -> void:
	var shared: PropertyData = _make_property(&"feat_shared", "Shared Gift")
	var kind: EntityData = _make_kind()
	kind.properties = [shared]
	var class_data: ClassData = _make_class([_make_feat(1, shared)])
	var entity: Entity = _make_entity(class_data, 1, kind)
	var count: int = 0
	for property: PropertyData in entity.get_properties():
		if property and property.id == shared.id:
			count += 1
	_expect(count == 1,
			"A property granted both innately and by a feat should appear once.")
	entity.free()


func _test_confused_strips_feat_property_and_resistance() -> void:
	var gift: PropertyData = _make_property(&"feat_strip_gift", "Strip Gift")
	var ward: ResistanceData = _make_resistance(&"feat_strip_ward", "Strip Ward")
	var feat: FeatData = _make_feat(1, gift, ward, 40)
	var class_data: ClassData = _make_class([feat])

	var actor: Entity = _make_entity(class_data, 1)
	var bystander: Entity = _make_entity(class_data, 1)
	ScrollReading.confused_enchantment(actor, _seeded_rng())
	_expect(actor.lost_innate_property_ids == [gift.id]
			and not actor.has_property_id(gift.id)
			and not actor.has_innate_property_id(gift.id),
			"The confused read should strip the feat property by id.")
	_expect(actor.lost_feat_resistances == [feat]
			and actor.get_resistance(ward.id) == 0,
			"The confused read should strip the feat resistance by feat.")
	_expect(bystander.has_property_id(gift.id)
			and bystander.get_resistance(ward.id) == 40
			and bystander.lost_innate_property_ids.is_empty()
			and bystander.lost_feat_resistances.is_empty(),
			"Another entity of the same class should keep the shared feat grants.")
	_expect(feat.resistance_percent == 40 and class_data.feats.size() == 1,
			"The shared feat resource should be unedited by the strip.")
	actor.free()
	bystander.free()


func _test_manual_loss_sides_are_independent() -> void:
	var gift: PropertyData = _make_property(&"feat_side_gift", "Side Gift")
	var ward: ResistanceData = _make_resistance(&"feat_side_ward", "Side Ward")
	var feat: FeatData = _make_feat(1, gift, ward, 40)
	var class_data: ClassData = _make_class([feat])

	var lost_property: Entity = _make_entity(class_data, 1)
	lost_property.lost_innate_property_ids.append(gift.id)
	lost_property._update_properties()
	_expect(not lost_property.has_property_id(gift.id)
			and lost_property.get_resistance(ward.id) == 40,
			"Losing the feat property id should leave its resistance intact.")
	lost_property.free()

	var lost_resistance: Entity = _make_entity(class_data, 1)
	lost_resistance.lost_feat_resistances.append(feat)
	lost_resistance._update_properties()
	_expect(lost_resistance.has_property_id(gift.id)
			and lost_resistance.get_resistance(ward.id) == 0,
			"Losing the feat resistance should leave its property intact.")
	lost_resistance.free()


func _test_confused_item_duplication_remains() -> void:
	var shared: PropertyData = _make_property(&"feat_item_gift", "Item Gift")
	var finger: AnatomyData = AnatomyData.new()
	finger.id = &"finger"
	finger.name = "Finger"
	var race: RaceData = RaceData.new()
	race.base_speed = 10.0
	race.body = BodyData.new()
	race.body.anatomy = [finger]
	var kind: EntityData = _make_kind()
	kind.race = race
	var class_data: ClassData = _make_class([_make_feat(1, shared)])
	var entity: Entity = _make_entity(class_data, 1, kind)

	var ring_item: Item = Item.new()
	var ring_data: ItemData = ItemData.new()
	ring_data.properties = [shared]
	ring_item.data = ring_data
	entity.equipment[finger] = [ring_item]
	entity._update_properties()
	_expect(entity.has_innate_property_id(shared.id)
			and entity.has_property_id(shared.id),
			"Fixture should have the property innately (feat) and from the ring.")

	ScrollReading.confused_enchantment(entity, _seeded_rng())
	_expect(entity.lost_innate_property_ids == [shared.id]
			and not entity.has_innate_property_id(shared.id),
			"The confused read should strip the feat source of the property.")
	_expect(entity.has_property_id(shared.id),
			"The ring's grant of the same property should remain effective.")

	entity.equipment.erase(finger)
	entity._update_properties()
	_expect(not entity.has_property_id(shared.id),
			"Once unequipped, neither source should leave the property behind.")
	ring_item.free()
	entity.free()


func _test_confused_added_duplication_remains() -> void:
	var shared: PropertyData = _make_property(&"feat_added_gift", "Added Gift")
	var class_data: ClassData = _make_class([_make_feat(1, shared)])
	var entity: Entity = _make_entity(class_data, 1)
	entity.added_properties = [shared]
	_expect(entity.has_property_id(shared.id),
			"Fixture should have the property from feat and added sources.")
	ScrollReading.confused_enchantment(entity, _seeded_rng())
	_expect(entity.lost_innate_property_ids == [shared.id]
			and not entity.has_innate_property_id(shared.id),
			"The confused read should strip the feat source of the property.")
	_expect(entity.has_property_id(shared.id)
			and entity.added_properties.has(shared),
			"The added (potion) grant should remain after the feat strip.")
	entity.free()


func _test_confused_below_level_not_stripped() -> void:
	var gift: PropertyData = _make_property(&"feat_future_gift", "Future Gift")
	var ward: ResistanceData = _make_resistance(&"feat_future_ward", "Future Ward")
	var class_data: ClassData = _make_class([_make_feat(5, gift, ward, 40)])
	var entity: Entity = _make_entity(class_data, 1)
	ScrollReading.confused_enchantment(entity, _seeded_rng())
	_expect(entity.lost_innate_property_ids.is_empty()
			and entity.lost_feat_resistances.is_empty(),
			"A feat above the entity's level should never be stripped early.")
	entity.free()


func _test_authored_barbarian() -> void:
	var barbarian: ClassData = load(
			"res://resources/classes/barbarian.tres") as ClassData
	_expect(barbarian != null and not barbarian.feats.is_empty(),
			"The authored Barbarian class with feats should load.")
	if not barbarian:
		return
	var levels: Array[int] = [1]
	for feat: FeatData in barbarian.feats:
		if not feat:
			continue
		for candidate_level: int in [feat.level - 1, feat.level]:
			if candidate_level >= 1 and not levels.has(candidate_level):
				levels.append(candidate_level)
	for test_level: int in levels:
		var entity: Entity = _make_entity(barbarian, test_level)
		var expected_resistances: Dictionary[StringName, int] = {}
		for feat: FeatData in barbarian.feats:
			if feat and feat.resistance and feat.level <= test_level:
				var resistance_id: StringName = feat.resistance.id
				expected_resistances[resistance_id] = (
						expected_resistances.get(resistance_id, 0)
						+ feat.resistance_percent)
		for feat: FeatData in barbarian.feats:
			if not feat:
				continue
			if feat.property:
				var expected_property: bool = feat.level <= test_level
				_expect(entity.has_property_id(feat.property.id) == expected_property,
						"Barbarian at level %d should %shave feat property %s."
						% [test_level, "" if expected_property else "not ",
								String(feat.property.id)])
			if feat.resistance:
				var expected_percent: int = clampi(
						expected_resistances.get(feat.resistance.id, 0), -200, 100)
				_expect(entity.get_resistance(feat.resistance.id) == expected_percent,
						"Barbarian at level %d should have %d%% resistance to %s (got %d)."
						% [test_level, expected_percent,
								String(feat.resistance.id),
								entity.get_resistance(feat.resistance.id)])
		entity.free()


func _report_and_finish() -> void:
	if failures.is_empty():
		print("Class feat tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _make_property(property_id: StringName, display_name: String) -> PropertyData:
	var property: PropertyData = PropertyData.new()
	property.id = property_id
	property.name = display_name
	return property


func _make_resistance(resistance_id: StringName, display_name: String) -> ResistanceData:
	var resistance: ResistanceData = ResistanceData.new()
	resistance.id = resistance_id
	resistance.name = display_name
	return resistance


func _make_feat(feat_level: int, property: PropertyData = null,
		resistance: ResistanceData = null, percent: int = 100) -> FeatData:
	var feat: FeatData = FeatData.new()
	feat.level = feat_level
	feat.property = property
	feat.resistance = resistance
	feat.resistance_percent = percent
	return feat


func _make_class(feats: Array[FeatData]) -> ClassData:
	var class_data: ClassData = ClassData.new()
	class_data.feats = feats
	return class_data


func _make_kind() -> EntityData:
	var entity_data: EntityData = EntityData.new()
	var race: RaceData = RaceData.new()
	race.base_speed = 10.0
	entity_data.race = race
	var abilities: AbilityScores = AbilityScores.new()
	abilities.set_score(&"CON", 10)
	abilities.set_score(&"WIS", 10)
	entity_data.base_abilities = abilities
	return entity_data


func _make_entity(entity_class_data: ClassData, start_level: int,
		entity_data: EntityData = null, playable: bool = false) -> Entity:
	var entity: Entity = Entity.new()
	entity.data = entity_data if entity_data else _make_kind()
	entity.entity_class = entity_class_data
	entity.level = start_level
	if playable:
		entity.is_playable = true
	entity._update_abilities()
	entity._init_values()
	entity._update_properties()
	return entity


func _seeded_rng() -> RandomNumberGenerator:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 4242
	return rng


func _journal_contains(fragment: String) -> bool:
	for entry: String in Journal.entries:
		if entry.contains(fragment):
			return true
	return false


func _details_for(sources: Array[Dictionary],
		property: PropertyData) -> PackedStringArray:
	for source: Dictionary in sources:
		if (source.get("property") as PropertyData) == property:
			var details: PackedStringArray = source["item_names"]
			return details
	return PackedStringArray()


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
