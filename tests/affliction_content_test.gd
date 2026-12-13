extends Node

## Authored affliction content: the louse brain, nits and poisoning
## symptoms as shipped, and the potion id rename.

var failures: PackedStringArray = []

var _blood: AnatomyData = null
var _floor_terrain: TerrainData = null
var _poison: ResistanceData = null
var _louse_scene: PackedScene = null
var _level: Level = null
var _board: Board = null
var _entities_node: Node2D = null
var _universe: Universe = null


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_blood = load("res://resources/bodyparts/shared/blood.tres") as AnatomyData
	_floor_terrain = load(
			"res://resources/terrain/dungeon_floor.tres") as TerrainData
	_poison = load("res://resources/resistances/poison.tres") as ResistanceData
	_louse_scene = load(
			"res://scenes/entities/insects/giant_louse.tscn") as PackedScene
	_expect(_blood != null and _floor_terrain != null and _poison != null
			and _louse_scene != null,
			"Blood, floor, poison and the louse scene should load.")
	if _blood and _floor_terrain and _poison and _louse_scene:
		_test_louse_brain()
		_test_nits_authoring()
		_test_poisoning_authoring()
		_test_potion_id()
		_test_authored_effects_apply()
	_teardown_world()
	_report_and_finish()


func _test_louse_brain() -> void:
	var louse: Entity = _louse_scene.instantiate() as Entity
	_expect(louse != null, "The louse scene should root an entity.")
	if not louse:
		return
	_expect(louse.team == Helper.EntityTeam.FOE and not louse.walkable
			and louse.tile_size == 1,
			"The louse should stay a one-tile foe that blocks its tile.")
	var brain: BrainComponent = (
			louse.get_node_or_null("BrainComponent") as BrainComponent)
	_expect(brain != null, "The louse scene should carry a BrainComponent.")
	if brain:
		var melee_tree: BehaviorTree = load(
				"res://ai/brains/melee_chaser.tres") as BehaviorTree
		_expect(brain.behavior_tree != null
				and brain.behavior_tree == melee_tree,
				"The louse brain should use the melee_chaser behavior tree.")
	louse.free()


func _test_nits_authoring() -> void:
	var nits: AfflictionData = load(
			"res://resources/afflictions/nits.tres") as AfflictionData
	_expect(nits != null and nits.symptoms.size() == 1,
			"Nits should carry exactly one authored symptom.")
	if not nits or nits.symptoms.size() != 1:
		return
	var symptom: AfflictionSymptom = nits.symptoms[0]
	_expect(is_equal_approx(symptom.probability, 0.01),
			"The nits symptom should roll at 1%.")
	_expect(symptom.journal_message == "Lice crawl out of %s's hair!",
			"The nits symptom should carry its journal message.")
	_expect(symptom.effects.size() == 1
			and symptom.effects[0] is SpawnCreaturesEffect,
			"The nits symptom should be a single spawn effect.")
	if symptom.effects.size() != 1:
		return
	var effect: SpawnCreaturesEffect = symptom.effects[0] as SpawnCreaturesEffect
	_expect(effect.spec != null, "The nits spawn effect should carry a spec.")
	if not effect.spec:
		return
	_expect(effect.spec.entries.size() == 1
			and effect.spec.entries[0] != null
			and effect.spec.entries[0].scene_path
					== "res://scenes/entities/insects/giant_louse.tscn",
			"The nits spec should spawn giant lice (by path, breaking the "
			+ "louse scene cycle).")
	_expect(effect.spec.min_count == 1 and effect.spec.max_count == 3
			and effect.spec.max_distance == 10,
			"The nits spec should roll 1-3 lice within distance 10.")


func _test_poisoning_authoring() -> void:
	var poisoning: AfflictionData = load(
			"res://resources/afflictions/poisoning.tres") as AfflictionData
	_expect(poisoning != null and poisoning.symptoms.size() == 1,
			"Poisoning should carry exactly one authored symptom.")
	if not poisoning or poisoning.symptoms.size() != 1:
		return
	var symptom: AfflictionSymptom = poisoning.symptoms[0]
	_expect(is_equal_approx(symptom.probability, 0.5),
			"The placeholder poisoning symptom should roll at 50%.")
	_expect(symptom.effects.size() == 1
			and symptom.effects[0] is DamageSymptomEffect,
			"The poisoning symptom should be a single damage effect.")
	if symptom.effects.size() != 1:
		return
	var effect: DamageSymptomEffect = (
			symptom.effects[0] as DamageSymptomEffect)
	_expect(effect.damage_type != null and effect.damage_type.id == &"poison",
			"The poisoning damage should be typed as poison.")
	_expect(effect.dice_count == 1 and effect.dice_sides == 3
			and effect.bonus == 0,
			"The placeholder poisoning damage should be 1d3.")


