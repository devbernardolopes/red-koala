extends Node

## Brains with natural ranged attacks: a lined-up cobra spits instead of
## closing in (both shipped trees with a melee branch carry the ranged
## sequence), melee still wins adjacent, and anything breaking the line
## or hiding the target falls back to stepping or waiting. Entities with
## no ranged natural attack behave exactly as before.

var failures: PackedStringArray = []

var _main_hand: AnatomyData = null
var _human_race: RaceData = null
var _cobra_data: EntityData = null
var _melee_tree: BehaviorTree = null
var _neutral_foe_tree: BehaviorTree = null
var _blindness: PropertyData = null
var _invisibility: PropertyData = null
var _bow_data: WeaponData = null
var _arrow_data: WeaponData = null
var _base_abilities: AbilityScores = null

var _level: Level = null
var _board: Board = null
var _actions: EntityActions = null
var _perception: Perception = null


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_main_hand = load(
			"res://resources/bodyparts/shared/main_hand.tres") as AnatomyData
	_human_race = load(
			"res://resources/races/human.tres") as RaceData
	_cobra_data = load(
			"res://resources/entities/snakes/king_cobra.tres") as EntityData
	_melee_tree = load(
			"res://ai/brains/melee_chaser.tres") as BehaviorTree
	_neutral_foe_tree = load(
			"res://ai/brains/neutral_or_foe.tres") as BehaviorTree
	_blindness = load(
			"res://resources/properties/blindness.tres") as PropertyData
	_invisibility = load(
			"res://resources/properties/invisibility.tres") as PropertyData
	_bow_data = load(
			"res://resources/items/weapons/bow.tres") as WeaponData
	_arrow_data = load(
			"res://resources/items/weapons/arrow.tres") as WeaponData
	_expect(_main_hand != null and _human_race != null
			and _cobra_data != null and _melee_tree != null
			and _neutral_foe_tree != null and _blindness != null
			and _invisibility != null and _bow_data != null
			and _arrow_data != null,
			"Brain test content and both trees should load.")
	if (_main_hand and _human_race and _cobra_data and _melee_tree
			and _neutral_foe_tree and _blindness and _invisibility
			and _bow_data and _arrow_data):
		_base_abilities = AbilityScores.new()
		for code: StringName in AbilityScores.CODES:
			_base_abilities.set_score(code, 10)
		await _test_spits_when_lined_up()
		await _test_melee_at_distance_one()
		await _test_crate_in_line_steps()
		await _test_out_of_line_steps()
		await _test_blind_cobra_does_not_spit()
		await _test_invisible_target_no_spit()
		await _test_no_ranged_natural_steps()
		await _test_item_loadout_blocks_natural_ranged()
	_report_and_finish()


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _report_and_finish() -> void:
	if failures.is_empty():
		print("Natural ranged brain tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _test_spits_when_lined_up() -> void:
	_setup_world()
	# The cobra's authored tree is neutral_or_foe; provoked (FOE team) it
	# hunts, and the ranged sequence sits in that hunt branch.
	var cobra: Entity = _place_brain_actor(
			"Cobra", _cobra_data, Vector2i(0, 0), _neutral_foe_tree, true)
	cobra.team = Helper.EntityTeam.FOE
	var target: Entity = _place_target("Hero", Vector2i(6, 0))
	await _settle_brain(cobra)
	var spat_hit: bool = false
	for turn: int in range(30):
		Dice.seed_rng(41000 + turn)
		_actions._rng.seed = 42000 + turn * 131
		_begin_turn(cobra)
		Journal.clear()
		_brain_turn(cobra)
		if _journal_lines_with("King Cobra Spit") > 0:
			spat_hit = true
		if (target.has_property_id(&"blindness")
				and target.has_property_id(&"confusion")):
			break
	_expect(spat_hit,
			"A lined-up cobra should spit until a shot lands.")
	_expect(target.has_property_id(&"blindness")
			and target.has_property_id(&"confusion"),
			"The spit should blind and confuse the distant target.")
	_expect(_board.get_origin(cobra) == Vector2i(0, 0),
			"A spitting cobra should hold its tile instead of closing in.")
	_teardown_world()


func _test_melee_at_distance_one() -> void:
	_setup_world()
	var cobra: Entity = _place_brain_actor(
			"Cobra", _cobra_data, Vector2i(0, 0), _melee_tree, false)
	cobra.team = Helper.EntityTeam.FOE
	var target: Entity = _place_target("Hero", Vector2i(1, 0))
	await _settle_brain(cobra)
	var melee_hit_line: String = ""
	for turn: int in range(30):
		Dice.seed_rng(43000 + turn)
		_actions._rng.seed = 44000 + turn * 17
		_begin_turn(cobra)
		target.hit_points = 50
		Journal.clear()
		_brain_turn(cobra)
		for line: String in Journal.entries:
			if ((line.contains(" hits ") or line.contains("critical hit"))
					and line.contains("Hero")):
				melee_hit_line = line
		if not melee_hit_line.is_empty():
			break
	_expect(not melee_hit_line.is_empty(),
			"The adjacent cobra should land a melee hit within tries.")
	_expect(melee_hit_line.contains("King Cobra Bite")
			or melee_hit_line.contains("King Cobra Tail Sweep"),
			"At distance 1 the melee pool should answer, got: %s"
			% melee_hit_line)
	_expect(not melee_hit_line.contains("Spit"),
			"At distance 1 the cobra must not spit.")
	_expect(_board.get_origin(cobra) == Vector2i(0, 0),
			"A meleeing cobra should hold its tile.")
	_teardown_world()


func _test_crate_in_line_steps() -> void:
	_setup_world()
	var cobra: Entity = _place_brain_actor(
			"Cobra", _cobra_data, Vector2i(0, 0), _melee_tree, true)
	cobra.team = Helper.EntityTeam.FOE
	var crate: Crate = Crate.new()
	crate.pushable = true
	crate.walkable = false
	_level.add_child(crate)
	_board.place(crate, Vector2i(3, 0))
	var target: Entity = _place_target("Hero", Vector2i(6, 0))
	await _settle_brain(cobra)
	_begin_turn(cobra)
	Journal.clear()
	_brain_turn(cobra)
	_expect(_board.get_origin(cobra) != Vector2i(0, 0),
			"With a crate in the line the cobra should step instead.")
	_expect(target.hit_points == 50
			and target.active_transient_effects.is_empty()
			and not _journal_mentions_attack_on("Hero"),
			"A blocked cobra should not spit at the distant target.")
	_teardown_world()


func _test_out_of_line_steps() -> void:
	_setup_world()
	var cobra: Entity = _place_brain_actor(
			"Cobra", _cobra_data, Vector2i(0, 0), _melee_tree, true)
	cobra.team = Helper.EntityTeam.FOE
	var target: Entity = _place_target("Hero", Vector2i(6, 3))
	await _settle_brain(cobra)
	_begin_turn(cobra)
	Journal.clear()
	_brain_turn(cobra)
	_expect(_board.get_origin(cobra) != Vector2i(0, 0),
			"Out of line the cobra should step toward the target.")
	_expect(target.hit_points == 50
			and target.active_transient_effects.is_empty()
			and not _journal_mentions_attack_on("Hero"),
			"An out-of-line cobra should not spit.")
	_teardown_world()


func _test_blind_cobra_does_not_spit() -> void:
	_setup_world()
	var cobra: Entity = _place_brain_actor(
			"Cobra", _cobra_data, Vector2i(0, 0), _melee_tree, true)
	cobra.team = Helper.EntityTeam.FOE
	cobra.add_property(_blindness)
	_expect(cobra.has_property_id(&"blindness"),
			"The blind fixture should actually blind the cobra.")
	var target: Entity = _place_target("Hero", Vector2i(6, 0))
	await _settle_brain(cobra)
	_begin_turn(cobra)
	Journal.clear()
	_brain_turn(cobra)
	_expect(_board.get_origin(cobra) == Vector2i(0, 0)
			and target.hit_points == 50
			and target.active_transient_effects.is_empty()
			and _journal_lines_with("Spit") == 0,
			"A blind cobra should not spit at an unseen target.")
	_teardown_world()


func _test_invisible_target_no_spit() -> void:
	_setup_world()
	var cobra: Entity = _place_brain_actor(
			"Cobra", _cobra_data, Vector2i(0, 0), _melee_tree, true)
	cobra.team = Helper.EntityTeam.FOE
	var target: Entity = _place_target("Hero", Vector2i(6, 0))
	target.add_property(_invisibility)
	_expect(target.is_invisible,
			"The invisible fixture should actually hide the target.")
	await _settle_brain(cobra)
	_begin_turn(cobra)
	Journal.clear()
	_brain_turn(cobra)
	_expect(_board.get_origin(cobra) == Vector2i(0, 0)
			and target.hit_points == 50
			and target.active_transient_effects.is_empty()
			and _journal_lines_with("Spit") == 0,
			"A cobra should not spit at a target it cannot see.")
	_teardown_world()


func _test_no_ranged_natural_steps() -> void:
	_setup_world()
	var claw: NaturalAttackData = NaturalAttackData.new()
	claw.name = "Claw"
	claw.damage_dice = 1
	claw.damage_sides = 6
	var claw_data: EntityData = _make_kind_data([claw])
	var attacker: Entity = _place_brain_actor(
			"Louse", claw_data, Vector2i(0, 0), _melee_tree, true)
	attacker.team = Helper.EntityTeam.FOE
	var target: Entity = _place_target("Hero", Vector2i(6, 0))
	await _settle_brain(attacker)
	_begin_turn(attacker)
	Journal.clear()
	_brain_turn(attacker)
	_expect(_board.get_origin(attacker) != Vector2i(0, 0),
			"An entity with no ranged natural attack should step "
			+ "toward the distant target as before.")
	_expect(target.hit_points == 50
			and target.active_transient_effects.is_empty(),
			"A melee-only brain should not spit.")
	_teardown_world()


func _test_item_loadout_blocks_natural_ranged() -> void:
	_setup_world()
	var spit: NaturalAttackData = NaturalAttackData.new()
	spit.name = "Spit"
	spit.ranged = true
	spit.min_range = 5
	spit.max_range = 8
	var archer_data: EntityData = EntityData.new()
	archer_data.race = _human_race
	archer_data.base_abilities = _base_abilities
	archer_data.natural_attacks = [spit]
	var archer: Entity = _place_brain_actor(
			"Archer", archer_data, Vector2i(0, 0), _melee_tree, true)
	archer.team = Helper.EntityTeam.FOE
	var bow: Item = _make_item(_bow_data)
	var arrow: Item = _make_item(_arrow_data)
	archer.inventory = [bow, arrow]
	_expect(archer.equip(bow) == Entity.EquipResult.EQUIPPED
			and archer.equip(arrow) == Entity.EquipResult.EQUIPPED,
			"The bow fixture should equip.")
	_expect(Ranged.can_use(archer),
			"The fixture should have a ranged item loadout.")
	var target: Entity = _place_target("Hero", Vector2i(6, 0))
	await _settle_brain(archer)
	_begin_turn(archer)
	Journal.clear()
	_brain_turn(archer)
	_expect(_board.get_origin(archer) != Vector2i(0, 0),
			"With an item loadout the natural ranged branch should stay "
			+ "unused and the archer steps.")
	_expect(target.hit_points == 50
			and target.active_transient_effects.is_empty()
			and _journal_lines_with("Spit") == 0,
			"An armed archer should not spit a natural attack.")
	_teardown_world()


func _setup_world() -> void:
	_level = Level.new()
	_board = Board.new()
	_board.name = "Board"
	_level.add_child(_board)
	add_child(_level)
	_level.ensure_references()
	_actions = EntityActions.new()
	add_child(_actions)
	_actions.board = _board
	_perception = Perception.new(_board)
	_actions.perception = _perception


func _teardown_world() -> void:
	Journal.speaker = null
	Journal.clear()
	if is_instance_valid(_actions):
		_actions.free()
	_actions = null
	if is_instance_valid(_level):
		_level.free()
	_level = null
	_board = null
	_perception = null


func _place_brain_actor(entity_name: String, entity_data: EntityData,
		origin: Vector2i, tree: BehaviorTree, wide_fov: bool) -> Entity:
	var entity: Entity = Entity.new()
	entity.data = entity_data
	entity.display_name = entity_name
	entity.walkable = false
	var brain: BrainComponent = BrainComponent.new()
	brain.behavior_tree = tree
	entity.add_child(brain)
	_level.add_child(entity)
	_board.place(entity, origin)
	entity.max_hit_points = 50
	entity.hit_points = 50
	if wide_fov:
		# Fixture FOV: the authored default is 4, too short to see the
		# distance-6 target these scenarios are built around.
		entity.fov = 10
	return entity


func _place_target(entity_name: String, origin: Vector2i) -> Entity:
	var entity_data: EntityData = EntityData.new()
	entity_data.race = _human_race
	entity_data.base_abilities = _base_abilities
	var entity: Entity = Entity.new()
	entity.data = entity_data
	entity.display_name = entity_name
	entity.walkable = false
	entity.team = Helper.EntityTeam.FRIEND
	_level.add_child(entity)
	_board.place(entity, origin)
	entity.max_hit_points = 50
	entity.hit_points = 50
	return entity


func _make_kind_data(attacks: Array[NaturalAttackData]) -> EntityData:
	var entity_data: EntityData = EntityData.new()
	var race: RaceData = RaceData.new()
	var body: BodyData = BodyData.new()
	body.anatomy = [_main_hand]
	race.body = body
	entity_data.race = race
	entity_data.natural_attacks = attacks
	var abilities: AbilityScores = AbilityScores.new()
	abilities.set_score(&"STR", 20)
	abilities.set_score(&"DEX", 10)
	entity_data.base_abilities = abilities
	return entity_data


func _make_item(item_data: ItemData) -> Item:
	var item: Item = Item.new()
	item.data = item_data
	var polygon: Polygon2D = Polygon2D.new()
	polygon.polygon = PackedVector2Array([
		Vector2(-8, -8), Vector2(8, -8), Vector2(8, 8), Vector2(-8, 8),
	])
	item.add_child(polygon)
	return item


func _settle_brain(actor: Entity) -> void:
	var brain: BrainComponent = actor.brain as BrainComponent
	brain.configure(_actions, _perception)
	for _frame: int in 3:
		await get_tree().process_frame


func _brain_turn(actor: Entity) -> void:
	(actor.brain as BrainComponent).take_turn()


func _begin_turn(actor: Entity) -> void:
	_actions.begin_turn(actor)
	_actions.board = _board


func _journal_lines_with(text: String) -> int:
	var result: int = 0
	for line: String in Journal.entries:
		if line.contains(text):
			result += 1
	return result


func _journal_mentions_attack_on(target_name: String) -> bool:
	for line: String in Journal.entries:
		if (line.contains(target_name)
				and (line.contains(" misses ")
						or line.contains(" hits ")
						or line.contains("critical hit "))):
			return true
	return false


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
