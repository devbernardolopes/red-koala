extends Node

## Charm spell (TRANSIENT with a WIS save and a team override): a failed
## save charms the target — the charm property applies and the target's
## effective team becomes the caster's, while its authored team never
## changes. A successful save shows RESISTED, Clarity and mindless bodies
## block the property, playable party members are immune, an already
## friendly target is unaffected, reapplication resets (never stacks)
## the duration, another team's recast steals the override, and expiry
## drops it. Expectations derive from the authored Charm spell, its
## tiers and the authored properties.

class CharmTestUniverse:
	extends Universe

	func set_active_player(_entity: Entity) -> void:
		pass

	func after_item_change() -> void:
		pass


var failures: PackedStringArray = []
var _main_hand: AnatomyData = null
var _mouth: AnatomyData = null
var _mind: AnatomyData = null
var _clarity: PropertyData = null
var _charm_spell: SpellData = null
var _mindful_data: EntityData = null
var _mindless_data: EntityData = null
var _level: Level = null
var _board: Board = null
var _actions: EntityActions = null
var _universe: Universe = null


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_main_hand = load(
			"res://resources/bodyparts/shared/main_hand.tres") as AnatomyData
	_mouth = load(
			"res://resources/bodyparts/flesh/mouth.tres") as AnatomyData
	_mind = load(
			"res://resources/bodyparts/shared/mind.tres") as AnatomyData
	_clarity = load(
			"res://resources/properties/clarity.tres") as PropertyData
	_charm_spell = load(
			"res://resources/spells/enchantment/charm.tres") as SpellData
	_expect(_main_hand != null and _mouth != null and _mind != null
			and _clarity != null and _charm_spell != null,
			"Charm spell test content should load.")
	if (_main_hand and _mouth and _mind and _clarity and _charm_spell):
		_expect(_mind.can_be_charmed,
				"Authored mind should be charmable.")
		_mindful_data = _make_data([_main_hand, _mouth, _mind])
		_mindless_data = _make_data([_main_hand, _mouth])
		await _test_charm_lands_and_overrides_team()
		await _test_successful_save_resists()
		await _test_clarity_immune()
		await _test_mindless_no_effect()
		await _test_playable_immune()
		await _test_friendly_target_no_effect()
		await _test_reapplication_resets_duration()
		await _test_steal_and_expiry_restores()
		await _test_heart_icon_tints()
		await _test_break_on_own_team_attack()
		await _test_no_break_on_hostile_attack()

	for failure: String in failures:
		push_error(failure)
	if failures.is_empty():
		print("Charm spell tests passed.")
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _test_charm_lands_and_overrides_team() -> void:
	_setup_world()
	var caster: Entity = _make_caster("Aria", Vector2i(0, 0),
			Helper.EntityTeam.FRIEND)
	_force_save_fail(caster)
	var target: Entity = _make_entity("Goblin", _mindful_data, Vector2i(1, 0))
	target.team = Helper.EntityTeam.NEUTRAL
	_force_save_fail(target)
	_expect(_cast(caster, Vector2i.RIGHT),
			"Casting Charm should succeed.")
	_expect(target.has_property_id(&"charm"),
			"The target should gain the charm property.")
	_expect(target.get_effective_team() == Helper.EntityTeam.FRIEND,
			"The target should count as the caster's team.")
	_expect(target.team == Helper.EntityTeam.NEUTRAL,
			"The target's authored team should never change.")
	var tier_transient: TransientEffectData = (
			Spells.get_effect(_charm_spell, caster).transients[0])
	var turns: int = _turns_remaining(target)
	_expect(turns >= tier_transient.min_turns
			and turns <= tier_transient.max_turns,
			"The applied duration should lie within the authored tier "
			+ "band %d..%d (got %d)."
			% [tier_transient.min_turns, tier_transient.max_turns, turns])
	_expect(Journal.entries.size() == 2
			and Journal.entries[1] == "Aria affected Goblin with Charm.",
			"The result line should journal on arrival.")
	_teardown_world()


func _test_successful_save_resists() -> void:
	_setup_world()
	var caster: Entity = _make_caster("Aria", Vector2i(0, 10),
			Helper.EntityTeam.FRIEND)
	caster.abilities[&"CHA"] = 3
	var target: Entity = _make_entity("Goblin", _mindful_data, Vector2i(1, 10))
	target.team = Helper.EntityTeam.NEUTRAL
	target.abilities[&"WIS"] = 30
	_expect(_cast(caster, Vector2i.RIGHT),
			"Casting Charm at a resolute target should succeed.")
	await get_tree().process_frame
	_expect(not target.has_property_id(&"charm")
			and target.get_effective_team() == Helper.EntityTeam.NEUTRAL,
			"A successful save should leave the target unaffected.")
	_expect(_label_texts().has("RESISTED"),
			"A successful save should show the RESISTED label.")
	_expect(Journal.entries.size() == 2
			and Journal.entries[1].contains("had no effect on Goblin"),
			"The resisted impact should journal no effect.")
	_teardown_world()


