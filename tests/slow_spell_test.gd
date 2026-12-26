extends Node

## Slow spell and the TRANSIENT magic kind (new-features-04 phase 4):
## casting Slow commits mana and flies a projectile, and the slowness
## transient lands on arrival (phase 3 impact path), auto-hit. A
## free_action target is IMMUNE with no mana refund, an invalid
## direction spends nothing, and wand/scroll SELF transients apply to
## the caster at once. Expectations derive from the authored Slow
## spell, its tiers and the authored properties.

## The real set_active_player/after_item_change drive HUD updates this
## bare test universe has no HUD for; the action layer only needs the
## current-player assignment they skip.
class SlowTestUniverse:
	extends Universe

	func set_active_player(_entity: Entity) -> void:
		pass

	func after_item_change() -> void:
		pass


var failures: PackedStringArray = []
var _main_hand: AnatomyData = null
var _mouth: AnatomyData = null
var _literacy_skill: SkillData = null
var _human_body: BodyData = null
var _slowness: PropertyData = null
var _charm: PropertyData = null
var _free_action: PropertyData = null
var _slow_spell: SpellData = null
var _race_data: RaceData = null
var _caster_data: EntityData = null
var _level: Level = null
var _board: Board = null
var _actions: EntityActions = null
var _universe: Universe = null
var _created_items: Array[Item] = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_main_hand = load(
			"res://resources/bodyparts/shared/main_hand.tres") as AnatomyData
	_mouth = load(
			"res://resources/bodyparts/flesh/mouth.tres") as AnatomyData
	_literacy_skill = load(
			"res://resources/skills/literacy.tres") as SkillData
	_human_body = load(
			"res://resources/bodies/human_flesh.tres") as BodyData
	_slowness = load(
			"res://resources/properties/slowness.tres") as PropertyData
	_charm = load(
			"res://resources/properties/charm.tres") as PropertyData
	_free_action = load(
			"res://resources/properties/free_action.tres") as PropertyData
	_slow_spell = load(
			"res://resources/spells/enchantment/slow.tres") as SpellData
	_expect(_main_hand != null and _mouth != null
			and _literacy_skill != null and _human_body != null
			and _slowness != null and _charm != null
			and _free_action != null and _slow_spell != null,
			"Slow spell test content should load.")
	if (_main_hand and _mouth and _literacy_skill and _human_body
			and _slowness and _charm and _free_action and _slow_spell):
		_race_data = RaceData.new()
		_race_data.base_speed = 5.0
		_race_data.body = BodyData.new()
		_race_data.body.anatomy = [_main_hand, _mouth]
		_caster_data = EntityData.new()
		_caster_data.race = _race_data
		await _test_slow_lands_on_arrival()
		await _test_innate_slowness_has_no_hourglass()
		await _test_both_badges_share_one_row()
		await _test_slow_immune_free_action()
		await _test_invalid_direction_keeps_mana()
		await _test_wand_self_transient()
		await _test_scroll_self_transient()

	for item: Item in _created_items:
		if is_instance_valid(item):
			item.free()
	if failures.is_empty():
		print("Slow spell tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _test_slow_lands_on_arrival() -> void:
	_setup_world()
	var caster: Entity = _make_caster("Aria", Vector2i(0, 0))
	var target: Entity = _make_entity("Goblin", _caster_data, Vector2i(3, 0))
	target.max_hit_points = 50
	target.hit_points = 50
	var tier_transient: TransientEffectData = (
			Spells.get_effect(_slow_spell, caster).transients[0])
	_observe_from(caster)
	_begin_action(caster)
	Journal.clear()
	var speed_before: float = target.get_effective_speed()
	var mana_before: int = caster.mana_points
	_expect(_actions.cast_spell(caster, _slow_spell, Vector2i.RIGHT),
			"Casting Slow should succeed.")
	_expect(caster.mana_points == mana_before - _slow_spell.mana_cost,
			"Casting Slow should spend its authored mana cost at once.")
	_expect(Journal.entries.size() == 1
			and Journal.entries[0] == "Aria cast Slow.",
			"Only the cast line should journal before arrival.")
	_expect(_actions.has_pending_impacts()
			and not target.has_property_id(&"slowness")
			and is_equal_approx(target.get_effective_speed(), speed_before),
			"The target should be unaffected right after the cast.")
	_actions.flush_pending_impacts()
	_expect(not _actions.has_pending_impacts(),
			"Flushing should settle the Slow impact.")
	_expect(target.has_property_id(&"slowness"),
			"The target should gain slowness on arrival.")
	_expect(is_equal_approx(
			target.get_effective_speed(), speed_before - 2.5),
			"Slowness should reduce the target's effective speed by 2.5 "
			+ "on arrival.")
	var turns_remaining: int = _transient_turns_remaining(
			target, tier_transient)
	_expect(turns_remaining >= tier_transient.min_turns
			and turns_remaining <= tier_transient.max_turns,
			"The applied duration should lie within the authored tier "
			+ "band %d..%d (got %d)."
			% [tier_transient.min_turns, tier_transient.max_turns,
					turns_remaining])
	var icon: Sprite2D = _slowness_icon(target)
	_expect(icon != null and icon.visible
			and icon.texture == _slowness.overlay_visual
			and icon.modulate == Entity.SLOWNESS_ICON_TINT,
			"The target should show the authored slowness overlay icon.")
	_expect(_badge_turns_text(icon) == str(turns_remaining),
			"The hourglass should show the turns remaining.")
	target.tick_transient_effects()
	target.tick_transient_effects()
	_expect(_badge_turns_text(icon)
			== str(_transient_turns_remaining(target, tier_transient)),
			"The hourglass's turns should tick down with the effect.")
	target.show_floating_label("TEST")
	var raised_label: FloatingLabel = _last_floating_label()
	_expect(raised_label != null
			and raised_label.global_position.y
					< target.global_position.y - 72.0,
			"A floating label should spawn above the badge row.")
	for _tick: int in range(tier_transient.max_turns + 2):
		target.tick_transient_effects()
	_expect(not target.has_property_id(&"slowness")
			and icon != null and not icon.visible,
			"The hourglass should hide when slowness expires.")
	_expect(Journal.entries.size() == 2
			and Journal.entries[1] == "Aria affected Goblin with Slow.",
			"The result line should journal on arrival.")
	_teardown_world()


func _test_innate_slowness_has_no_hourglass() -> void:
	_setup_world()
	var innate_data: EntityData = EntityData.new()
	innate_data.race = _race_data
	innate_data.properties = [_slowness]
	var target: Entity = _make_entity("Tortoise", innate_data, Vector2i(0, 10))
	_expect(target.has_property_id(&"slowness"),
			"Precondition: the target should be innately slowed.")
	# A transient Slow on an innate property is a no-op and, with no timed
	# source, there are no turns to count down in an hourglass.
	target.apply_transient_effects([_make_slowness_transient(2, 2)])
	var icon: Sprite2D = _slowness_icon(target)
	_expect(icon == null or not icon.visible,
			"Innate slowness should show no hourglass.")
	_teardown_world()


func _test_both_badges_share_one_row() -> void:
	_setup_world()
	var both_data: EntityData = EntityData.new()
	both_data.race = _race_data
	both_data.body = _human_body
	var target: Entity = _make_entity("Goblin", both_data, Vector2i(0, 20))
	var charm_transient: TransientEffectData = TransientEffectData.new()
	charm_transient.properties = [_charm]
	charm_transient.min_turns = 5
	charm_transient.max_turns = 5
	# Slowness applies first; charm still takes the row's first slot.
	_expect(target.apply_transient_effects(
			[_make_slowness_transient(3, 3), charm_transient]),
			"Both transients should apply.")
	_expect(target.has_property_id(&"slowness")
			and target.has_property_id(&"charm"),
			"Precondition: both properties should be effective.")
	var slowness_icon: Sprite2D = _slowness_icon(target)
	var charm_icon: Sprite2D = _badge_icon(target, "charm")
	_expect(slowness_icon != null and slowness_icon.visible
			and _badge_turns_text(slowness_icon) == "3",
			"The hourglass should show alongside charm.")
	_expect(charm_icon != null and charm_icon.visible
			and _badge_turns_text(charm_icon) == "5",
			"The heart should show alongside slowness.")
	var charm_badge: Node2D = charm_icon.get_parent() as Node2D
	var slowness_badge: Node2D = slowness_icon.get_parent() as Node2D
	_expect(charm_badge.position.x < slowness_badge.position.x
			and is_equal_approx(
					charm_badge.position.y, slowness_badge.position.y),
			"Charm should sit left of slowness in one centred row.")
	_teardown_world()


func _test_slow_immune_free_action() -> void:
	_setup_world()
	var caster: Entity = _make_caster("Aria", Vector2i(0, 10))
	var target: Entity = _make_entity("Goblin", _caster_data, Vector2i(3, 10))
	target.max_hit_points = 50
	target.hit_points = 50
	target.add_property(_free_action)
	_observe_from(caster)
	_begin_action(caster)
	Journal.clear()
	var speed_before: float = target.get_effective_speed()
	var mana_before: int = caster.mana_points
	_expect(_actions.cast_spell(caster, _slow_spell, Vector2i.RIGHT),
			"Casting Slow at a free_action target should succeed.")
	_actions.flush_pending_impacts()
	await get_tree().process_frame
	_expect(not target.has_property_id(&"slowness")
			and is_equal_approx(target.get_effective_speed(), speed_before),
			"A free_action target should keep its speed.")
	_expect(caster.mana_points == mana_before - _slow_spell.mana_cost,
			"An immune hit should not refund the mana.")
	_expect(_label_texts().has("IMMUNE"),
			"The immune target should show the IMMUNE label.")
	_expect(Journal.entries.size() == 2
			and Journal.entries[1].contains("had no effect on Goblin"),
			"The blocked impact should journal no effect.")
	_teardown_world()


func _test_invalid_direction_keeps_mana() -> void:
	_setup_world()
	var caster: Entity = _make_caster("Aria", Vector2i(0, 20))
	var wall: TerrainData = TerrainData.new()
	wall.walkable = false
	_board.set_terrain(Vector2i(1, 20), wall)
	_observe_from(caster)
	_begin_action(caster)
	Journal.clear()
	var mana_before: int = caster.mana_points
	_expect(not _actions.cast_spell(caster, _slow_spell, Vector2i(1, 1)),
			"A corner-blocked Slow cast should be refused.")
	_expect(caster.mana_points == mana_before
			and not _actions.has_acted()
			and not _actions.has_pending_impacts(),
			"An invalid direction should spend no mana and no turn.")
	_teardown_world()


func _test_wand_self_transient() -> void:
	_setup_world()
	var caster: Entity = _make_caster("Aria", Vector2i(0, 30))
	caster.max_hit_points = 50
	caster.hit_points = 50
	var wand: Wand = _make_transient_wand(
			Helper.SpellTarget.SELF, _make_slowness_transient(2, 2))
	_equip(caster, wand)
	_observe_from(caster)
	_begin_action(caster)
	Journal.clear()
	var speed_before: float = caster.get_effective_speed()
	_expect(_actions.zap_wand(caster, wand, Vector2i.ZERO),
			"A SELF transient wand zap should succeed.")
	_expect(wand.get_charges() == 3 and _actions.has_acted()
			and not _actions.has_pending_impacts(),
			"The zap should spend its charge and turn at once.")
	_expect(caster.has_property_id(&"slowness")
			and is_equal_approx(
					caster.get_effective_speed(), speed_before - 2.5),
			"The caster should gain slowness immediately.")
	_expect(Journal.entries.size() == 2
			and Journal.entries[1]
					== "Aria affected themselves with the Test Wand.",
			"The self result should journal reflexively.")
	_teardown_world()


func _test_scroll_self_transient() -> void:
	_setup_world()
	var reader_data: EntityData = EntityData.new()
	reader_data.race = _race_data
	reader_data.body = _human_body
	var reader: Entity = _make_entity("Aria", reader_data, Vector2i(0, 40))
	reader.max_hit_points = 50
	reader.hit_points = 50
	reader.skills[_literacy_skill] = SkillProgression.min_value()
	_observe_from(reader)
	_begin_action(reader)
	Journal.clear()
	var speed_before: float = reader.get_effective_speed()

	var direction_item: Item = _make_scroll_item(
			Helper.SpellTarget.DIRECTION)
	reader.inventory.append(direction_item)
	_expect(not _actions.read(reader, direction_item),
			"A DIRECTION transient scroll should not read.")
	_expect(reader.inventory.has(direction_item)
			and not reader.has_property_id(&"slowness")
			and not _actions.has_acted(),
			"A refused directional scroll should spend nothing.")

	var self_item: Item = _make_scroll_item(Helper.SpellTarget.SELF)
	reader.inventory.append(self_item)
	Journal.clear()
	_expect(_actions.read(reader, self_item),
			"A SELF transient scroll should read.")
	_expect(reader.has_property_id(&"slowness")
			and is_equal_approx(
					reader.get_effective_speed(), speed_before - 2.5),
			"The reader should gain slowness immediately.")
	_expect(not reader.inventory.has(self_item) and _actions.has_acted(),
			"A read scroll should be consumed and spend the turn.")
	_expect(Journal.entries.has(
			"Aria affected themselves with Scroll of Slowing."),
			"The scroll result should journal reflexively.")
	_teardown_world()


func _setup_world() -> void:
	_level = Level.new()
	_board = Board.new()
	_board.name = "Board"
	_level.add_child(_board)
	var entities_node: Node2D = Node2D.new()
	entities_node.name = "Entities"
	_level.add_child(entities_node)
	add_child(_level)
	_level.ensure_references()
	_actions = EntityActions.new()
	add_child(_actions)
	_actions.board = _board
	_universe = SlowTestUniverse.new()
	_universe.active_level = _level
	_actions.universe = _universe


func _teardown_world() -> void:
	Journal.speaker = null
	Journal.clear()
	if is_instance_valid(_actions):
		_actions.free()
	_actions = null
	if is_instance_valid(_universe):
		_universe.free()
	_universe = null
	if is_instance_valid(_level):
		_level.free()
	_level = null
	_board = null


func _observe_from(observer: Entity) -> void:
	_universe.party = [observer]
	_universe.current_player_entity = observer


func _make_caster(entity_display_name: String, origin: Vector2i) -> Entity:
	var caster: Entity = _make_entity(
			entity_display_name, _caster_data, origin)
	caster.known_spells.append(_slow_spell)
	caster.max_mana_points = 50
	caster.mana_points = 50
	return caster


func _make_entity(entity_display_name: String, entity_data: EntityData,
		origin: Vector2i) -> Entity:
	var entity: Entity = Entity.new()
	entity.data = entity_data
	entity.display_name = entity_display_name
	entity.max_hit_points = 50
	entity.hit_points = 50
	_level.get_node("Entities").add_child(entity)
	_board.place(entity, origin)
	return entity


func _make_slowness_transient(min_turns: int, max_turns: int) -> TransientEffectData:
	var transient: TransientEffectData = TransientEffectData.new()
	transient.properties = [_slowness]
	transient.min_turns = min_turns
	transient.max_turns = max_turns
	return transient


func _make_transient_wand(target: Helper.SpellTarget,
		transient: TransientEffectData) -> Wand:
	var effect: MysticEffectData = MysticEffectData.new()
	effect.kind = MagicEffectData.Kind.TRANSIENT
	effect.target_kind = target
	effect.transients = [transient]
	var wand_data: WandData = WandData.new()
	wand_data.name = "Test Wand"
	wand_data.max_charges = 10
	wand_data.effects = [effect]
	var wand: Wand = Wand.new()
	wand.data = wand_data
	wand.charges = 4
	_created_items.append(wand)
	return wand


func _make_scroll_item(target: Helper.SpellTarget) -> Item:
	var effect: MysticEffectData = MysticEffectData.new()
	effect.kind = MagicEffectData.Kind.TRANSIENT
	effect.target_kind = target
	effect.transients = [_make_slowness_transient(2, 2)]
	var scroll_data: ScrollData = ScrollData.new()
	scroll_data.name = "Scroll of Slowing"
	scroll_data.effects = [effect]
	var item: Item = Item.new()
	item.data = scroll_data
	_created_items.append(item)
	return item


func _equip(entity: Entity, item: Item) -> void:
	var slot_items: Array = entity.equipment.get(_main_hand, [])
	slot_items.append(item)
	entity.equipment[_main_hand] = slot_items
	item.is_equipped = true


func _begin_action(actor: Entity) -> void:
	_actions.begin_turn(actor)
	_actions.board = _board


func _transient_turns_remaining(target: Entity,
		transient: TransientEffectData) -> int:
	for entry: Dictionary in target.active_transient_effects:
		if entry.get("effect") == transient:
			return int(entry.get("turns_remaining", 0))
	return -1


func _slowness_icon(target: Entity) -> Sprite2D:
	return _badge_icon(target, "slowness")


func _badge_icon(target: Entity, property_id: String) -> Sprite2D:
	var badge: Node = target.find_child(property_id, true, false)
	if badge:
		return badge.get_node_or_null("Icon") as Sprite2D
	return null


func _badge_turns_text(icon: Sprite2D) -> String:
	if not icon or not icon.get_parent():
		return ""
	var turns_label: Label = icon.get_parent().get_node_or_null(
			"TurnsLabel") as Label
	return turns_label.text if turns_label else ""


func _last_floating_label() -> FloatingLabel:
	var result: FloatingLabel = null
	for child: Node in _level.get_children():
		if child is FloatingLabel:
			result = child as FloatingLabel
	return result


func _label_texts() -> Array[String]:
	var result: Array[String] = []
	for child: Node in _level.get_children():
		if child is FloatingLabel:
			var label_node: Label = (child as FloatingLabel).get_node_or_null(
					"Label") as Label
			if label_node:
				result.append(label_node.text)
	return result


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)
