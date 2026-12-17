extends Node

## Stunned: with stun_chance forced to 1.0 every covered action entry point
## spends the action (STUNNED label, journal line for playable entities,
## ACTION_COST) with no side effect; at 0.0 behaviour is unchanged. Stun
## rolls before confusion, exactly once per attempt (nested continuations
## and universe confirmation re-entries never roll again), and only after
## every refusal that costs no turn. Wait, the auto-slot follow-ups,
## drop_all_on_death and apply_scroll_to_items are excluded.

var failures: PackedStringArray = []

var _stunned: PropertyData = null
var _confusion: PropertyData = null
var _blindness: PropertyData = null
var _blinking: PropertyData = null
var _literacy_skill: SkillData = null
var _human_race: RaceData = null
var _main_hand: AnatomyData = null
var _healing_spell: SpellData = null
var _sword_data: WeaponData = null
var _dagger_data: WeaponData = null
var _bow_data: WeaponData = null
var _arrow_data: WeaponData = null
var _key_data: ItemData = null
var _lock_data: LockData = null
var _class_data: ClassData = null
var _base_abilities: AbilityScores = null
var _potion_data: ConsumableData = null
var _flask_scene: PackedScene = null
var _wand_data: WandData = null
var _healing_scroll_data: ScrollData = null
var _charging_scroll_data: ScrollData = null