func _test_clarity_immune() -> void:
	_setup_world()
	var caster: Entity = _make_caster("Aria", Vector2i(0, 20),
			Helper.EntityTeam.FRIEND)
	_force_save_fail(caster)
	var target: Entity = _make_entity("Goblin", _mindful_data, Vector2i(1, 20))
	target.team = Helper.EntityTeam.NEUTRAL
	_force_save_fail(target)
	target.add_property(_clarity)
	_expect(_cast(caster, Vector2i.RIGHT),
			"Casting Charm at a clarity target should succeed.")
	await get_tree().process_frame
	_expect(not target.has_property_id(&"charm")
			and target.get_effective_team() == Helper.EntityTeam.NEUTRAL,
			"Clarity should make the target immune to Charm.")
	_expect(_label_texts().has("IMMUNE"),
			"The immune target should show the IMMUNE label.")
	_teardown_world()


func _test_mindless_no_effect() -> void:
	_setup_world()
	var caster: Entity = _make_caster("Aria", Vector2i(0, 30),
			Helper.EntityTeam.FRIEND)
	_force_save_fail(caster)
	var target: Entity = _make_entity("Goblin", _mindless_data, Vector2i(1, 30))
	target.team = Helper.EntityTeam.NEUTRAL
	_force_save_fail(target)
	_expect(_cast(caster, Vector2i.RIGHT),
			"Casting Charm at a mindless target should succeed.")
	await get_tree().process_frame
	_expect(not target.has_property_id(&"charm")
			and target.get_effective_team() == Helper.EntityTeam.NEUTRAL,
			"A body with no charmable part should be unaffected.")
	_expect(_label_texts().has("MINDLESS"),
			"The mindless target should show the MINDLESS label.")
	_teardown_world()


func _test_playable_immune() -> void:
	_setup_world()
	var caster: Entity = _make_caster("Aria", Vector2i(0, 40),
			Helper.EntityTeam.FRIEND)
	_force_save_fail(caster)
	var target: Entity = _make_entity("Goblin", _mindful_data, Vector2i(1, 40))
	target.team = Helper.EntityTeam.NEUTRAL
	_force_save_fail(target)
	target.is_playable = true
	_expect(_cast(caster, Vector2i.RIGHT),
			"Casting Charm at a playable target should succeed.")
	await get_tree().process_frame
	_expect(not target.has_property_id(&"charm")
			and target.get_effective_team() == Helper.EntityTeam.NEUTRAL,
			"A playable entity should be immune to Charm.")
	_expect(_label_texts().has("IMMUNE"),
			"The playable target should show the IMMUNE label.")
	_teardown_world()


func _test_friendly_target_no_effect() -> void:
	_setup_world()
	var caster: Entity = _make_caster("Aria", Vector2i(0, 50),
			Helper.EntityTeam.FRIEND)
	_force_save_fail(caster)
	var target: Entity = _make_entity("Ally", _mindful_data, Vector2i(1, 50))
	target.team = Helper.EntityTeam.FRIEND
	_force_save_fail(target)
	_expect(_cast(caster, Vector2i.RIGHT),
			"Casting Charm at a friendly target should succeed.")
	_expect(not target.has_property_id(&"charm")
			and _turns_remaining(target) < 0,
			"An already friendly target should not be charmed.")
	_expect(Journal.entries.size() == 2
			and Journal.entries[1].contains("had no effect on Ally"),
			"The friendly impact should journal no effect.")
	_teardown_world()


func _test_reapplication_resets_duration() -> void:
	_setup_world()
	var caster: Entity = _make_caster("Aria", Vector2i(0, 60),
			Helper.EntityTeam.FRIEND)
	_force_save_fail(caster)
	var target: Entity = _make_entity("Goblin", _mindful_data, Vector2i(1, 60))
	target.team = Helper.EntityTeam.NEUTRAL
	_force_save_fail(target)
	_expect(_cast(caster, Vector2i.RIGHT), "The first Charm should land.")
	for index: int in target.active_transient_effects.size():
		if target.active_transient_effects[index].has("team_override_team"):
			target.active_transient_effects[index]["turns_remaining"] = 99
	_expect(_cast(caster, Vector2i.RIGHT),
			"Recasting Charm should succeed.")
	var tier_transient: TransientEffectData = (
			Spells.get_effect(_charm_spell, caster).transients[0])
	var turns: int = _turns_remaining(target)
	_expect(turns >= tier_transient.min_turns
			and turns <= tier_transient.max_turns,
			"Recasting should reset the duration to the authored band "
			+ "%d..%d, not stack (got %d)."
			% [tier_transient.min_turns, tier_transient.max_turns, turns])
	_teardown_world()


