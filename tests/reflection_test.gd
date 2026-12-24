extends Node

## Reflectable projectiles (Phase 2): a DAMAGE effect authored
## reflectable that stops at a reflective terrain or element, or hits an
## entity with the reflection property, reverses along its incoming line
## inside the single rolled range budget instead of harming the reflector.
## Non-reflectable effects against the same reflectors, and reflectable
## effects against plain targets, keep the ordinary damage paths.
## Expectations derive from the authored resources (brick_wall.tres,
## reflection.tres, Acid Stream) and synthetic effects authored here
## with a fixed range, so the rolled range is exact.

var failures: PackedStringArray = []
var _main_hand: AnatomyData = null
var _mouth: AnatomyData = null
var _acid_element: ResistanceData = null
var _acid_projectile_scene: PackedScene = null
var _acid_spell: SpellData = null
var _brick_data: TerrainData = null
var _reflection_property: PropertyData = null
var _race_data: RaceData = null
var _caster_data: EntityData = null
var _reflective_data: EntityData = null
var _level: Level = null
var _board: Board = null
var _actions: EntityActions = null
var _created_entities: Array[Entity] = []
var _created_items: Array[Item] = []
var _created_elements: Array[Base] = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_main_hand = load(
			"res://resources/bodyparts/shared/main_hand.tres") as AnatomyData
	_mouth = load(
			"res://resources/bodyparts/flesh/mouth.tres") as AnatomyData
	_acid_element = load(
			"res://resources/resistances/acid.tres") as ResistanceData
	_acid_projectile_scene = load(
			"res://scenes/projectiles/acid_projectile.tscn") as PackedScene
	_acid_spell = load(
			"res://resources/spells/evocation/acid_stream.tres") as SpellData
	_brick_data = load(
			"res://resources/terrain/brick_wall.tres") as TerrainData
	_reflection_property = load(
			"res://resources/properties/reflection.tres") as PropertyData
	_expect(_main_hand != null and _mouth != null and _acid_element != null
			and _acid_projectile_scene != null and _acid_spell != null
			and _brick_data != null and _reflection_property != null,
			"Reflection fixture content should load.")
	_test_authored_content()
	_test_validate()
	if (_main_hand and _mouth and _acid_element and _acid_projectile_scene
			and _acid_spell and _brick_data and _reflection_property):
		_race_data = RaceData.new()
		_race_data.body = BodyData.new()
		_race_data.body.anatomy = [_main_hand, _mouth]
		_caster_data = EntityData.new()
		_caster_data.race = _race_data
		_reflective_data = EntityData.new()
		_reflective_data.race = _race_data
		_reflective_data.properties = [_reflection_property]
		_level = Level.new()
		_board = Board.new()
		_board.name = "Board"
		_level.add_child(_board)
		add_child(_level)
		_level.ensure_references()
		_actions = EntityActions.new()
		add_child(_actions)
		_test_reflective_wall_reflects()
		_test_plain_spell_damages_reflective_wall()
		_test_reflectable_damages_plain_wall()
		_test_reflective_entity_reflects()
		_test_plain_spell_damages_reflective_entity()
		_test_budget_exhausted_at_wall()
		_test_falls_short_of_reflective_wall()
		_test_adjacent_ping_pong_terminates()
		_test_reflective_crate_reflects()
		_test_reflectable_wand_reflects()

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
	for element: Base in _created_elements:
		if is_instance_valid(element):
			element.free()
	if failures.is_empty():
		print("Reflection tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _test_authored_content() -> void:
	for path: String in [
			"res://resources/spells/evocation/magic_missile.tres",
			"res://resources/spells/evocation/cone_of_cold.tres",
			"res://resources/spells/evocation/acid_stream.tres"]:
		var spell: SpellData = load(path) as SpellData
		_expect(spell != null and not spell.effects.is_empty(),
				"%s should load with effects." % path)
		if not spell:
			continue
		for effect: SpellSkillLevel in spell.effects:
			_expect(effect != null and effect.reflectable
					and effect.get_kind() == MagicEffectData.Kind.DAMAGE
					and effect.get_target_kind()
							== Helper.SpellTarget.DIRECTION,
					("Every %s effect should be a reflectable DIRECTION "
					+ "damage effect.") % spell.name)
	for path: String in [
			"res://resources/spells/evocation/force_bolt.tres",
			"res://resources/spells/evocation/fireball.tres"]:
		var spell: SpellData = load(path) as SpellData
		_expect(spell != null, "%s should load." % path)
		if not spell:
			continue
		for effect: SpellSkillLevel in spell.effects:
			_expect(effect != null and not effect.reflectable,
					"No %s effect should be reflectable." % spell.name)
	var lightning_wand: WandData = load(
			"res://resources/items/wands/wand_of_lightning.tres") as WandData
	_expect(lightning_wand != null and not lightning_wand.effects.is_empty(),
			"Wand of Lightning should load with effects.")
	if lightning_wand:
		for effect: MysticEffectData in lightning_wand.effects:
			_expect(effect != null and effect.reflectable
					and effect.get_kind() == MagicEffectData.Kind.DAMAGE
					and effect.get_target_kind()
							== Helper.SpellTarget.DIRECTION,
					"Every Wand of Lightning effect (each mystic "
					+ "modifier) should be reflectable.")


func _test_validate() -> void:
	_expect(_make_effect(MagicEffectData.Kind.DAMAGE,
			Helper.SpellTarget.DIRECTION, true).validate().is_empty(),
			"A reflectable DIRECTION damage effect should validate.")
	for kind: MagicEffectData.Kind in [
			MagicEffectData.Kind.DAMAGE, MagicEffectData.Kind.TRANSIENT]:
		var errors: PackedStringArray = _make_effect(kind,
				Helper.SpellTarget.AREA, true).validate()
		_expect(",".join(errors).contains("reflectable"),
				"A reflectable %s AREA effect should be rejected." % kind)
	var transient_errors: PackedStringArray = _make_effect(
			MagicEffectData.Kind.TRANSIENT,
			Helper.SpellTarget.DIRECTION, true).validate()
	_expect(",".join(transient_errors).contains("reflectable"),
			"A reflectable TRANSIENT effect should be rejected in v1.")
	var healing_errors: PackedStringArray = _make_effect(
			MagicEffectData.Kind.HEALING,
			Helper.SpellTarget.DIRECTION, true).validate()
	_expect(",".join(healing_errors).contains("reflectable"),
			"A reflectable HEALING effect should be rejected.")


func _test_reflective_wall_reflects() -> void:
	var spell: SpellData = _make_damage_spell("Reflecting Bolt", 6, true)
	var caster: Entity = _make_caster("Aria", Vector2i(0, 0), [spell])
	_place_wall(Vector2i(3, 0), true)
	_begin_action(caster)
	Journal.clear()
	_expect(_actions.cast_spell(caster, spell, Vector2i.RIGHT),
			"A reflectable cast at a reflective wall should succeed.")
	_expect(caster.hit_points < caster.max_hit_points,
			"The reflected bolt should hit the caster on its return.")
	_expect(_board.get_terrain_hp(Vector2i(3, 0)) == _brick_data.max_hp,
			"The reflective wall should take no damage.")
	_expect(_reflections_journalled() == 1
			and Journal.entries.has(
					"Aria cast Reflecting Bolt, but it is reflected by "
					+ "Brick Wall."),
			"Cast, reflection and self-hit should journal in order, got: "
			+ str(Journal.entries))


func _test_plain_spell_damages_reflective_wall() -> void:
	var spell: SpellData = _make_damage_spell("Plain Bolt", 6, false)
	var caster: Entity = _make_caster("Aria", Vector2i(0, 10), [spell])
	_place_wall(Vector2i(3, 10), true)
	_begin_action(caster)
	Journal.clear()
	_expect(_actions.cast_spell(caster, spell, Vector2i.RIGHT),
			"A plain cast at a reflective wall should succeed.")
	_expect(caster.hit_points == caster.max_hit_points,
			"A plain bolt should not return to the caster.")
	_expect(_board.get_terrain_hp(Vector2i(3, 10)) < _brick_data.max_hp,
			"A plain bolt should damage the reflective wall.")
	_expect(_reflections_journalled() == 0,
			"A plain bolt should never journal a reflection.")


func _test_reflectable_damages_plain_wall() -> void:
	var spell: SpellData = _make_damage_spell("Reflecting Bolt", 6, true)
	var caster: Entity = _make_caster("Aria", Vector2i(0, 20), [spell])
	_place_wall(Vector2i(3, 20), false)
	_begin_action(caster)
	Journal.clear()
	_expect(_actions.cast_spell(caster, spell, Vector2i.RIGHT),
			"A reflectable cast at a plain wall should succeed.")
	_expect(caster.hit_points == caster.max_hit_points,
			"A bolt stopped by a plain wall should not return.")
	_expect(_board.get_terrain_hp(Vector2i(3, 20)) < _brick_data.max_hp,
			"A reflectable bolt should damage a plain wall.")
	_expect(_reflections_journalled() == 0,
			"A plain wall should not reflect a reflectable bolt.")


func _test_reflective_entity_reflects() -> void:
	var spell: SpellData = _make_damage_spell("Reflecting Bolt", 6, true)
	var caster: Entity = _make_caster("Aria", Vector2i(0, 30), [spell])
	var target: Entity = _make_entity("Mirror Goblin", _reflective_data,
			Vector2i(3, 30))
	_begin_action(caster)
	Journal.clear()
	_expect(_actions.cast_spell(caster, spell, Vector2i.RIGHT),
			"A reflectable cast at a reflective entity should succeed.")
	_expect(target.hit_points == target.max_hit_points,
			"A reflective entity should take no damage from the bolt.")
	_expect(caster.hit_points < caster.max_hit_points,
			"The reflected bolt should hit the caster on its return.")
	_expect(_reflections_journalled() == 1
			and Journal.entries.has(
					"Aria cast Reflecting Bolt, but it is reflected by "
					+ "Mirror Goblin."),
			"The entity reflection should journal by its display name, got: "
			+ str(Journal.entries))


func _test_plain_spell_damages_reflective_entity() -> void:
	var spell: SpellData = _make_damage_spell("Plain Bolt", 6, false)
	var caster: Entity = _make_caster("Aria", Vector2i(0, 40), [spell])
	var target: Entity = _make_entity("Mirror Goblin", _reflective_data,
			Vector2i(3, 40))
	_begin_action(caster)
	Journal.clear()
	_expect(_actions.cast_spell(caster, spell, Vector2i.RIGHT),
			"A plain cast at a reflective entity should succeed.")
	_expect(target.hit_points < target.max_hit_points,
			"A plain bolt should damage a reflective entity normally.")
	_expect(caster.hit_points == caster.max_hit_points,
			"A plain bolt should not return from a reflective entity.")
	_expect(_reflections_journalled() == 0,
			"A plain bolt should never journal a reflection.")


func _test_budget_exhausted_at_wall() -> void:
	# Range 3 reaches the wall face at distance 3 exactly: the bounce
	# happens with no budget left to travel back.
	var spell: SpellData = _make_damage_spell("Reflecting Bolt", 3, true)
	var caster: Entity = _make_caster("Aria", Vector2i(0, 50), [spell])
	_place_wall(Vector2i(3, 50), true)
	_begin_action(caster)
	Journal.clear()
	_expect(_actions.cast_spell(caster, spell, Vector2i.RIGHT),
			"A cast whose budget ends at the wall should still succeed.")
	_expect(caster.hit_points == caster.max_hit_points,
			"A bolt with no budget left should not reach the caster.")
	_expect(_board.get_terrain_hp(Vector2i(3, 50)) == _brick_data.max_hp,
			"The reflective wall should take no damage.")
	_expect(_reflections_journalled() == 1 and Journal.entries.size() == 2,
			"Cast and one reflection should journal, with no hit, got: "
			+ str(Journal.entries))


func _test_falls_short_of_reflective_wall() -> void:
	var spell: SpellData = _make_damage_spell("Reflecting Bolt", 4, true)
	var caster: Entity = _make_caster("Aria", Vector2i(0, 60), [spell])
	_place_wall(Vector2i(5, 60), true)
	_begin_action(caster)
	Journal.clear()
	_expect(_actions.cast_spell(caster, spell, Vector2i.RIGHT),
			"A short reflectable cast should succeed.")
	_expect(caster.hit_points == caster.max_hit_points
			and _board.get_terrain_hp(Vector2i(5, 60)) == _brick_data.max_hp
			and _reflections_journalled() == 0,
			"A bolt falling short should hit nothing and reflect nothing.")


func _test_adjacent_ping_pong_terminates() -> void:
	# A reflective caster wedged between two reflective walls: every leg
	# travels at most the wall face (1 step), so only the shared budget
	# can end the flight. Range 6 buys exactly six bounces.
	var spell: SpellData = _make_damage_spell("Reflecting Bolt", 6, true)
	var caster: Entity = _make_entity("Aria", _reflective_data,
			Vector2i(1, 70))
	caster.known_spells = [spell]
	caster.max_mana_points = 200
	caster.mana_points = 100
	_place_wall(Vector2i(0, 70), true)
	_place_wall(Vector2i(2, 70), true)
	_begin_action(caster)
	Journal.clear()
	_expect(_actions.cast_spell(caster, spell, Vector2i.RIGHT),
			"A ping-pong cast between adjacent reflectors should succeed.")
	_expect(caster.hit_points == caster.max_hit_points,
			"The flight should fizzle at the caster, never hitting them.")
	_expect(_board.get_terrain_hp(Vector2i(0, 70)) == _brick_data.max_hp
			and _board.get_terrain_hp(Vector2i(2, 70)) == _brick_data.max_hp,
			"Neither reflective wall should take damage.")
	_expect(_reflections_journalled() == 6,
			"Range 6 should buy exactly six one-step bounces, got: "
			+ str(Journal.entries))


func _test_reflective_crate_reflects() -> void:
	var spell: SpellData = _make_damage_spell("Reflecting Bolt", 6, true)
	var caster: Entity = _make_caster("Aria", Vector2i(0, 80), [spell])
	var crate: Crate = Crate.new()
	crate.walkable = false
	crate.reflective = true
	crate.max_hp = 20
	_level.add_child(crate)
	_board.place(crate, Vector2i(3, 80))
	_created_elements.append(crate)
	_begin_action(caster)
	Journal.clear()
	_expect(_actions.cast_spell(caster, spell, Vector2i.RIGHT),
			"A reflectable cast at a reflective crate should succeed.")
	_expect(caster.hit_points < caster.max_hit_points,
			"The reflected bolt should hit the caster on its return.")
	_expect(crate.get_current_hp() == crate.max_hp,
			"The reflective crate should take no damage.")
	_expect(_reflections_journalled() == 1,
			"The crate reflection should journal exactly once, got: "
			+ str(Journal.entries))


func _test_reflectable_wand_reflects() -> void:
	var caster: Entity = _make_caster("Aria", Vector2i(0, 90), [])
	var target: Entity = _make_entity("Mirror Goblin", _reflective_data,
			Vector2i(3, 90))
	var wand: Wand = Wand.new()
	wand.data = _make_wand_data()
	_created_items.append(wand)
	_equip(caster, _main_hand, wand)
	var charges_before: int = wand.get_charges()
	_begin_action(caster)
	Journal.clear()
	_expect(_actions.zap_wand(caster, wand, Vector2i.RIGHT),
			"A reflectable wand zap at a reflective entity should succeed.")
	_expect(wand.get_charges() == charges_before - 1,
			"The reflected zap should still consume its charge.")
	_expect(target.hit_points == target.max_hit_points
			and caster.hit_points < caster.max_hit_points,
			"The zap should reflect to the wielder, sparing the target.")
	_expect(_reflections_journalled() == 1
			and Journal.entries[1].contains("reflected by Mirror Goblin"),
			"The wand reflection should journal, got: "
			+ str(Journal.entries))


func _make_effect(kind: MagicEffectData.Kind,
		target_kind_value: Helper.SpellTarget, reflectable_value: bool
		) -> SpellSkillLevel:
	var skill_level_data: SkillLevelData = SkillLevelData.new()
	skill_level_data.value = SkillProgression.min_value()
	var effect: SpellSkillLevel = SpellSkillLevel.new()
	effect.kind = kind
	effect.skill_level = skill_level_data
	effect.target_kind = target_kind_value
	effect.reflectable = reflectable_value
	effect.min_range = 3
	effect.max_range = 3
	effect.dice = 2
	effect.sides = 2
	effect.damage_type = DamageData.new()
	effect.damage_element = _acid_element
	if kind == MagicEffectData.Kind.TRANSIENT:
		effect.transients = [TransientEffectData.new()]
	return effect


func _make_damage_spell(spell_name: String, range_value: int,
		reflectable_value: bool) -> SpellData:
	var effect: SpellSkillLevel = _make_effect(MagicEffectData.Kind.DAMAGE,
			Helper.SpellTarget.DIRECTION, reflectable_value)
	effect.min_range = range_value
	effect.max_range = range_value
	var spell: SpellData = SpellData.new()
	spell.name = spell_name
	spell.school = _acid_spell.school
	spell.mana_cost = 3
	spell.projectile_scene = _acid_projectile_scene
	spell.effects = [effect]
	return spell


func _make_wand_data() -> WandData:
	var effect: MysticEffectData = MysticEffectData.new()
	effect.kind = MagicEffectData.Kind.DAMAGE
	effect.target_kind = Helper.SpellTarget.DIRECTION
	effect.reflectable = true
	effect.min_range = 6
	effect.max_range = 6
	effect.dice = 2
	effect.sides = 2
	effect.damage_type = DamageData.new()
	effect.damage_element = _acid_element
	var wand_data: WandData = WandData.new()
	wand_data.name = "Test Wand"
	wand_data.max_charges = 5
	wand_data.effects = [effect]
	wand_data.projectile_scene = _acid_projectile_scene
	return wand_data


func _place_wall(cell: Vector2i, reflective_value: bool) -> void:
	var wall: TerrainData = _brick_data.duplicate(true) as TerrainData
	wall.reflective = reflective_value
	_board.set_terrain(cell, wall)


func _make_caster(entity_display_name: String, origin: Vector2i,
		spells: Array[SpellData]) -> Entity:
	var caster: Entity = _make_entity(entity_display_name, _caster_data,
			origin)
	caster.known_spells = spells
	caster.max_mana_points = 200
	caster.mana_points = 100
	return caster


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


func _reflections_journalled() -> int:
	var count: int = 0
	for entry: String in Journal.entries:
		if entry.contains("reflected by"):
			count += 1
	return count


func _begin_action(actor: Entity) -> void:
	_actions.begin_turn(actor)
	_actions.board = _board


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