var _level: Level = null
var _board: Board = null
var _actions: EntityActions = null
var _universe: Universe = null
var _turn_manager: TurnManager = null
var _observer: Entity = null
var _wall_terrain: TerrainData = null
var _created_entities: Array[Entity] = []
var _created_items: Array[Item] = []
var _created_doors: Array[Door] = []
var _created_nodes: Array[Node] = []
var _attack_confirmation_count: int = 0
var _scroll_target_count: int = 0


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_stunned = load(
			"res://resources/properties/stunned.tres") as PropertyData
	_confusion = load(
			"res://resources/properties/confusion.tres") as PropertyData
	_blindness = load(
			"res://resources/properties/blindness.tres") as PropertyData
	_blinking = load(
			"res://resources/properties/blinking.tres") as PropertyData
	_literacy_skill = load(
			"res://resources/skills/literacy.tres") as SkillData
	_human_race = load(
			"res://resources/races/human.tres") as RaceData
	_main_hand = load(
			"res://resources/bodyparts/shared/main_hand.tres") as AnatomyData
	_healing_spell = load(
			"res://resources/spells/clerical/healing.tres") as SpellData
	_sword_data = load(
			"res://resources/items/weapons/long_sword.tres") as WeaponData
	_dagger_data = load(
			"res://resources/items/weapons/dagger.tres") as WeaponData
	_bow_data = load(
			"res://resources/items/weapons/bow.tres") as WeaponData
	_arrow_data = load(
			"res://resources/items/weapons/arrow.tres") as WeaponData
	_key_data = load(
			"res://resources/items/tools/skeleton_key.tres") as ItemData
	_lock_data = load(
			"res://resources/locks/door_skeleton_key.tres") as LockData
	_class_data = load(
			"res://resources/classes/barbarian.tres") as ClassData
	_potion_data = load(
			"res://resources/items/potions/potion_of_speed.tres"
			) as ConsumableData
	_flask_scene = load(
			"res://scenes/items/tools/glass_flask.tscn") as PackedScene
	_wand_data = load(
			"res://resources/items/wands/wand_of_healing.tres") as WandData
	_healing_scroll_data = load(
			"res://resources/items/scrolls/scroll_of_healing.tres"
			) as ScrollData
	_charging_scroll_data = load(
			"res://resources/items/scrolls/scroll_of_charging.tres"
			) as ScrollData
	_expect(_stunned != null and _confusion != null and _blindness != null
			and _blinking != null and _literacy_skill != null
			and _human_race != null and _main_hand != null
			and _healing_spell != null and _sword_data != null
			and _dagger_data != null and _bow_data != null
			and _arrow_data != null and _key_data != null
			and _lock_data != null and _class_data != null
			and _potion_data != null
			and _flask_scene != null and _wand_data != null
			and _healing_scroll_data != null
			and _charging_scroll_data != null,
			"Stunned test content should load.")
	if not (_stunned and _confusion and _blindness and _blinking
			and _literacy_skill and _human_race and _main_hand
			and _healing_spell and _sword_data and _dagger_data
			and _bow_data and _arrow_data and _key_data and _lock_data
			and _class_data and _potion_data and _flask_scene and _wand_data
			and _healing_scroll_data and _charging_scroll_data):
		_report_and_finish()
		return
	_base_abilities = AbilityScores.new()
	for code: StringName in AbilityScores.CODES:
		_base_abilities.set_score(code, 10)
	_expect(_stunned.id == &"stunned"
			and _stunned.required_anatomy_flag == &""
			and _stunned.description.contains("25%"),
			"Authored stunned should have no anatomy requirement and "
			+ "describe the 25% lost-action effect.")

	_wall_terrain = TerrainData.new()
	_wall_terrain.walkable = false

	_level = Level.new()
	_board = Board.new()
	_board.name = "Board"
	_level.add_child(_board)
	_level.board = _board
	var items_node: Node2D = Node2D.new()
	items_node.name = "Items"
	_level.add_child(items_node)
	var decals_node: Node2D = Node2D.new()
	decals_node.name = "Decals"
	_level.add_child(decals_node)
	var entities_node: Node2D = Node2D.new()
	entities_node.name = "Entities"
	_level.add_child(entities_node)
	add_child(_level)
	_level.ensure_references()

	_universe = Universe.new()
	_universe.active_level = _level
	_turn_manager = TurnManager.new()
	_turn_manager.perception = Perception.new(_board)
	_universe.turn_manager = _turn_manager
	_universe.held_move = HeldMove.new()

	_actions = EntityActions.new()
	add_child(_actions)
	_actions.board = _board
	_actions.perception = _turn_manager.perception
	# actions.universe stays null except in the held-move and stairs
	# scenarios that exercise it: a bare universe has no HUD panels for
	# after_item_change to refresh.
	_actions.attack_confirmation_requested.connect(_on_attack_confirmation)
	_actions.scroll_target_requested.connect(_on_scroll_target)
	_expect(_actions.stun_chance == 0.25,
			"The default stun chance should be 25%.")

	_observer = _make_actor("Observer", Vector2i(50, 50), true, false)
	_universe.party = [_observer]
	_universe.current_player_entity = _observer

	_test_move_and_bump()
	_test_attack_and_bump_hostile()
	_test_confusion_interplay()
	_test_exactly_one_roll()
	_test_fire_ranged()
	_test_take_drop_throw()
	_test_drink()
	_test_read_book_and_scrolls()
	_test_equip_and_unequip()
	_test_zap_and_cast()
	_test_blink_interact_unlock_break()
	_test_use_stairs()
	_test_use_teleport_pad()
	_test_held_move_and_cpu_label()
	_test_excluded_paths()
	_test_hard_refusals_before_roll()

	Journal.speaker = null
	if is_instance_valid(_universe):
		_universe.free()
	if is_instance_valid(_turn_manager):
		_turn_manager.free()
	for node: Node in _created_nodes:
		if is_instance_valid(node):
			node.free()
	for item: Item in _created_items:
		if is_instance_valid(item):
			item.free()
	for entity: Entity in _created_entities:
		if is_instance_valid(entity):
			entity.free()
	if is_instance_valid(_actions):
		_actions.free()
	if is_instance_valid(_level):
		_level.free()
	_report_and_finish()


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _report_and_finish() -> void:
	if failures.is_empty():
		print("Stunned tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _on_attack_confirmation(_attacker: Entity, _target: Entity) -> void:
	_attack_confirmation_count += 1


func _on_scroll_target(_entity: Entity, _scroll_item: Item,
		_candidates: Array[Dictionary]) -> void:
	_scroll_target_count += 1


func _test_move_and_bump() -> void:
	var actor: Entity = _make_actor("Aria", Vector2i(0, 0), true, true)
	_set_chances(1.0, 0.25)
	_begin(actor)
	Journal.clear()
	var labels_before: Array[String] = _floating_label_texts(_level)
	_expect(_actions.bump(actor, Vector2i.RIGHT),
			"A stunned bump should return as a spent action.")
	_expect(_board.get_origin(actor) == Vector2i(0, 0),
			"A stunned bump should not move the actor.")
	_expect_stunned(labels_before, "Aria", "bump")
	_set_chances(0.0, 0.25)
	_begin(actor)
	Journal.clear()
	_expect(_actions.bump(actor, Vector2i.RIGHT),
			"At stun 0 the bump should move as intended.")
	_expect(_board.get_origin(actor) == Vector2i(1, 0),
			"At stun 0 the bump should land on the intended tile.")

	var mover: Entity = _make_actor("Mover", Vector2i(0, 20), true, true)
	_set_chances(1.0, 0.25)
	_begin(mover)
	Journal.clear()
	labels_before = _floating_label_texts(_level)
	_expect(_actions.move(mover, Vector2i.RIGHT),
			"A stunned move should return as a spent action.")
	_expect(_board.get_origin(mover) == Vector2i(0, 20),
			"A stunned move should not move the actor.")
	_expect_stunned(labels_before, "Mover", "move")
	_set_chances(0.0, 0.25)
	_begin(mover)
	_expect(_actions.move(mover, Vector2i.RIGHT)
			and _board.get_origin(mover) == Vector2i(1, 20),
			"At stun 0 the move should step right.")


func _test_attack_and_bump_hostile() -> void:
	var actor: Entity = _make_actor("Aria", Vector2i(0, 40), true, true)
	var foe: Entity = _make_actor("Goblin", Vector2i(1, 40), false, false)
	foe.team = Helper.EntityTeam.FOE
	_set_chances(1.0, 0.25)
	_begin(actor)
	Journal.clear()
	var labels_before: Array[String] = _floating_label_texts(_level)
	_expect(_actions.attack(actor, foe),
			"A stunned attack should return as a spent action.")
	_expect(foe.hit_points == 50,
			"A stunned attack should not damage the target.")
	_expect_stunned(labels_before, "Aria", "attack")
	_set_chances(0.0, 0.25)
	_begin(actor)
	Journal.clear()
	Dice.seed_rng(1234)
	_expect(_actions.attack(actor, foe)
			and _journal_has_attack_on("Goblin"),
			"At stun 0 the attack should happen.")

	var bumper: Entity = _make_actor("Bryn", Vector2i(0, 60), true, true)
	bumper.team = Helper.EntityTeam.FRIEND
	var foe_two: Entity = _make_actor("Goblin", Vector2i(1, 60), false, false)
	foe_two.team = Helper.EntityTeam.FOE
	_set_chances(1.0, 0.25)
	_begin(bumper)
	Journal.clear()
	labels_before = _floating_label_texts(_level)
	_expect(_actions.bump(bumper, Vector2i.RIGHT),
			"A stunned bump into a hostile should spend the action.")
	_expect(foe_two.hit_points == 50
			and not _journal_has_attack_on("Goblin"),
			"A stunned bump into a hostile should not attack.")
	_expect_stunned(labels_before, "Bryn", "bump attack")
	_set_chances(0.0, 0.25)
	_begin(bumper)
	Journal.clear()
	Dice.seed_rng(1234)
	_expect(_actions.bump(bumper, Vector2i.RIGHT)
			and _journal_has_attack_on("Goblin"),
			"At stun 0 the bump should attack the hostile.")


func _test_confusion_interplay() -> void:
	# Stunned + confused casting stops at the confusion refusal: no stun
	# roll is consumed and no turn is spent.
	var caster: Entity = _make_actor("Aria", Vector2i(0, 80), true, true)
	caster.add_property(_confusion)
	caster.known_spells = [_healing_spell]
	caster.max_mana_points = 200
	caster.mana_points = 20
	_set_chances(1.0, 1.0)
	_actions._rng.seed = 777
	_begin(caster)
	Journal.clear()
	var labels_before: Array[String] = _floating_label_texts(_level)
	_expect(not _actions.cast_spell(caster, _healing_spell, Vector2i.ZERO),
			"A stunned and confused caster should not cast.")
	_expect(not _actions.has_acted() and caster.mana_points == 20,
			"The confusion refusal should spend no turn or mana.")
	_expect(Journal.entries.has("Aria is too confused to concentrate.")
			and not Journal.entries.has("Aria is stunned."),
			"The confusion refusal should win over the stun roll.")
	_expect(_last_label_is(labels_before, "CONFUSED"),
			"The confusion refusal should label CONFUSED, not STUNNED.")
	_expect_rng_untouched(777, "A confused cast refusal")

	# The same refusal order guards books.
	var reader: Entity = _make_actor("Bryn", Vector2i(0, 100), true, true)
	reader.add_property(_confusion)
	var book: Item = _make_item(_make_book_data(), false)
	reader.inventory = [book]
	_set_chances(1.0, 1.0)
	_begin(reader)
	Journal.clear()
	labels_before = _floating_label_texts(_level)
	_expect(not _actions.read(reader, book),
			"A stunned and confused reader should not read a book.")
	_expect(not _actions.has_acted() and reader.inventory.has(book),
			"The confused book refusal should spend no turn.")
	_expect(_last_label_is(labels_before, "CONFUSED")
			and not Journal.entries.has("Bryn is stunned."),
			"The book confusion refusal should precede the stun roll.")

	# At stun 1.0 a move never reaches the confusion roll: exactly one
	# randf (the stun roll) is consumed from _rng.
	var mover: Entity = _make_actor("Cara", Vector2i(0, 120), true, true)
	mover.add_property(_confusion)
	_wall_around(Vector2i(0, 120), [Vector2i.LEFT])
	_set_chances(1.0, 1.0)
	_actions._rng.seed = 4242
	_begin(mover)
	Journal.clear()
	labels_before = _floating_label_texts(_level)
	_expect(_actions.bump(mover, Vector2i.RIGHT),
			"A stunned confused bump should spend the action.")
	_expect(_board.get_origin(mover) == Vector2i(0, 120),
			"A stunned confused bump should not move or redirect.")
	_expect_stunned(labels_before, "Cara", "stunned confused bump")
	_expect(not Journal.entries.has("Cara stumbles."),
			"A triggered stun should never reach the confusion redirect.")
	var probe: RandomNumberGenerator = RandomNumberGenerator.new()
	probe.seed = 4242
	probe.randf()
	_expect(_actions._rng.randf() == probe.randf(),
			"A stunned bump should consume exactly the stun roll.")

	# At stun 0.0 + confusion 1.0 the move redirects as before.
	var redirected: Entity = _make_actor("Dara", Vector2i(0, 140),
			true, true)
	redirected.add_property(_confusion)
	_wall_around(Vector2i(0, 140), [Vector2i.LEFT])
	_set_chances(0.0, 1.0)
	_begin(redirected)
	Journal.clear()
	labels_before = _floating_label_texts(_level)
	_expect(_actions.bump(redirected, Vector2i.RIGHT),
			"At stun 0 the confused bump should redirect and spend.")
	_expect(_board.get_origin(redirected) == Vector2i(-1, 140),
			"At stun 0 the confused bump should take the only open tile.")
	_expect(_last_label_is(labels_before, "CONFUSED")
			and Journal.entries.has("Dara stumbles.")
			and not Journal.entries.has("Dara is stunned."),
			"At stun 0 the confusion redirect should happen unlabelled "
			+ "by stun.")

	# At stun 0.0 a confused actor's direct attack still happens.
	var attacker: Entity = _make_actor("Elin", Vector2i(0, 160), true, true)
	attacker.add_property(_confusion)
	var foe: Entity = _make_actor("Goblin", Vector2i(1, 160), false, false)
	foe.team = Helper.EntityTeam.FOE
	_set_chances(0.0, 1.0)
	_begin(attacker)
	Journal.clear()
	Dice.seed_rng(1234)
	_expect(_actions.attack(attacker, foe)
			and _journal_has_attack_on("Goblin"),
			"At stun 0 a confused direct attack should happen.")


func _test_exactly_one_roll() -> void:
	# Bump into a hostile: one stun roll for the whole bump -> attack.
	var actor: Entity = _make_actor("Aria", Vector2i(0, 180), true, true)
	actor.team = Helper.EntityTeam.FRIEND
	var foe: Entity = _make_actor("Goblin", Vector2i(1, 180), false, false)
	foe.team = Helper.EntityTeam.FOE
	_set_chances(0.0, 0.25)
	_actions._rng.seed = 2024
	_begin(actor)
	Journal.clear()
	Dice.seed_rng(1234)
	_expect(_actions.bump(actor, Vector2i.RIGHT)
			and _journal_has_attack_on("Goblin"),
			"The counted bump should attack at stun 0.")
	_expect_rng_after(2024, "bump into a hostile")

	# Bump into a confused redirect: stun roll, confusion roll, one pick,
	# and no second stun roll inside the redirected step.
	var stunned_confused: Entity = _make_actor("Bryn", Vector2i(0, 200),
			true, true)
	stunned_confused.add_property(_confusion)
	_wall_around(Vector2i(0, 200), [Vector2i.LEFT])
	_set_chances(0.0, 1.0)
	_actions._rng.seed = 99
	_begin(stunned_confused)
	Journal.clear()
	_expect(_actions.bump(stunned_confused, Vector2i.RIGHT)
			and _board.get_origin(stunned_confused) == Vector2i(-1, 200),
			"The counted confused bump should redirect to the open tile.")
	var probe: RandomNumberGenerator = RandomNumberGenerator.new()
	probe.seed = 99
	probe.randf()
	probe.randf()
	probe.randi_range(0, 0)
	_expect(_actions._rng.randf() == probe.randf(),
			"A confused redirect should roll stun exactly once.")

	# An accepted attack confirmation: the bump rolled, the universe's
	# follow-up attack call must not roll again.
	var prompter: Entity = _make_actor("Cara", Vector2i(0, 220), true, true)
	var neutral: Entity = _make_actor("Villager", Vector2i(1, 220),
			false, false)
	neutral.team = Helper.EntityTeam.FRIEND
	var brain_node: BrainComponent = BrainComponent.new()
	neutral.brain = brain_node
	_created_nodes.append(brain_node)
	_set_chances(0.0, 0.25)
	_actions._rng.seed = 555
	_begin(prompter)
	Journal.clear()
	var confirmations_before: int = _attack_confirmation_count
	_expect(not _actions.bump(prompter, Vector2i.RIGHT)
			and not _actions.has_acted(),
			"Bumping a neutral should open a confirmation, unspent.")
	_expect(_attack_confirmation_count == confirmations_before + 1,
			"The neutral bump should request one attack confirmation.")
	neutral.team = Helper.EntityTeam.FOE
	Dice.seed_rng(1234)
	_expect(_actions.attack(prompter, neutral)
			and _actions.has_acted()
			and _journal_has_attack_on("Villager"),
			"The accepted confirmation attack should happen.")
	_expect_rng_after(555, "an accepted confirmation")


func _test_fire_ranged() -> void:
	var actor: Entity = _make_actor("Aria", Vector2i(0, 240), true, true)
	var bow: Item = _make_item(_bow_data, false)
	var arrow: Item = _make_item(_arrow_data, false)
	actor.inventory = [bow, arrow]
	_expect(actor.equip(bow) == Entity.EquipResult.EQUIPPED,
			"The bow fixture should equip.")
	_expect(actor.equip(arrow) == Entity.EquipResult.EQUIPPED,
			"The arrow fixture should equip.")
	_expect(Ranged.can_use(actor),
			"The fixture should have a usable ranged loadout.")
	_set_chances(1.0, 0.25)
	_begin(actor)
	Journal.clear()
	var labels_before: Array[String] = _floating_label_texts(_level)
	_expect(_actions.fire_ranged(actor, Vector2i.RIGHT),
			"A stunned shot should return as a spent action.")
	_expect(arrow.is_equipped and actor.inventory.has(arrow),
			"A stunned shot should keep the projectile equipped.")
	_expect(not _journal_has("fired"),
			"A stunned shot should not journal a shot.")
	_expect_stunned(labels_before, "Aria", "fire_ranged")
	_set_chances(0.0, 0.25)
	_begin(actor)
	Journal.clear()
	_expect(_actions.fire_ranged(actor, Vector2i.RIGHT),
			"At stun 0 the shot should fire.")
	_expect(not arrow.is_equipped and _journal_has("fired")
			and _board.get_origin(arrow).x > 0,
			"At stun 0 the projectile should fly right and land.")


func _test_take_drop_throw() -> void:
	var actor: Entity = _make_actor("Aria", Vector2i(0, 260), true, true)
	var dagger: Item = _make_item(_dagger_data, true)
	_board.place(dagger, Vector2i(0, 260))
	_set_chances(1.0, 0.25)
	_begin(actor)
	Journal.clear()
	var labels_before: Array[String] = _floating_label_texts(_level)
	_expect(_actions.take(actor, dagger),
			"A stunned take should return as a spent action.")
	_expect(not actor.inventory.has(dagger)
			and _board.get_elements_at(Vector2i(0, 260)).has(dagger),
			"A stunned take should leave the item on the ground.")
	_expect_stunned(labels_before, "Aria", "take")
	_set_chances(0.0, 0.25)
	_begin(actor)
	_expect(_actions.take(actor, dagger) and actor.inventory.has(dagger),
			"At stun 0 the take should carry the item.")

	var dropper: Entity = _make_actor("Bryn", Vector2i(0, 280), true, true)
	var drop_item: Item = _make_item(_dagger_data, false)
	dropper.inventory = [drop_item]
	_set_chances(1.0, 0.25)
	_begin(dropper)
	Journal.clear()
	labels_before = _floating_label_texts(_level)
	_expect(_actions.drop(dropper, drop_item),
			"A stunned drop should return as a spent action.")
	_expect(dropper.inventory.has(drop_item),
			"A stunned drop should keep the item carried.")
	_expect_stunned(labels_before, "Bryn", "drop")
	_set_chances(0.0, 0.25)
	_begin(dropper)
	_expect(_actions.drop(dropper, drop_item)
			and not dropper.inventory.has(drop_item)
			and _board.get_origin(drop_item) == Vector2i(0, 280),
			"At stun 0 the drop should land on the actor's tile.")

	var thrower: Entity = _make_actor("Cara", Vector2i(0, 300), true, true)
	var thrown: Item = _make_item(_dagger_data, false)
	thrower.inventory = [thrown]
	_set_chances(1.0, 0.25)
	_begin(thrower)
	Journal.clear()
	labels_before = _floating_label_texts(_level)
	_expect(_actions.throw_item(thrower, thrown, Vector2i(3, 300)),
			"A stunned throw should return as a spent action.")
	_expect(thrower.inventory.has(thrown),
			"A stunned throw should keep the item carried.")
	_expect_stunned(labels_before, "Cara", "throw_item")
	_set_chances(0.0, 0.25)
	_begin(thrower)
	Journal.clear()
	_expect(_actions.throw_item(thrower, thrown, Vector2i(3, 300))
			and _board.get_origin(thrown) == Vector2i(3, 300)
			and Journal.entries.has("Cara threw the Dagger."),
			"At stun 0 the throw should land on the target tile.")


func _test_drink() -> void:
	var actor: Entity = _make_actor("Aria", Vector2i(0, 320), true, true)
	var flask: GlassFlask = _flask_scene.instantiate() as GlassFlask
	flask.data = _potion_data
	_level.items_node.add_child(flask)
	_created_items.append(flask)
	actor.inventory = [flask]
	_expect(flask.liquid_amount == 100,
			"The flask fixture should start full.")
	_set_chances(1.0, 0.25)
	_begin(actor)
	Journal.clear()
	var labels_before: Array[String] = _floating_label_texts(_level)
	_expect(_actions.drink(actor, flask),
			"A stunned drink should return as a spent action.")
	_expect(flask.liquid_amount == 100
			and not actor.has_property_id(&"quickness"),
			"A stunned drink should leave the flask full and untouched.")
	_expect_stunned(labels_before, "Aria", "drink")
	_set_chances(0.0, 0.25)
	_begin(actor)
	Journal.clear()
	_expect(_actions.drink(actor, flask)
			and flask.liquid_amount == 0
			and actor.has_property_id(&"quickness"),
			"At stun 0 the drink should empty the flask and apply.")


func _test_read_book_and_scrolls() -> void:
	var actor: Entity = _make_actor("Aria", Vector2i(0, 340), true, true)
	var book: Item = _make_item(_make_book_data(), false)
	actor.inventory = [book]
	var literacy_before: int = actor.get_skill_level(_literacy_skill)
	_set_chances(1.0, 0.25)
	_begin(actor)
	Journal.clear()
	var labels_before: Array[String] = _floating_label_texts(_level)
	_expect(_actions.read(actor, book),
			"A stunned book read should return as a spent action.")
	_expect(actor.inventory.has(book)
			and not actor.known_spells.has(_healing_spell)
			and actor.get_skill_level(_literacy_skill) == literacy_before,
			"A stunned read should keep the book and grant nothing.")
	_expect_stunned(labels_before, "Aria", "read book")
	_set_chances(0.0, 0.25)
	_begin(actor)
	_expect(_actions.read(actor, book)
			and actor.known_spells.has(_healing_spell)
			and not actor.inventory.has(book),
			"At stun 0 the book should be read and consumed.")

	var scroll_actor: Entity = _make_actor("Bryn", Vector2i(0, 360),
			true, true)
	scroll_actor.hit_points = 30
	var scroll: Item = _make_item(_healing_scroll_data, false)
	scroll_actor.inventory = [scroll]
	_set_chances(1.0, 0.25)
	_begin(scroll_actor)
	Journal.clear()
	labels_before = _floating_label_texts(_level)
	_expect(_actions.read(scroll_actor, scroll),
			"A stunned scroll read should return as a spent action.")
	_expect(scroll_actor.inventory.has(scroll)
			and scroll_actor.hit_points == 30,
			"A stunned scroll read should keep the scroll and no heal.")
	_expect_stunned(labels_before, "Bryn", "read scroll")
	_set_chances(0.0, 0.25)
	_begin(scroll_actor)
	_expect(_actions.read(scroll_actor, scroll)
			and not scroll_actor.inventory.has(scroll)
			and scroll_actor.hit_points > 30,
			"At stun 0 the scroll should be read and heal.")

	# Panel scroll: the roll happens before the panel opens, and the
	# target-selection second step (apply_scroll_to_items) never rolls.
	var panel_actor: Entity = _make_actor("Cara", Vector2i(0, 380),
			true, true)
	var wand: Wand = _make_wand(2)
	panel_actor.inventory = [wand]
	var panel_scroll: Item = _make_item(_charging_scroll_data, false)
	# The blessed outcome fills to maximum, so the charge assertion does
	# not depend on the amount roll.
	panel_scroll.mystic_modifier = Helper.MysticModifier.BLESSED
	panel_actor.inventory.append(panel_scroll)
	_set_chances(1.0, 0.25)
	_begin(panel_actor)
	Journal.clear()
	labels_before = _floating_label_texts(_level)
	var panels_before: int = _scroll_target_count
	_expect(_actions.read(panel_actor, panel_scroll),
			"A stunned panel read should return as a spent action.")
	_expect(panel_actor.inventory.has(panel_scroll)
			and wand.get_charges() == 2
			and _scroll_target_count == panels_before,
			"A stunned panel read should open no panel and charge nothing.")
	_expect_stunned(labels_before, "Cara", "read panel scroll")
	_set_chances(0.0, 0.25)
	_begin(panel_actor)
	_expect(not _actions.read(panel_actor, panel_scroll)
			and not _actions.has_acted()
			and _scroll_target_count == panels_before + 1,
			"At stun 0 the panel read should open the target panel.")
	_begin(panel_actor)
	_set_chances(1.0, 0.25)
	Journal.clear()
	labels_before = _floating_label_texts(_level)
	_expect(_actions.apply_scroll_to_items(panel_actor, panel_scroll, [wand]),
			"apply_scroll_to_items is the excluded second step.")
	_expect(wand.get_charges() > 2
			and not panel_actor.inventory.has(panel_scroll)
			and _floating_label_texts(_level).size() == labels_before.size(),
			"The applied scroll should charge the wand with no stun roll.")


func _test_equip_and_unequip() -> void:
	var actor: Entity = _make_actor("Aria", Vector2i(0, 400), true, true)
	var sword: Item = _make_item(_sword_data, false)
	actor.inventory = [sword]
	_set_chances(1.0, 0.25)
	_begin(actor)
	Journal.clear()
	var labels_before: Array[String] = _floating_label_texts(_level)
	_expect(_actions.equip(actor, sword) == Entity.EquipResult.REFUSED_STUNNED,
			"A stunned equip should report the stun refusal.")
	_expect(not sword.is_equipped,
			"A stunned equip should equip nothing.")
	_expect_stunned(labels_before, "Aria", "equip")
	_set_chances(0.0, 0.25)
	_begin(actor)
	_expect(_actions.equip(actor, sword) == Entity.EquipResult.EQUIPPED
			and sword.is_equipped,
			"At stun 0 the equip should succeed.")

	var unequipper: Entity = _make_actor("Bryn", Vector2i(0, 420),
			true, true)
	var worn: Item = _make_item(_sword_data, false)
	unequipper.inventory = [worn]
	_expect(unequipper.equip(worn) == Entity.EquipResult.EQUIPPED,
			"The worn fixture should equip.")
	_set_chances(1.0, 0.25)
	_begin(unequipper)
	Journal.clear()
	labels_before = _floating_label_texts(_level)
	_expect(_actions.equip(unequipper, worn)
			== Entity.EquipResult.REFUSED_STUNNED,
			"A stunned unequip should report the stun refusal.")
	_expect(worn.is_equipped,
			"A stunned unequip should leave the item worn.")
	_expect_stunned(labels_before, "Bryn", "unequip")
	_set_chances(0.0, 0.25)
	_begin(unequipper)
	_expect(_actions.equip(unequipper, worn)
			== Entity.EquipResult.UNEQUIPPED
			and not worn.is_equipped,
			"At stun 0 the unequip should succeed.")

	# A cursed unequip refusal costs no turn and precedes the stun roll.
	var cursed_actor: Entity = _make_actor("Cara", Vector2i(0, 440),
			true, true)
	var cursed: Item = _make_item(_sword_data, false)
	cursed_actor.inventory = [cursed]
	_expect(cursed_actor.equip(cursed) == Entity.EquipResult.EQUIPPED,
			"The cursed fixture should equip first.")
	cursed.mystic_modifier = Helper.MysticModifier.CURSED
	_set_chances(1.0, 0.25)
	_begin(cursed_actor)
	Journal.clear()
	labels_before = _floating_label_texts(_level)
	_expect(_actions.equip(cursed_actor, cursed)
			== Entity.EquipResult.REFUSED_CURSED,
			"A cursed unequip should refuse as cursed, not stunned.")
	_expect(not _actions.has_acted() and cursed.is_equipped
			and _floating_label_texts(_level).size() == labels_before.size(),
			"A cursed refusal should spend nothing and show no STUNNED.")
	_expect(_journal_has("could not remove"),
			"A cursed refusal should journal the removal refusal.")


func _test_zap_and_cast() -> void:
	var actor: Entity = _make_actor("Aria", Vector2i(0, 460), true, true)
	actor.hit_points = 10
	var wand: Wand = _make_wand(4)
	_equip_manual(actor, _main_hand, wand)
	_set_chances(1.0, 0.25)
	_begin(actor)
	Journal.clear()
	var labels_before: Array[String] = _floating_label_texts(_level)
	_expect(_actions.zap_wand(actor, wand, Vector2i.ZERO),
			"A stunned zap should return as a spent action.")
	_expect(wand.get_charges() == 4 and actor.hit_points == 10
			and not wand.has_been_used,
			"A stunned zap should use no charge and heal nothing.")
	_expect_stunned(labels_before, "Aria", "zap_wand")
	_set_chances(0.0, 0.25)
	_begin(actor)
	_expect(_actions.zap_wand(actor, wand, Vector2i.ZERO)
			and wand.get_charges() == 3 and actor.hit_points > 10,
			"At stun 0 the zap should heal and spend a charge.")

	var caster: Entity = _make_actor("Bryn", Vector2i(0, 480), true, true)
	caster.hit_points = 10
	caster.known_spells = [_healing_spell]
	caster.max_mana_points = 200
	caster.mana_points = 20
	_set_chances(1.0, 0.25)
	_begin(caster)
	Journal.clear()
	labels_before = _floating_label_texts(_level)
	_expect(_actions.cast_spell(caster, _healing_spell, Vector2i.ZERO),
			"A stunned cast should return as a spent action.")
	_expect(caster.mana_points == 20 and caster.hit_points == 10,
			"A stunned cast should spend no mana and heal nothing.")
	_expect_stunned(labels_before, "Bryn", "cast_spell")
	# Stunned alone can cast: at stun 0 the same cast succeeds.
	_set_chances(0.0, 0.25)
	_begin(caster)
	_expect(_actions.cast_spell(caster, _healing_spell, Vector2i.ZERO)
			and caster.mana_points == 20 - _healing_spell.mana_cost
			and caster.hit_points > 10,
			"At stun 0 the stunned caster should cast normally.")


func _test_blink_interact_unlock_break() -> void:
	var blink_actor: Entity = _make_actor("Aria", Vector2i(0, 500),
			true, true)
	blink_actor.add_property(_blinking)
	var blink_door: Door = _make_door(Vector2i(1, 500), false, 0)
	_set_chances(1.0, 0.25)
	_begin(blink_actor)
	Journal.clear()
	var labels_before: Array[String] = _floating_label_texts(_level)
	_expect(_actions.blink(blink_actor, blink_door),
			"A stunned blink should return as a spent action.")
	_expect(_board.get_origin(blink_actor) == Vector2i(0, 500),
			"A stunned blink should not cross the door.")
	_expect_stunned(labels_before, "Aria", "blink")
	_set_chances(0.0, 0.25)
	_begin(blink_actor)
	_expect(_actions.blink(blink_actor, blink_door)
			and _board.get_origin(blink_actor) == Vector2i(2, 500),
			"At stun 0 the blink should cross the door.")

	var interact_actor: Entity = _make_actor("Bryn", Vector2i(0, 520),
			true, true)
	var interact_door: Door = _make_door(Vector2i(1, 520), false, 0)
	_set_chances(1.0, 0.25)
	_begin(interact_actor)
	Journal.clear()
	labels_before = _floating_label_texts(_level)
	_expect(_actions.interact_with_object(
			interact_actor, interact_door, Door.ACTION_OPEN),
			"A stunned interaction should return as a spent action.")
	_expect(_metas(interact_door.get_interaction_choices(interact_actor))
			.has(&"open"),
			"A stunned interaction should leave the door closed.")
	_expect_stunned(labels_before, "Bryn", "interact_with_object")
	_set_chances(0.0, 0.25)
	_begin(interact_actor)
	_expect(_actions.interact_with_object(
			interact_actor, interact_door, Door.ACTION_OPEN)
			and _metas(interact_door.get_interaction_choices(interact_actor))
			.has(&"close"),
			"At stun 0 the interaction should open the door.")

	var unlock_actor: Entity = _make_actor("Cara", Vector2i(0, 540),
			true, true)
	var key: Item = _make_item(_key_data, false)
	_equip_manual(unlock_actor, _main_hand, key)
	var locked_door: Door = _make_door(Vector2i(1, 540), true, 0)
	_expect(locked_door.is_locked(),
			"The locked fixture door should start locked.")
	_set_chances(1.0, 0.25)
	_begin(unlock_actor)
	Journal.clear()
	labels_before = _floating_label_texts(_level)
	_expect(_actions.unlock_object(unlock_actor, locked_door),
			"A stunned unlock should return as a spent action.")
	_expect(locked_door.is_locked(),
			"A stunned unlock should leave the door locked.")
	_expect_stunned(labels_before, "Cara", "unlock_object")
	_set_chances(0.0, 0.25)
	_begin(unlock_actor)
	_expect(_actions.unlock_object(unlock_actor, locked_door)
			and not locked_door.is_locked(),
			"At stun 0 the unlock should succeed.")

	var break_actor: Entity = _make_actor("Dara", Vector2i(0, 560),
			true, true)
	var break_door: Door = _make_door(Vector2i(1, 560), false, 1)
	_set_chances(1.0, 0.25)
	_begin(break_actor)
	Journal.clear()
	labels_before = _floating_label_texts(_level)
	_expect(_actions.break_object(break_actor, break_door),
			"A stunned break should return as a spent action.")
	_expect(not break_door.is_broken(),
			"A stunned break should leave the door intact.")
	_expect_stunned(labels_before, "Dara", "break_object")
	_set_chances(0.0, 0.25)
	_begin(break_actor)
	_expect(_actions.break_object(break_actor, break_door)
			and break_door.is_broken(),
			"At stun 0 the break should break the door.")

	var terrain_actor: Entity = _make_actor("Elin", Vector2i(0, 580),
			true, true)
	var rock: TerrainData = TerrainData.new()
	rock.name = "Rock"
	rock.walkable = false
	rock.breakable = true
	rock.break_dc = 50
	_board.set_terrain(Vector2i(1, 580), rock)
	_set_chances(1.0, 0.25)
	_begin(terrain_actor)
	Journal.clear()
	labels_before = _floating_label_texts(_level)
	_expect(_actions.break_terrain(terrain_actor, Vector2i(1, 580)),
			"A stunned terrain break should return as a spent action.")
	_expect(_board.get_terrain_damage(Vector2i(1, 580)) == 0
			and _board.get_terrain(Vector2i(1, 580)) == rock,
			"A stunned terrain break should deal no damage.")
	_expect_stunned(labels_before, "Elin", "break_terrain")
	_set_chances(0.0, 0.25)
	_begin(terrain_actor)
	_expect(_actions.break_terrain(terrain_actor, Vector2i(1, 580))
			and _board.get_terrain_damage(Vector2i(1, 580)) > 0,
			"At stun 0 the terrain break should deal damage.")


func _test_use_stairs() -> void:
	_actions.universe = _universe
	# Each attempt uses its own target level: resolving a level twice
	# through the detached test universe would re-add it as a child.
	var blocked_actor: Entity = _make_actor("Aria", Vector2i(0, 600),
			true, true)
	var blocked_pair: Array = _make_stair_pair(&"stun_blocked_level",
			Vector2i(0, 600))
	var blocked_stairs: Stairs = blocked_pair[0] as Stairs
	_set_chances(1.0, 0.25)
	_begin(blocked_actor)
	Journal.clear()
	var labels_before: Array[String] = _floating_label_texts(_level)
	_expect(_actions.use_stairs(blocked_actor, blocked_stairs),
			"A stunned stair use should return as a spent action.")
	_expect(Level.of(blocked_actor) == _level
			and _board.get_origin(blocked_actor) == Vector2i(0, 600),
			"A stunned stair use should leave the actor in place.")
	_expect_stunned(labels_before, "Aria", "use_stairs")

	var free_actor: Entity = _make_actor("Bryn", Vector2i(0, 620),
			true, true)
	var free_pair: Array = _make_stair_pair(&"stun_free_level",
			Vector2i(0, 620))
	var free_stairs: Stairs = free_pair[0] as Stairs
	var free_target: Level = free_pair[1] as Level
	_set_chances(0.0, 0.25)
	_begin(free_actor)
	_expect(_actions.use_stairs(free_actor, free_stairs)
			and Level.of(free_actor) == free_target,
			"At stun 0 the stair use should transfer the actor.")
	_actions.universe = null


func _test_use_teleport_pad() -> void:
	var blocked_actor: Entity = _make_actor("Aria", Vector2i(0, 700),
			true, true)
	var blocked_pad: TeleportPad = _make_pad_pair(Vector2i(0, 700),
			Vector2i(5, 700))
	_set_chances(1.0, 0.25)
	_begin(blocked_actor)
	Journal.clear()
	var labels_before: Array[String] = _floating_label_texts(_level)
	_expect(_actions.use_teleport_pad(blocked_actor, blocked_pad),
			"A stunned pad use should return as a spent action.")
	_expect(_board.get_origin(blocked_actor) == Vector2i(0, 700),
			"A stunned pad use should leave the actor in place.")
	_expect_stunned(labels_before, "Aria", "use_teleport_pad")

	var free_actor: Entity = _make_actor("Bryn", Vector2i(0, 720),
			true, true)
	var free_pad: TeleportPad = _make_pad_pair(Vector2i(0, 720),
			Vector2i(5, 720))
	_set_chances(0.0, 0.25)
	_begin(free_actor)
	_expect(_actions.use_teleport_pad(free_actor, free_pad)
			and _board.get_origin(free_actor) == Vector2i(5, 720),
			"At stun 0 the pad use should teleport the actor.")


## A linked pair of teleport pads on the main board; returns the source pad
## at [param origin]. The destination pad sits at [param destination].
func _make_pad_pair(origin: Vector2i, destination: Vector2i) -> TeleportPad:
	var source_pad: TeleportPad = TeleportPad.new()
	source_pad.name = "SourcePad"
	_level.add_child(source_pad)
	_board.place(source_pad, origin)
	var destination_pad: TeleportPad = TeleportPad.new()
	destination_pad.name = "DestinationPad"
	_level.add_child(destination_pad)
	_board.place(destination_pad, destination)
	source_pad.destination = destination_pad
	destination_pad.destination = source_pad
	_created_nodes.append(source_pad)
	_created_nodes.append(destination_pad)
	return source_pad


## A source [Stairs] on [param origin] in the main level plus a detached
## target level registered with the universe, returned as
## [source stairs, target level]. The target's elements count as loaded
## so resolving it never touches a scene file.
func _make_stair_pair(target_level_id: StringName,
		origin: Vector2i) -> Array:
	var target_data: LevelData = LevelData.new()
	target_data.id = target_level_id
	var target_level: Level = Level.new()
	target_level.name = "StunTarget"
	var target_board: Board = Board.new()
	target_board.name = "Board"
	target_level.add_child(target_board)
	target_level.board = target_board
	var target_entities: Node2D = Node2D.new()
	target_entities.name = "Entities"
	target_level.add_child(target_entities)
	target_level._elements_loaded = true
	var arrival: Stairs = Stairs.new()
	arrival.name = "Arrival"
	arrival.stairs_id = &"arrival_stairs"
	target_level.add_child(arrival)
	# find_stairs only matches owned nodes, like scene-authored stairs.
	arrival.owner = target_level
	target_board.place(arrival, Vector2i(5, 5))
	_universe.levels[target_data.id] = target_level
	var stairs: Stairs = Stairs.new()
	stairs.name = "Stairs"
	stairs.stairs_id = &"source_stairs"
	stairs.target_level = target_data
	stairs.target_stairs_id = &"arrival_stairs"
	_level.entities_node.add_child(stairs)
	_board.place(stairs, origin)
	_created_nodes.append(stairs)
	_created_nodes.append(arrival)
	_created_nodes.append(target_level)
	return [stairs, target_level]


func _test_held_move_and_cpu_label() -> void:
	var actor: Entity = _make_actor("Aria", Vector2i(0, 620), true, true)
	_universe.held_move.start(&"right", actor)
	_expect(_universe.held_move.active,
			"The held-move fixture should start active.")
	_set_chances(1.0, 0.25)
	_actions.universe = _universe
	_begin(actor)
	Journal.clear()
	_expect(_actions.bump(actor, Vector2i.RIGHT),
			"A stunned held bump should spend the action.")
	_expect(not _universe.held_move.active
			and _actions.last_move_redirected
			and not _universe._path_move_active,
			"A stun should cancel held-key/click-to-move like a redirect.")
	_actions.universe = null

	var cpu: Entity = _make_actor("Louse", Vector2i(2, 640), false, true)
	var watcher: Entity = _make_actor("Watcher", Vector2i(1, 640),
			true, false)
	_universe.current_player_entity = watcher
	_set_chances(1.0, 0.25)
	_begin(cpu)
	Journal.clear()
	var labels_before: Array[String] = _floating_label_texts(_level)
	_expect(_actions.move(cpu, Vector2i.RIGHT),
			"A stunned CPU move should spend the action.")
	_expect(_board.get_origin(cpu) == Vector2i(2, 640),
			"A stunned CPU move should not move.")
	_expect(_last_label_is(labels_before, "STUNNED"),
			"A visible non-playable entity should show STUNNED.")
	_expect(not Journal.entries.has("Louse is stunned."),
			"A non-playable stun should write no journal line.")
	_universe.current_player_entity = _observer


func _test_excluded_paths() -> void:
	# Wait is excluded: no roll, no label, turn spent as always.
	var waiter: Entity = _make_actor("Aria", Vector2i(0, 660), true, true)
	_set_chances(1.0, 0.25)
	_begin(waiter)
	Journal.clear()
	var labels_before: Array[String] = _floating_label_texts(_level)
	_expect(_actions.wait(waiter) and _actions.has_acted(),
			"Wait should spend the turn even when stunned.")
	_expect(_floating_label_texts(_level).size() == labels_before.size()
			and not Journal.entries.has("Aria is stunned."),
			"Wait should never roll stun.")

	# Queued auto-slot follow-ups are excluded from the roll.
	var auto_actor: Entity = _make_actor("Bryn", Vector2i(0, 680),
			true, true)
	var auto_item: Item = _make_item(_dagger_data, true)
	_board.place(auto_item, Vector2i(0, 680))
	auto_actor.pending_auto_slot_actions = [{
		"slot": _main_hand,
		"identity": auto_actor.make_item_stack_identity(auto_item),
		"origin": Vector2i(0, 680),
		"phase": &"take",
	}]
	_set_chances(1.0, 0.25)
	_begin(auto_actor)
	Journal.clear()
	labels_before = _floating_label_texts(_level)
	_expect(_actions.perform_pending_auto_slot_action(auto_actor),
			"A queued auto-slot take should run when stunned.")
	_expect(auto_actor.inventory.has(auto_item)
			and _floating_label_texts(_level).size() == labels_before.size(),
			"An auto-slot take should carry the item with no stun roll.")

	# Death drops are excluded.
	var fallen: Entity = _make_actor("Cara", Vector2i(0, 700), true, true)
	var loot: Item = _make_item(_dagger_data, false)
	fallen.inventory = [loot]
	labels_before = _floating_label_texts(_level)
	_actions.drop_all_on_death(fallen)
	_expect(not fallen.inventory.has(loot)
			and _board.get_origin(loot) == Vector2i(0, 700)
			and _floating_label_texts(_level).size() == labels_before.size(),
			"Death drops should land the loot with no stun roll.")


func _test_hard_refusals_before_roll() -> void:
	# Blindness blocks reading before any stun roll.
	var blind_actor: Entity = _make_actor("Aria", Vector2i(0, 720),
			true, true)
	blind_actor.add_property(_blindness)
	var blind_book: Item = _make_item(_make_book_data(), false)
	blind_actor.inventory = [blind_book]
	_set_chances(1.0, 0.25)
	_actions._rng.seed = 31337
	_begin(blind_actor)
	Journal.clear()
	_expect(not _actions.read(blind_actor, blind_book),
			"A blind stunned reader should be refused.")
	_expect(not _actions.has_acted()
			and blind_actor.inventory.has(blind_book)
			and Journal.entries.has("Aria can't see."),
			"The blindness refusal should spend nothing.")
	_expect_rng_untouched(31337, "a blind read refusal")

	# CAN'T TAKE precedes the stun roll.
	var part: AnatomyData = AnatomyData.new()
	part.id = &"test_part"
	part.can_take_items = false
	part.can_throw_items = false
	var body: BodyData = BodyData.new()
	body.anatomy = [part]
	var no_take_race: RaceData = RaceData.new()
	no_take_race.body = body
	var incapable: Entity = _make_actor("Bryn", Vector2i(0, 740),
			true, true, no_take_race)
	var heavy_less: Item = _make_item(_dagger_data, true)
	_board.place(heavy_less, Vector2i(0, 740))
	_set_chances(1.0, 0.25)
	_begin(incapable)
	Journal.clear()
	var labels_before: Array[String] = _floating_label_texts(_level)
	_expect(not _actions.take(incapable, heavy_less),
			"A stunned actor with no take part should be refused.")
	_expect(not _actions.has_acted()
			and not incapable.inventory.has(heavy_less),
			"The CAN'T TAKE refusal should spend no turn.")
	_expect(_last_label_is(labels_before, "CAN'T TAKE"),
			"The CAN'T TAKE refusal should label CAN'T TAKE, not STUNNED.")

	# Not enough mana precedes the stun roll.
	var poor_caster: Entity = _make_actor("Cara", Vector2i(0, 760),
			true, true)
	poor_caster.known_spells = [_healing_spell]
	poor_caster.max_mana_points = 200
	poor_caster.mana_points = 0
	_set_chances(1.0, 0.25)
	_begin(poor_caster)
	Journal.clear()
	labels_before = _floating_label_texts(_level)
	_expect(not _actions.cast_spell(poor_caster, _healing_spell,
			Vector2i.ZERO),
			"A stunned caster without mana should be refused.")
	_expect(not _actions.has_acted()
			and Journal.entries.has(
					"Cara does not have enough mana to cast Healing."),
			"The mana refusal should spend nothing and journal only it.")
	_expect(_floating_label_texts(_level).size() == labels_before.size(),
			"The mana refusal should show no STUNNED label.")


func _make_actor(entity_name: String, origin: Vector2i, playable: bool,
		stunned: bool, race_data: RaceData = null) -> Entity:
	var entity_data: EntityData = EntityData.new()
	entity_data.race = race_data if race_data else _human_race
	entity_data.base_abilities = _base_abilities
	var entity: Entity = Entity.new()
	entity.data = entity_data
	entity.entity_class = _class_data
	entity.display_name = entity_name
	entity.is_playable = playable
	entity.walkable = false
	_add_polygon(entity)
	_level.entities_node.add_child(entity)
	# _ready recomputed pools and cleared skills, so set them afterwards.
	entity.max_hit_points = 50
	entity.hit_points = 50
	entity.skills[_literacy_skill] = SkillProgression.min_value()
	_board.place(entity, origin)
	_created_entities.append(entity)
	if stunned:
		entity.add_property(_stunned)
	return entity


func _make_item(item_data: ItemData, with_parent: bool) -> Item:
	var item: Item = Item.new()
	item.data = item_data
	_add_polygon(item)
	if with_parent:
		_level.items_node.add_child(item)
	_created_items.append(item)
	return item


func _make_wand(initial_charges: int) -> Wand:
	var wand: Wand = Wand.new()
	wand.data = _wand_data
	wand.charges = initial_charges
	_add_polygon(wand)
	_created_items.append(wand)
	return wand


func _make_book_data() -> BookData:
	var book: BookData = BookData.new()
	book.name = "Book of Healing"
	book.grants = _healing_spell
	return book


func _make_door(origin: Vector2i, locked: bool, break_dc_value: int) -> Door:
	var door: Door = Door.new()
	var wall: Wall = Wall.new()
	wall.name = "Wall"
	door.add_child(wall)
	door.tile_size = 1
	door.break_dc = break_dc_value
	if locked:
		door.lock_data = _lock_data
	_level.add_child(door)
	door.wall.visible = false
	_board.place(door, origin)
	_created_doors.append(door)
	return door


func _equip_manual(entity: Entity, part: AnatomyData, item: Item) -> void:
	var slot_items: Array = entity.equipment.get(part, [])
	slot_items.append(item)
	entity.equipment[part] = slot_items
	item.is_equipped = true
	if not entity.inventory.has(item):
		entity.inventory.append(item)


func _add_polygon(node: Node2D) -> void:
	var polygon: Polygon2D = Polygon2D.new()
	polygon.polygon = PackedVector2Array([
		Vector2(-8, -8), Vector2(8, -8), Vector2(8, 8), Vector2(-8, 8),
	])
	node.add_child(polygon)


func _begin(actor: Entity) -> void:
	_actions.begin_turn(actor)
	_actions.board = _board


func _set_chances(stun_value: float, confusion_value: float) -> void:
	_actions.stun_chance = stun_value
	_actions.confusion_chance = confusion_value


func _expect_stunned(labels_before: Array[String], actor_name: String,
		context: String) -> void:
	_expect(_actions.has_acted(),
			"A stunned %s should spend the action." % context)
	_expect(_actions.last_cost == TurnManager.ACTION_COST,
			"A stunned %s should cost ACTION_COST." % context)
	_expect(_last_label_is(labels_before, "STUNNED"),
			"A stunned %s should label STUNNED." % context)
	_expect(Journal.entries.has("%s is stunned." % actor_name),
			"A stunned %s should journal for a playable actor." % context)


func _last_label_is(labels_before: Array[String], expected: String) -> bool:
	var labels_after: Array[String] = _floating_label_texts(_level)
	return (labels_after.size() == labels_before.size() + 1
			and not labels_after.is_empty()
			and labels_after[labels_after.size() - 1] == expected)


func _expect_rng_untouched(seed_value: int, context: String) -> void:
	var probe: RandomNumberGenerator = RandomNumberGenerator.new()
	probe.seed = seed_value
	_expect(_actions._rng.randf() == probe.randf(),
			"%s should not consume any stun roll." % context.capitalize())


func _expect_rng_after(seed_value: int, context: String) -> void:
	# The counted attempts here roll stun exactly once (randf) and nothing
	# else from _rng; replicate that single roll on a fresh generator.
	var probe: RandomNumberGenerator = RandomNumberGenerator.new()
	probe.seed = seed_value
	probe.randf()
	_expect(_actions._rng.randf() == probe.randf(),
			"%s should roll stun exactly once." % context.capitalize())


func _wall_around(origin: Vector2i, open_dirs: Array[Vector2i]) -> void:
	for dir: Vector2i in Board.NEIGHBOURS:
		if not open_dirs.has(dir):
			_board.set_terrain(origin + dir, _wall_terrain)


func _metas(choices: Array[Dictionary]) -> Array[StringName]:
	var result: Array[StringName] = []
	for choice: Dictionary in choices:
		result.append(choice.get("meta") as StringName)
	return result


func _journal_has(text: String) -> bool:
	for entry: String in Journal.entries:
		if entry.to_lower().contains(text.to_lower()):
			return true
	return false


func _journal_has_attack_on(target_name: String) -> bool:
	for entry: String in Journal.entries:
		if (entry.contains(target_name)
				and (entry.contains(" misses ")
						or entry.contains(" hits ")
						or entry.contains(" critical hit "))):
			return true
	return false


func _floating_label_texts(the_level: Level) -> Array[String]:
	var texts: Array[String] = []
	for child: Node in the_level.get_children():
		if child is FloatingLabel:
			texts.append((child.get_node("%Label") as Label).text)
	return texts


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