func _test_potion_id() -> void:
	var potion: ConsumableData = (
			load("res://resources/items/potions/potion_of_recovery.tres")
			as ConsumableData)
	_expect(potion != null and potion.id == &"potion_of_recovery",
			"The recovery potion should use the corrected id.")
	_expect(potion != null and potion.name == "Potion of Recovery",
			"The recovery potion should keep its display name.")


func _test_authored_effects_apply() -> void:
	_setup_world()
	var nits: AfflictionData = load(
			"res://resources/afflictions/nits.tres") as AfflictionData
	var poisoning: AfflictionData = load(
			"res://resources/afflictions/poisoning.tres") as AfflictionData
	var hero: Entity = _place_entity("Hero", Vector2i.ZERO, [])
	_observe_from(hero)
	_expect(hero.add_affliction(nits) == Entity.AfflictResult.ADDED,
			"The hero should accept the authored nits.")

	var spawn_effect: SymptomEffect = nits.symptoms[0].effects[0]
	var before: int = _board.get_entities().size()
	_expect(spawn_effect.apply(hero, nits),
			"The authored nits effect should report its spawn.")
	var spawned_count: int = _board.get_entities().size() - before
	_expect(spawned_count >= 1 and spawned_count <= 3,
			"The authored nits effect should spawn 1-3 lice (got %d)."
			% spawned_count)

	var damage_effect: SymptomEffect = poisoning.symptoms[0].effects[0]
	Dice.seed_rng(3)
	_expect(damage_effect.apply(hero, poisoning),
			"The authored poisoning effect should report its damage.")
	_expect(hero.hit_points >= 47 and hero.hit_points < 50,
			"The authored poisoning effect should deal 1d3 poison damage.")

	var immunity: ResistanceEntry = ResistanceEntry.new()
	immunity.type = _poison
	immunity.percent = 100
	var immune_hero: Entity = _place_entity("Immune Hero", Vector2i(3, 0),
			[immunity])
	_expect(not damage_effect.apply(immune_hero, poisoning)
			and immune_hero.hit_points == 50,
			"The authored poisoning effect should not hurt the immune.")

	Journal.clear()
	Journal.affliction_symptom(hero, nits, "The itching will not stop!")
	_expect(Journal.entries.has("The itching will not stop!"),
			"A symptom message without %s should journal verbatim.")


func _setup_world() -> void:
	_level = Level.new()
	_board = Board.new()
	_board.name = "Board"
	_level.add_child(_board)
	_entities_node = Node2D.new()
	_entities_node.name = "Entities"
	_level.add_child(_entities_node)
	add_child(_level)
	_level.ensure_references()
	for x: int in range(-5, 6):
		for y: int in range(-5, 6):
			_board.set_terrain(Vector2i(x, y), _floor_terrain)
	_universe = Universe.new()
	_universe.active_level = _level


func _teardown_world() -> void:
	Journal.speaker = null
	Journal.clear()
	if is_instance_valid(_universe):
		_universe.free()
	_universe = null
	if is_instance_valid(_level):
		_level.free()
	_level = null
	_board = null
	_entities_node = null


func _observe_from(observer: Entity) -> void:
	_universe.party = [observer]
	_universe.current_player_entity = observer


func _place_entity(entity_display_name: String, origin: Vector2i,
		resistance_entries: Array[ResistanceEntry]) -> Entity:
	var race: RaceData = RaceData.new()
	var body: BodyData = BodyData.new()
	body.anatomy = [_blood]
	race.body = body
	var entity_data: EntityData = EntityData.new()
	entity_data.race = race
	entity_data.base_abilities = AbilityScores.new()
	entity_data.resistances = resistance_entries
	var entity: Entity = Entity.new()
	entity.data = entity_data
	entity.display_name = entity_display_name
	entity.walkable = false
	entity.is_playable = true
	_entities_node.add_child(entity)
	_board.place(entity, origin)
	entity.max_hit_points = 50
	entity.hit_points = 50
	entity._update_properties()
	return entity


func _report_and_finish() -> void:
	if failures.is_empty():
		print("Affliction content tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