func _test_steal_and_expiry_restores() -> void:
	_setup_world()
	var friend_caster: Entity = _make_caster("Aria", Vector2i(0, 70),
			Helper.EntityTeam.FRIEND)
	_force_save_fail(friend_caster)
	var foe_caster: Entity = _make_caster("Shaman", Vector2i(2, 70),
			Helper.EntityTeam.FOE)
	_force_save_fail(foe_caster)
	var target: Entity = _make_entity("Goblin", _mindful_data, Vector2i(1, 70))
	target.team = Helper.EntityTeam.NEUTRAL
	_force_save_fail(target)
	_expect(_cast(friend_caster, Vector2i.RIGHT),
			"The friendly Charm should land.")
	_expect(target.get_effective_team() == Helper.EntityTeam.FRIEND,
			"The target should count as FRIEND after the first cast.")
	_expect(_cast(foe_caster, Vector2i.LEFT),
			"The hostile recast should succeed.")
	_expect(target.get_effective_team() == Helper.EntityTeam.FOE,
			"The hostile recast should steal the override.")
	_expect(target.team == Helper.EntityTeam.NEUTRAL,
			"The authored team should stay NEUTRAL throughout.")
	var tier_transient: TransientEffectData = (
			Spells.get_effect(_charm_spell, foe_caster).transients[0])
	# One tick is absorbed by the fresh flag, so expiry takes one more
	# tick than the authored duration.
	for _tick: int in range(tier_transient.max_turns + 1):
		target.tick_transient_effects()
	_expect(_turns_remaining(target) < 0
			and not target.has_property_id(&"charm"),
			"The charm should expire after its authored duration.")
	_expect(target.get_effective_team() == Helper.EntityTeam.NEUTRAL,
			"Expiry should restore the authored team as effective.")
	_teardown_world()


func _test_heart_icon_tints() -> void:
	_setup_world()
	var friend_caster: Entity = _make_caster("Aria", Vector2i(0, 80),
			Helper.EntityTeam.FRIEND)
	friend_caster.is_playable = true
	_force_save_fail(friend_caster)
	var foe_caster: Entity = _make_caster("Shaman", Vector2i(2, 80),
			Helper.EntityTeam.FOE)
	_force_save_fail(foe_caster)
	var target: Entity = _make_entity("Goblin", _mindful_data, Vector2i(1, 80))
	target.team = Helper.EntityTeam.NEUTRAL
	_force_save_fail(target)
	var icon: Sprite2D = _charm_icon(target)
	_expect(icon == null or not icon.visible,
			"The heart should start hidden.")
	_expect(_cast(friend_caster, Vector2i.RIGHT),
			"The playable Charm should land.")
	icon = _charm_icon(target)
	_expect(icon != null and icon.visible
			and icon.modulate == Entity.CHARM_HEART_COLOR_PLAYABLE,
			"A playable caster's charm should show the pink heart.")
	_expect(_badge_turns_text(icon) == str(_turns_remaining(target)),
			"The heart should show the charm's turns remaining.")
	# The first tick only clears the fresh flag; the second spends a turn.
	target.tick_transient_effects()
	target.tick_transient_effects()
	_expect(_badge_turns_text(icon) == str(_turns_remaining(target)),
			"The heart's turns should tick down with the effect.")
	_expect(_cast(foe_caster, Vector2i.LEFT),
			"The CPU recast should succeed.")
	_expect(icon.visible
			and icon.modulate == Entity.CHARM_HEART_COLOR_CPU,
			"A CPU caster's charm should show the violet heart.")
	var tier_transient: TransientEffectData = (
			Spells.get_effect(_charm_spell, foe_caster).transients[0])
	for _tick: int in range(tier_transient.max_turns + 1):
		target.tick_transient_effects()
	_expect(not icon.visible, "The heart should hide when charm expires.")
	_teardown_world()


