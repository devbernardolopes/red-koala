extends Node

var failures: PackedStringArray = []
var _main_hand: AnatomyData = null
var _offhand: AnatomyData = null
var _quiver: AnatomyData = null
var _fire_element: ResistanceData = null
var _fire_projectile_scene: PackedScene = null
var _race_data: RaceData = null
var _caster_data: EntityData = null
var _level: Level = null
var _board: Board = null
var _actions: EntityActions = null
var _created_entities: Array[Entity] = []
var _created_items: Array[Item] = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_main_hand = load(
			"res://resources/bodyparts/shared/main_hand.tres") as AnatomyData
	_offhand = load(
			"res://resources/bodyparts/shared/offhand.tres") as AnatomyData
	_quiver = load(
			"res://resources/bodyparts/shared/quiver.tres") as AnatomyData
	_fire_element = load(
			"res://resources/resistances/fire.tres") as ResistanceData
	_fire_projectile_scene = load(
			"res://scenes/projectiles/fire_projectile.tscn") as PackedScene
	var healing_data: WandData = load(
			"res://resources/items/wands/wand_of_healing.tres") as WandData
	var teleport_data: WandData = load(
			"res://resources/items/wands/wand_of_teleportation.tres") as WandData
	_expect(_main_hand != null and _offhand != null and _quiver != null,
			"Body part data should load.")
	_expect(_fire_element != null and _fire_projectile_scene != null,
			"Fire element and projectile scene should load.")
	_expect(healing_data != null and teleport_data != null,
			"Wand data should load.")
	if (_main_hand and _offhand and _quiver and _fire_element
			and _fire_projectile_scene and healing_data and teleport_data):
		_race_data = RaceData.new()
		_race_data.body = BodyData.new()
		var anatomy: Array[AnatomyData] = [_main_hand, _offhand, _quiver]
		_race_data.body.anatomy = anatomy
		_caster_data = EntityData.new()
		_caster_data.race = _race_data
		_level = Level.new()
		_board = Board.new()
		_board.name = "Board"
		_level.add_child(_board)
		add_child(_level)
		_level.ensure_references()
		_actions = EntityActions.new()
		add_child(_actions)
		_test_healing_full_hp(healing_data)
		_test_healing_amounts(healing_data)
		_test_healing_transient()
		await _test_damage_hit()
		_test_damage_wall_stops_trace()
		_test_damage_falls_short()
		_test_damage_immune()
		_test_damage_kill_awards_xp_once()
		_test_damage_self_hit()
		_test_damage_self_immune()
		_test_damage_self_kill()
		_test_damage_self_kill_turn_advance()
		_test_area_effect_rejected()
		_test_none_and_missing_effects_rejected()
		_test_teleport_and_scene_validation(teleport_data)
		_test_empty_wand(healing_data)
		await _test_projectile_fly()

	if is_instance_valid(_actions):
		_actions.free()
	if is_instance_valid(_level):
		_level.free()
	for entity: Entity in _created_entities:
		if is_instance_valid(entity):
			entity.free()
	for item: Item in _created_items:
		if is_instance_valid(item):
			item.free()
	if failures.is_empty():
		print("Wand zap tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _test_healing_full_hp(healing_data: WandData) -> void:
	var caster: Entity = _make_entity("Aria", _caster_data, Vector2i(0, 0))
	caster.max_hit_points = 50
	caster.hit_points = 50
	var wand: Wand = _make_wand(healing_data, 4)
	_equip(caster, _main_hand, wand)
	_begin_action(caster)
	Journal.clear()
	_expect(_actions.zap_wand(caster, wand, Vector2i.ZERO),
			"Healing at full health should succeed.")
	_expect(_actions.has_acted(),
			"Healing at full health should spend the turn.")
	_expect(caster.hit_points == 50,
			"Healing at full health should not change hit points.")
	_expect(wand.get_charges() == 3 and wand.has_been_used,
			"Healing at full health should consume a charge.")
	_expect(wand.get_panel_name().ends_with("(3)"),
			"A used healing wand should show its remaining charges.")
	_expect(Journal.entries.size() == 2
			and Journal.entries[0] == "Aria zapped the Wand of Healing."
			and Journal.entries[1] == "Aria already felt fine.",
			"Full-health healing should journal the zap and feeling fine.")


func _test_healing_amounts(healing_data: WandData) -> void:
	_check_healing_modifier(healing_data, Helper.MysticModifier.CURSED,
			1, 2, Vector2i(0, 5))
	_check_healing_modifier(healing_data, Helper.MysticModifier.NONE,
			2, 4, Vector2i(0, 6))
	_check_healing_modifier(healing_data, Helper.MysticModifier.BLESSED,
			3, 6, Vector2i(0, 7))


func _check_healing_modifier(healing_data: WandData,
		modifier: Helper.MysticModifier, expected_dice: int,
		expected_sides: int, origin: Vector2i) -> void:
	var caster: Entity = _make_entity("Aria", _caster_data, origin)
	caster.max_hit_points = 100
	caster.hit_points = 1
	var wand: Wand = _make_wand(healing_data, 5)
	wand.mystic_modifier = modifier
	_equip(caster, _main_hand, wand)
	Dice.seed_rng(4242)
	var expected: int = 0
	for _die: int in expected_dice:
		expected += Dice.rng.randi_range(1, expected_sides)
	Dice.seed_rng(4242)
	_begin_action(caster)
	Journal.clear()
	_expect(_actions.zap_wand(caster, wand, Vector2i.ZERO),
			"A healing zap should succeed for modifier %d." % modifier)
	_expect(caster.hit_points == 1 + expected,
			"Modifier %d should heal %d, got %d."
			% [modifier, expected, caster.hit_points - 1])
	_expect(wand.get_charges() == 4,
			"A healing zap should consume one charge.")


func _test_healing_transient() -> void:
	var quickness: PropertyData = _make_property(&"quickness", "Quickness")
	var transient: TransientEffectData = _make_transient([quickness], 3, 1.0)
	var effect: MysticEffectData = MysticEffectData.new()
	effect.kind = MagicEffectData.Kind.HEALING
	effect.dice = 1
	effect.sides = 1
	var transients: Array[TransientEffectData] = [transient]
	effect.transients = transients
	var caster: Entity = _make_entity("Aria", _caster_data, Vector2i(0, 10))
	caster.max_hit_points = 100
	caster.hit_points = 10
	var wand: Wand = _make_wand_with_effect(effect, 3, "Wand of Healing")
	_equip(caster, _main_hand, wand)
	_begin_action(caster)
	Journal.clear()
	_expect(_actions.zap_wand(caster, wand, Vector2i.ZERO),
			"A synthetic healing zap should succeed.")
	_expect(caster.hit_points == 11,
			"A 1d1 healing zap should heal exactly 1.")
	_expect(caster.active_transient_effects.size() == 1,
			"A probability 1.0 transient should land on the caster.")
	if caster.active_transient_effects.size() == 1:
		var entry: Dictionary = caster.active_transient_effects[0]
		_expect(entry.get("effect") == transient
				and int(entry.get("turns_remaining", 0)) == 3
				and bool(entry.get("fresh", false)),
				"The caster's transient entry should be fresh for 3 turns.")
	_expect(Journal.entries.size() == 2
			and Journal.entries[1]
					== "Aria healed 1 hit points with the Wand of Healing.",
			"Healing should journal the healed amount.")


func _test_damage_hit() -> void:
	var caster: Entity = _make_entity("Aria", _caster_data, Vector2i(0, 20))
	var target: Entity = _make_entity("Goblin", _caster_data, Vector2i(3, 20))
	target.max_hit_points = 50
	target.hit_points = 50
	var blindness: PropertyData = _make_property(&"blindness", "Blindness")
	var transient: TransientEffectData = _make_transient([blindness], 3, 1.0)
	var wand: Wand = _make_damage_wand(8, 3, 4, 4, [transient])
	_equip(caster, _main_hand, wand)
	_begin_action(caster)
	Journal.clear()
	Dice.seed_rng(99)
	_expect(_actions.zap_wand(caster, wand, Vector2i.RIGHT),
			"A damage zap should succeed.")
	_expect(_actions.has_acted(), "A damage zap should spend the turn.")
	_expect(wand.get_charges() == 3,
			"A damage zap should consume one charge.")
	var dealt: int = 50 - target.hit_points
	_expect(dealt >= 3 and dealt <= 12,
			"Fireball damage should be within the dice bounds, got %d." % dealt)
	_expect(Journal.entries.size() == 2
			and Journal.entries[0] == "Aria zapped the Test Wand."
			and Journal.entries[1] == "Aria hit Goblin with the Test Wand for %d damage."
					% dealt,
			"A damage zap should journal the zap then the hit.")
	_expect(target.active_transient_effects.size() == 1,
			"A surviving hit target should gain the zap's transient.")
	var projectiles: Node2D = _level.get_projectiles_node()
	_expect(projectiles.get_child_count() == 1,
			"A damage zap should spawn one projectile.")
	if projectiles.get_child_count() == 1:
		var spawned: Node = projectiles.get_child(0)
		_expect(spawned is Projectile and not spawned.is_in_group(&"Elements"),
				"A wand projectile should be a Projectile outside the board.")
		_expect(not _board.get_elements_at(Vector2i(3, 20)).has(spawned as Base),
				"A wand projectile should not be registered on the board.")
	await get_tree().process_frame
	await get_tree().create_timer(0.05).timeout
	_expect(projectiles.get_child_count() == 0,
			"A wand projectile should be freed after the zap in tests.")


func _test_damage_wall_stops_trace() -> void:
	var caster: Entity = _make_entity("Aria", _caster_data, Vector2i(0, 30))
	var target: Entity = _make_entity("Goblin", _caster_data, Vector2i(3, 30))
	target.max_hit_points = 50
	target.hit_points = 50
	var wall_terrain: TerrainData = TerrainData.new()
	wall_terrain.walkable = false
	_board.set_terrain(Vector2i(2, 30), wall_terrain)
	var wand: Wand = _make_damage_wand(8, 3, 4, 4, [])
	_equip(caster, _main_hand, wand)
	_begin_action(caster)
	Journal.clear()
	_expect(_actions.zap_wand(caster, wand, Vector2i.RIGHT),
			"A damage zap stopped by a wall should still succeed.")
	_expect(target.hit_points == 50,
			"A wall at distance 2 should stop the trace before the target.")
	_expect(wand.get_charges() == 3,
			"A blocked damage zap should still consume a charge.")
	_expect(Journal.entries.size() == 1
			and Journal.entries[0] == "Aria zapped the Test Wand.",
			"A blocked damage zap should only journal the zap.")


func _test_damage_falls_short() -> void:
	var caster: Entity = _make_entity("Aria", _caster_data, Vector2i(0, 40))
	var target: Entity = _make_entity("Goblin", _caster_data, Vector2i(3, 40))
	target.max_hit_points = 50
	target.hit_points = 50
	var wand: Wand = _make_damage_wand(1, 3, 4, 4, [])
	_equip(caster, _main_hand, wand)
	_begin_action(caster)
	Journal.clear()
	_expect(_actions.zap_wand(caster, wand, Vector2i.RIGHT),
			"A short-range damage zap should succeed.")
	_expect(target.hit_points == 50,
			"A projectile with range 1 should fall short of a target at 3.")
	_expect(wand.get_charges() == 3,
			"A short damage zap should still consume a charge.")


func _test_damage_immune() -> void:
	var resistant_data: EntityData = EntityData.new()
	resistant_data.race = _race_data
	var entry: ResistanceEntry = ResistanceEntry.new()
	entry.type = _fire_element
	entry.percent = 100
	var entries_list: Array[ResistanceEntry] = [entry]
	resistant_data.resistances = entries_list
	var caster: Entity = _make_entity("Aria", _caster_data, Vector2i(0, 50))
	var target: Entity = _make_entity("Goblin", resistant_data, Vector2i(3, 50))
	target.max_hit_points = 50
	target.hit_points = 50
	var wand: Wand = _make_damage_wand(8, 3, 4, 4, [])
	_equip(caster, _main_hand, wand)
	_begin_action(caster)
	Journal.clear()
	_expect(_actions.zap_wand(caster, wand, Vector2i.RIGHT),
			"An immune target should not make the zap fail.")
	_expect(target.hit_points == 50,
			"A fully fire-resistant target should take no damage.")
	_expect(wand.get_charges() == 3,
			"An immune hit should still consume a charge.")
	_expect(Journal.entries.size() == 2
			and Journal.entries[1]
					== "Aria zapped the Test Wand, but it had no effect on Goblin.",
			"An immune hit should journal no effect.")


func _test_damage_kill_awards_xp_once() -> void:
	var victim_data: EntityData = EntityData.new()
	victim_data.race = _race_data
	victim_data.challenge_override = 5.0
	var expected_xp: int = Challenge.xp_for_challenge(5.0)
	_expect(expected_xp > 0, "CR 5 should pay a positive XP reward.")
	var caster: Entity = _make_entity("Aria", _caster_data, Vector2i(0, 60))
	var target: Entity = _make_entity("Goblin", victim_data, Vector2i(3, 60))
	target.max_hit_points = 50
	target.hit_points = 2
	var blindness: PropertyData = _make_property(&"blindness", "Blindness")
	var wand: Wand = _make_damage_wand(
			8, 2, 6, 4, [_make_transient([blindness], 3, 1.0)])
	_equip(caster, _main_hand, wand)
	_begin_action(caster)
	Journal.clear()
	_expect(_actions.zap_wand(caster, wand, Vector2i.RIGHT),
			"A killing damage zap should succeed.")
	_expect(wand.get_charges() == 3,
			"A killing zap should consume a charge.")
	_expect(target.is_dead, "A killing zap should leave the target dead.")
	_expect(_actions.last_attack_killed,
			"A killing zap should set last_attack_killed.")
	_expect(target.active_transient_effects.is_empty(),
			"A dead target should not gain the zap's transient.")
	_expect(caster.xp == expected_xp,
			"A killing zap should award the victim's XP.")
	_expect(Journal.entries.count("Aria gains %d XP." % expected_xp) == 1,
			"A killing zap should award XP exactly once.")
	_expect(Journal.entries.size() == 4
			and Journal.entries[2] == "Aria slays Goblin."
			and Journal.entries[3] == "Aria gains %d XP." % expected_xp,
			"A killing zap should journal hit, slain and XP in order.")


func _test_damage_self_hit() -> void:
	var caster: Entity = _make_entity("Aria", _caster_data, Vector2i(0, 110))
	caster.max_hit_points = 50
	caster.hit_points = 50
	caster.face(Vector2i.LEFT)
	var facing_before: Helper.Facing = caster.facing
	var blindness: PropertyData = _make_property(&"blindness", "Blindness")
	var wand: Wand = _make_damage_wand(
			8, 3, 4, 4, [_make_transient([blindness], 3, 1.0)])
	_equip(caster, _main_hand, wand)
	var projectiles: Node2D = _level.get_projectiles_node()
	var projectiles_before: int = projectiles.get_child_count()
	_begin_action(caster)
	Journal.clear()
	_expect(_actions.zap_wand(caster, wand, Vector2i.ZERO),
			"A damage zap aimed at self should succeed.")
	_expect(_actions.has_acted(), "A self zap should spend the turn.")
	_expect(wand.get_charges() == 3,
			"A self zap should consume one charge.")
	var dealt: int = 50 - caster.hit_points
	_expect(dealt >= 3 and dealt <= 12,
			"A self zap should damage the wielder within the dice bounds, "
			+ "got %d." % dealt)
	_expect(Journal.entries.size() == 2
			and Journal.entries[0] == "Aria zapped the Test Wand."
			and Journal.entries[1]
					== "Aria hit themselves with the Test Wand for %d damage."
					% dealt,
			"A self zap should journal the hit reflexively.")
	_expect(caster.active_transient_effects.size() == 1,
			"A surviving self hit should gain the zap's transient.")
	_expect(caster.facing == facing_before,
			"A self zap should not change the caster's facing.")
	_expect(projectiles.get_child_count() == projectiles_before,
			"A self zap should spawn no projectile.")


func _test_damage_self_immune() -> void:
	var resistant_data: EntityData = EntityData.new()
	resistant_data.race = _race_data
	var entry: ResistanceEntry = ResistanceEntry.new()
	entry.type = _fire_element
	entry.percent = 100
	var entries_list: Array[ResistanceEntry] = [entry]
	resistant_data.resistances = entries_list
	var caster: Entity = _make_entity("Aria", resistant_data, Vector2i(0, 120))
	caster.max_hit_points = 50
	caster.hit_points = 50
	var wand: Wand = _make_damage_wand(8, 3, 4, 4, [])
	_equip(caster, _main_hand, wand)
	_begin_action(caster)
	Journal.clear()
	_expect(_actions.zap_wand(caster, wand, Vector2i.ZERO),
			"An immune self zap should not fail.")
	_expect(caster.hit_points == 50,
			"A fully fire-resistant caster should take no self damage.")
	_expect(wand.get_charges() == 3,
			"An immune self zap should still consume a charge.")
	_expect(Journal.entries.size() == 2
			and Journal.entries[1]
					== "Aria zapped the Test Wand, but it had no effect "
					+ "on themselves.",
			"An immune self zap should journal no effect reflexively.")


func _test_damage_self_kill() -> void:
	var caster: Entity = _make_entity("Aria", _caster_data, Vector2i(0, 130))
	caster.max_hit_points = 50
	caster.hit_points = 2
	var blindness: PropertyData = _make_property(&"blindness", "Blindness")
	var wand: Wand = _make_damage_wand(
			8, 2, 6, 4, [_make_transient([blindness], 3, 1.0)])
	_equip(caster, _main_hand, wand)
	_begin_action(caster)
	Journal.clear()
	_expect(_actions.zap_wand(caster, wand, Vector2i.ZERO),
			"A killing self zap should succeed as an action.")
	_expect(caster.is_dead, "A self zap at 2 hp should kill the caster.")
	_expect(wand.get_charges() == 3,
			"A killing self zap should consume a charge.")
	_expect(_actions.has_acted(),
			"A killing self zap should spend the turn.")
	_expect(not _actions.last_attack_killed,
			"Dying to your own zap is no kill.")
	_expect(caster.xp == 0,
			"Dying to your own zap should award no kill XP.")
	_expect(caster.active_transient_effects.is_empty(),
			"A dead caster should not gain the zap's transient.")
	_expect(Journal.entries.size() == 2
			and Journal.entries[1]
					== "Aria hit themselves with the Test Wand for 2 damage.",
			"A killing self zap should journal only the zap and the hit, "
			+ "with no slain line.")


## When a death handler resolves the turn and advances to the next actor
## mid-zap (as the universe's death flow does), the zap tail must not
## overwrite the fresh actor's state with its own acted flag.
func _test_damage_self_kill_turn_advance() -> void:
	var caster: Entity = _make_entity("Aria", _caster_data, Vector2i(0, 140))
	caster.max_hit_points = 50
	caster.hit_points = 2
	var next_actor: Entity = _make_entity("Bryn", _caster_data, Vector2i(0, 141))
	var wand: Wand = _make_damage_wand(8, 2, 6, 4, [])
	_equip(caster, _main_hand, wand)
	caster.died.connect(_advance_to_actor.bind(next_actor))
	_begin_action(caster)
	Journal.clear()
	_expect(_actions.zap_wand(caster, wand, Vector2i.ZERO),
			"A killing self zap should succeed as an action.")
	_expect(caster.is_dead, "The caster should die to the self zap.")
	_expect(_actions._actor == next_actor and not _actions.has_acted(),
			"The zap tail should not overwrite the advanced turn state.")


func _advance_to_actor(_source: Entity, next_actor: Entity) -> void:
	_actions.begin_turn(next_actor)
	_actions.board = _board


func _test_area_effect_rejected() -> void:
	var caster: Entity = _make_entity("Aria", _caster_data, Vector2i(0, 70))
	var target: Entity = _make_entity("Goblin", _caster_data, Vector2i(3, 70))
	target.max_hit_points = 50
	target.hit_points = 50
	var wand: Wand = _make_damage_wand(8, 2, 6, 4, [])
	var wand_data: WandData = wand.data as WandData
	(wand_data.effects[0] as MysticEffectData).target_kind = Helper.SpellTarget.AREA
	_equip(caster, _main_hand, wand)
	_begin_action(caster)
	Journal.clear()
	_expect(not _actions.zap_wand(caster, wand, Vector2i.RIGHT),
			"An AREA zap should be rejected for now.")
	_expect(not _actions.has_acted(),
			"An AREA zap should not spend the turn.")
	_expect(wand.get_charges() == 4,
			"An AREA zap should not consume a charge.")
	_expect(target.hit_points == 50,
			"An AREA zap should not damage the target.")
	_expect(Journal.entries.size() == 1
			and Journal.entries[0] == "Nothing happened.",
			"An AREA zap should journal nothing happened.")


func _test_none_and_missing_effects_rejected() -> void:
	var caster: Entity = _make_entity("Aria", _caster_data, Vector2i(0, 80))
	var none_effect: MysticEffectData = MysticEffectData.new()
	none_effect.target_kind = Helper.SpellTarget.DIRECTION
	var none_wand: Wand = _make_wand_with_effect(none_effect, 3, "Test Wand")
	_equip(caster, _main_hand, none_wand)
	_begin_action(caster)
	Journal.clear()
	_expect(not _actions.zap_wand(caster, none_wand, Vector2i.RIGHT),
			"A NONE effect zap should be rejected.")
	_expect(not _actions.has_acted() and none_wand.get_charges() == 3,
			"A NONE effect zap should spend neither turn nor charge.")
	_expect(Journal.entries.size() == 1
			and Journal.entries[0] == "Nothing happened.",
			"A NONE effect zap should journal nothing happened.")

	var missing_data: WandData = WandData.new()
	missing_data.name = "Test Wand"
	var missing_wand: Wand = Wand.new()
	missing_wand.data = missing_data
	missing_wand.charges = 3
	_created_items.append(missing_wand)
	_equip(caster, _offhand, missing_wand)
	_begin_action(caster)
	Journal.clear()
	_expect(not _actions.zap_wand(caster, missing_wand, Vector2i.RIGHT),
			"A wand with no applicable effect should be rejected.")
	_expect(not _actions.has_acted() and missing_wand.get_charges() == 3,
			"A missing-effect zap should spend neither turn nor charge.")
	_expect(Journal.entries.size() == 1
			and Journal.entries[0] == "Nothing happened.",
			"A missing-effect zap should journal nothing happened.")


func _test_teleport_and_scene_validation(teleport_data: WandData) -> void:
	var caster: Entity = _make_entity("Aria", _caster_data, Vector2i(0, 90))
	var teleport_wand: Wand = _make_wand(teleport_data, 4)
	_equip(caster, _main_hand, teleport_wand)
	_begin_action(caster)
	Journal.clear()
	_expect(_actions.zap_wand(caster, teleport_wand, Vector2i.RIGHT),
			"A teleport zap on an empty ray should succeed.")
	_expect(_actions.has_acted() and teleport_wand.get_charges() == 3,
			"An empty-ray teleport zap should spend turn and charge.")
	_expect(Journal.entries.size() == 2
			and Journal.entries[0] == "Aria zapped the Wand of Teleportation."
			and Journal.entries[1] == "Nothing happened.",
			"An empty-ray teleport zap should journal zap then nothing.")

	var scene_less_wand: Wand = _make_damage_wand(8, 2, 6, 4, [])
	(wand_data_of(scene_less_wand)).projectile_scene = null
	_equip(caster, _offhand, scene_less_wand)
	_begin_action(caster)
	Journal.clear()
	_expect(not _actions.zap_wand(caster, scene_less_wand, Vector2i.RIGHT),
			"A damage zap without a projectile scene should be rejected.")
	_expect(not _actions.has_acted() and scene_less_wand.get_charges() == 4,
			"Scene validation should happen before spending a charge.")
	_expect(Journal.entries.size() == 1
			and Journal.entries[0] == "Nothing happened.",
			"A scene validation failure should journal nothing happened.")


func _test_empty_wand(healing_data: WandData) -> void:
	var caster: Entity = _make_entity("Aria", _caster_data, Vector2i(0, 100))
	caster.max_hit_points = 50
	caster.hit_points = 1
	var wand: Wand = _make_wand(healing_data, 0)
	_equip(caster, _main_hand, wand)
	_begin_action(caster)
	Journal.clear()
	_expect(_actions.zap_wand(caster, wand, Vector2i.ZERO),
			"An empty wand zap should succeed as an action.")
	_expect(_actions.has_acted(),
			"An empty wand zap should spend the turn.")
	_expect(caster.hit_points == 1 and wand.get_charges() == 0,
			"An empty wand zap should have no effect.")
	_expect(wand.get_panel_name().ends_with("(0)"),
			"An empty wand zap should reveal \"(0)\".")
	_expect(Journal.entries.has(
			"Aria zapped the Wand of Healing, but it has no charges left."),
			"An empty wand zap should journal the empty wand.")


func _test_projectile_fly() -> void:
	var projectile: Projectile = _fire_projectile_scene.instantiate() as Projectile
	_expect(projectile != null, "The fire projectile scene should instantiate.")
	if not projectile:
		return
	projectile.in_board = false
	_level.get_projectiles_node().add_child(projectile)
	_expect(not projectile.is_in_group(&"Elements"),
			"A wand projectile added off-board should not join Elements.")
	_expect(projectile.get_child_count() == 2,
			"Base._ready should not add duplicate visuals to projectiles.")
	projectile.fly(Vector2.ZERO, Vector2(64, 0), Vector2i.RIGHT)
	await get_tree().create_timer(0.3).timeout
	_expect(not is_instance_valid(projectile),
			"Projectile.fly should free the projectile on arrival.")


func wand_data_of(wand: Wand) -> WandData:
	return wand.data as WandData


func _make_damage_wand(range_value: int, dice_count: int, sides_count: int,
		initial_charges: int, transients_list: Array[TransientEffectData]) -> Wand:
	var effect: MysticEffectData = MysticEffectData.new()
	effect.kind = MagicEffectData.Kind.DAMAGE
	effect.target_kind = Helper.SpellTarget.DIRECTION
	effect.min_range = range_value
	effect.max_range = range_value
	effect.dice = dice_count
	effect.sides = sides_count
	effect.damage_type = DamageData.new()
	effect.damage_element = _fire_element
	effect.transients = transients_list
	return _make_wand_with_effect(effect, initial_charges, "Test Wand",
			_fire_projectile_scene)


func _make_wand_with_effect(effect: MysticEffectData, initial_charges: int,
		wand_display_name: String,
		projectile_scene: PackedScene = null) -> Wand:
	var wand_data: WandData = WandData.new()
	wand_data.name = wand_display_name
	wand_data.max_charges = 10
	var effects: Array[MysticEffectData] = [effect]
	wand_data.effects = effects
	wand_data.projectile_scene = projectile_scene
	var wand: Wand = Wand.new()
	wand.data = wand_data
	wand.charges = initial_charges
	_created_items.append(wand)
	return wand


func _make_wand(wand_data: WandData, initial_charges: int) -> Wand:
	var wand: Wand = Wand.new()
	wand.data = wand_data
	wand.charges = initial_charges
	_created_items.append(wand)
	return wand


func _make_entity(entity_display_name: String, entity_data: EntityData,
		origin: Vector2i) -> Entity:
	var entity: Entity = Entity.new()
	entity.data = entity_data
	entity.display_name = entity_display_name
	entity.max_hit_points = 50
	entity.hit_points = 50
	_level.add_child(entity)
	_board.place(entity, origin)
	_created_entities.append(entity)
	return entity


func _equip(entity: Entity, part: AnatomyData, item: Item) -> void:
	var slot_items: Array = entity.equipment.get(part, [])
	slot_items.append(item)
	entity.equipment[part] = slot_items
	item.is_equipped = true


func _begin_action(actor: Entity) -> void:
	_actions.begin_turn(actor)
	_actions.board = _board


func _make_property(property_id: StringName,
		display_name: String) -> PropertyData:
	var property: PropertyData = PropertyData.new()
	property.id = property_id
	property.name = display_name
	return property


func _make_transient(properties: Array[PropertyData], duration: int,
		probability_value: float) -> TransientEffectData:
	var effect: TransientEffectData = TransientEffectData.new()
	effect.properties = properties
	effect.min_turns = duration
	effect.max_turns = duration
	effect.probability = probability_value
	return effect


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