func _test_break_on_own_team_attack() -> void:
	_setup_world()
	var caster: Entity = _make_caster("Aria", Vector2i(0, 90),
			Helper.EntityTeam.FRIEND)
	_force_save_fail(caster)
	var target: Entity = _make_entity("Goblin", _mindful_data, Vector2i(1, 90))
	target.max_hit_points = 200
	target.hit_points = 200
	target.team = Helper.EntityTeam.NEUTRAL
	_force_save_fail(target)
	var attacker: Entity = _make_entity("Knight", _mindful_data,
			Vector2i(1, 91))
	attacker.team = Helper.EntityTeam.FRIEND
	attacker.abilities[&"STR"] = 30
	_expect(_cast(caster, Vector2i.RIGHT), "The Charm should land.")
	_expect(target.get_effective_team() == Helper.EntityTeam.FRIEND,
			"The target should count as FRIEND before the attack.")
	var attempts: int = 0
	while (target.has_property_id(&"charm") and attempts < 10):
		_attack(attacker, target, attempts)
		attempts += 1
	_expect(target.hit_points < 200,
			"The own-team attacker should have landed a hit.")
	_expect(not target.has_property_id(&"charm"),
			"An own-team hit should break the charm.")
	_expect(target.get_effective_team() == Helper.EntityTeam.NEUTRAL,
			"Breaking should restore the authored team as effective.")
	var icon: Sprite2D = _charm_icon(target)
	_expect(icon != null and not icon.visible,
			"The heart should hide when the charm breaks.")
	var journaled_break: bool = false
	for line: String in Journal.entries:
		if line.contains("no longer charmed"):
			journaled_break = true
	_expect(journaled_break,
			"Breaking the charm should journal the break.")
	_teardown_world()


func _test_no_break_on_hostile_attack() -> void:
	_setup_world()
	var caster: Entity = _make_caster("Aria", Vector2i(0, 100),
			Helper.EntityTeam.FRIEND)
	_force_save_fail(caster)
	var target: Entity = _make_entity("Goblin", _mindful_data, Vector2i(1, 100))
	target.max_hit_points = 200
	target.hit_points = 200
	target.team = Helper.EntityTeam.NEUTRAL
	_force_save_fail(target)
	var attacker: Entity = _make_entity("Orc", _mindful_data, Vector2i(1, 101))
	attacker.team = Helper.EntityTeam.FOE
	attacker.abilities[&"STR"] = 30
	_expect(_cast(caster, Vector2i.RIGHT), "The Charm should land.")
	var attempts: int = 0
	while (target.hit_points >= 200 and attempts < 10):
		_attack(attacker, target, attempts)
		attempts += 1
	_expect(target.hit_points < 200,
			"The hostile attacker should have landed a hit.")
	_expect(target.has_property_id(&"charm")
			and target.get_effective_team() == Helper.EntityTeam.FRIEND,
			"A hostile hit should leave the charm in place.")
	_teardown_world()


## Pins the save outcome: a CHA 30 caster's DC beats a WIS 3 target on
## every die face, so no RNG seeding is needed.
func _force_save_fail(caster_or_target: Entity) -> void:
	caster_or_target.abilities[&"CHA"] = 30
	caster_or_target.abilities[&"WIS"] = 3


func _cast(caster: Entity, direction: Vector2i) -> bool:
	_observe_from(caster)
	_begin_action(caster)
	Journal.clear()
	var cast_ok: bool = _actions.cast_spell(caster, _charm_spell, direction)
	_actions.flush_pending_impacts()
	return cast_ok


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
	_universe = CharmTestUniverse.new()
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


func _make_data(anatomy: Array[AnatomyData]) -> EntityData:
	var race_data: RaceData = RaceData.new()
	race_data.base_speed = 5.0
	race_data.body = BodyData.new()
	race_data.body.anatomy = anatomy
	var entity_data: EntityData = EntityData.new()
	entity_data.race = race_data
	return entity_data


func _make_caster(entity_display_name: String, origin: Vector2i,
		entity_team: Helper.EntityTeam) -> Entity:
	var caster: Entity = _make_entity(
			entity_display_name, _mindful_data, origin)
	caster.team = entity_team
	caster.known_spells.append(_charm_spell)
	caster.max_mana_points = 500
	caster.mana_points = 500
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


func _begin_action(actor: Entity) -> void:
	_actions.begin_turn(actor)
	_actions.board = _board


func _attack(attacker: Entity, target: Entity, attempt: int = 0) -> void:
	_observe_from(attacker)
	_begin_action(attacker)
	Journal.clear()
	Dice.seed_rng(424242 + attempt)
	_actions.attack(attacker, target)
	_actions.flush_pending_impacts()


func _charm_icon(target: Entity) -> Sprite2D:
	var badge: Node = target.find_child("charm", true, false)
	if badge:
		return badge.get_node_or_null("Icon") as Sprite2D
	return null


func _badge_turns_text(icon: Sprite2D) -> String:
	if not icon or not icon.get_parent():
		return ""
	var turns_label: Label = icon.get_parent().get_node_or_null(
			"TurnsLabel") as Label
	return turns_label.text if turns_label else ""


func _turns_remaining(target: Entity) -> int:
	for entry: Dictionary in target.active_transient_effects:
		if entry.has("team_override_team"):
			return int(entry.get("turns_remaining", 0))
	return -1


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
