extends Node

## Paralysis (new-features-04 phase 5): a paralyzed entity cannot walk or
## attack — move, bump (hostile, neutral prompt and crate push), attack,
## fire_ranged, fire_natural_ranged, blink, break_object, break_terrain,
## use_stairs, use_teleport_pad and hole escape all refuse for free with a
## PARALYZED label and a journal line (playable only), spending nothing,
## after hard refusals and before the stun roll and confusion. Hand and
## mouth actions still work and spend their turn. CPU brains fall through
## to waiting silently, and free_action blocks acquiring paralysis.
## Expectations derive from the authored properties and items.

var failures: PackedStringArray = []

var _paralysis: PropertyData = null
var _free_action: PropertyData = null
var _stunned: PropertyData = null
var _confusion: PropertyData = null
var _blinking: PropertyData = null
var _literacy_skill: SkillData = null
var _human_race: RaceData = null
var _main_hand: AnatomyData = null
var _healing_spell: SpellData = null
var _sword_data: WeaponData = null
var _dagger_data: WeaponData = null
var _bow_data: WeaponData = null
var _arrow_data: WeaponData = null
var _lock_data: LockData = null
var _class_data: ClassData = null
var _base_abilities: AbilityScores = null
var _potion_data: ConsumableData = null
var _flask_scene: PackedScene = null
var _wand_data: WandData = null
var _cobra_data: EntityData = null
var _spit: NaturalAttackData = null
var _melee_tree: BehaviorTree = null
var _wander_tree: BehaviorTree = null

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
var _created_brains: Array[BrainComponent] = []
var _attack_confirmation_count: int = 0


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_paralysis = load(
			"res://resources/properties/paralysis.tres") as PropertyData
	_free_action = load(
			"res://resources/properties/free_action.tres") as PropertyData
	_stunned = load(
			"res://resources/properties/stunned.tres") as PropertyData
	_confusion = load(
			"res://resources/properties/confusion.tres") as PropertyData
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
	_cobra_data = load(
			"res://resources/entities/snakes/king_cobra.tres") as EntityData
	_spit = load(
			"res://resources/natural_attacks/king_cobra_spit.tres"
			) as NaturalAttackData
	_melee_tree = load(
			"res://ai/brains/melee_chaser.tres") as BehaviorTree
	_wander_tree = load(
			"res://ai/brains/neutral_wanderer.tres") as BehaviorTree
	_expect(_paralysis != null and _free_action != null
			and _stunned != null and _confusion != null
			and _blinking != null and _literacy_skill != null
			and _human_race != null and _main_hand != null
			and _healing_spell != null and _sword_data != null
			and _dagger_data != null and _bow_data != null
			and _arrow_data != null and _lock_data != null
			and _class_data != null and _potion_data != null
			and _flask_scene != null and _wand_data != null
			and _cobra_data != null and _spit != null
			and _melee_tree != null and _wander_tree != null,
			"Paralysis test content should load.")
	if not (_paralysis and _free_action and _stunned and _confusion
			and _blinking and _literacy_skill and _human_race
			and _main_hand and _healing_spell and _sword_data
			and _dagger_data and _bow_data and _arrow_data
			and _lock_data and _class_data and _potion_data
			and _flask_scene and _wand_data and _cobra_data
			and _spit and _melee_tree and _wander_tree):
		_report_and_finish()
		return
	_base_abilities = AbilityScores.new()
	for code: StringName in AbilityScores.CODES:
		_base_abilities.set_score(code, 10)
	_expect(_paralysis.id == &"paralysis",
			"The authored paralysis should carry the paralysis id.")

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
	_actions.stun_chance = 0.0
	_actions.confusion_chance = 0.0

	_observer = _make_actor("Observer", Vector2i(50, 50), true, false)
	_universe.party = [_observer]
	_universe.current_player_entity = _observer

	_test_move_and_bump()
	_test_attack()
	_test_fire_ranged()
	_test_fire_natural_ranged()
	_test_blink_break_and_hole()
	_test_use_stairs()
	_test_use_teleport_pad()
	_test_allowed_actions()
	_test_gate_order()
	_test_held_move()
	await _test_cpu_brain()
	_test_free_action()

	Journal.speaker = null
	if is_instance_valid(_universe):
		_universe.free()
	if is_instance_valid(_turn_manager):
		_turn_manager.free()
	for node: Node in _created_nodes:
		if is_instance_valid(node):
			node.free()
	for brain: BrainComponent in _created_brains:
		if is_instance_valid(brain):
			brain.free()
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
		print("Paralysis tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _on_attack_confirmation(_attacker: Entity, _target: Entity) -> void:
	_attack_confirmation_count += 1


func _test_move_and_bump() -> void:
	var actor: Entity = _make_actor("Aria", Vector2i(0, 0), true, true)
	_expect(actor.is_paralyzed(),
			"The paralyzed fixture should report is_paralyzed().")
	_begin(actor)
	Journal.clear()
	var labels_before: Array[String] = _floating_label_texts(_level)
	_expect(not _actions.move(actor, Vector2i.RIGHT),
			"A paralyzed move should refuse as no action performed.")
	_expect(_board.get_origin(actor) == Vector2i(0, 0),
			"A paralyzed move should not move the actor.")
	_expect_paralyzed(labels_before, "Aria", "move")
	_expect(not _actions.end_turn(),
			"A paralyzed move should spend no energy (end_turn is false).")
	# Removing the property restores movement in the same fixture.
	actor.remove_property(_paralysis)
	_begin(actor)
	_expect(_actions.move(actor, Vector2i.RIGHT)
			and _board.get_origin(actor) == Vector2i(1, 0),
			"Without paralysis the move should step right.")
	actor.add_property(_paralysis)

	_begin(actor)
	Journal.clear()
	labels_before = _floating_label_texts(_level)
	_expect(not _actions.bump(actor, Vector2i.LEFT),
			"A paralyzed bump should refuse as no action performed.")
	_expect(_board.get_origin(actor) == Vector2i(1, 0),
			"A paralyzed bump should not move the actor.")
	_expect_paralyzed(labels_before, "Aria", "bump")

	# Bumping a visible hostile must not attack.
	var foe: Entity = _make_actor("Goblin", Vector2i(2, 0), false, false)
	foe.team = Helper.EntityTeam.FOE
	_begin(actor)
	Journal.clear()
	labels_before = _floating_label_texts(_level)
	_expect(not _actions.bump(actor, Vector2i.RIGHT),
			"A paralyzed bump into a hostile should refuse for free.")
	_expect(foe.hit_points == 50
			and not _journal_has_attack_on("Goblin"),
			"A paralyzed bump into a hostile should not attack.")
	_expect_paralyzed(labels_before, "Aria", "bump attack")

	# Bumping a neutral must not open the attack confirmation prompt.
	var neutral: Entity = _make_actor("Villager", Vector2i(1, 20),
			false, false)
	neutral.team = Helper.EntityTeam.FRIEND
	var neutral_brain: BrainComponent = BrainComponent.new()
	neutral.brain = neutral_brain
	_created_nodes.append(neutral_brain)
	var pusher: Entity = _make_actor("Bryn", Vector2i(0, 20), true, true)
	_begin(pusher)
	Journal.clear()
	labels_before = _floating_label_texts(_level)
	var confirmations_before: int = _attack_confirmation_count
	_expect(not _actions.bump(pusher, Vector2i.RIGHT),
			"A paralyzed bump into a neutral should refuse for free.")
	_expect(_attack_confirmation_count == confirmations_before
			and not _actions.has_acted(),
			"A paralyzed bump should open no attack confirmation prompt.")
	_expect_paralyzed(labels_before, "Bryn", "bump prompt")

	# Pushing a crate is body movement and is refused too.
	var crate: Crate = Crate.new()
	crate.pushable = true
	crate.walkable = false
	_level.add_child(crate)
	_board.place(crate, Vector2i(1, 40))
	_created_nodes.append(crate)
	var crate_actor: Entity = _make_actor("Cara", Vector2i(0, 40),
			true, true)
	_begin(crate_actor)
	Journal.clear()
	labels_before = _floating_label_texts(_level)
	_expect(not _actions.bump(crate_actor, Vector2i.RIGHT),
			"A paralyzed crate push should refuse for free.")
	_expect(_board.get_origin(crate) == Vector2i(1, 40)
			and _board.get_origin(crate_actor) == Vector2i(0, 40),
			"A paralyzed push should move neither crate nor actor.")
	_expect_paralyzed(labels_before, "Cara", "crate push")


func _test_attack() -> void:
	var actor: Entity = _make_actor("Aria", Vector2i(0, 60), true, true)
	var foe: Entity = _make_actor("Goblin", Vector2i(1, 60), false, false)
	foe.team = Helper.EntityTeam.FOE
	_begin(actor)
	Journal.clear()
	var labels_before: Array[String] = _floating_label_texts(_level)
	_expect(not _actions.attack(actor, foe),
			"A paralyzed attack should refuse as no action performed.")
	_expect(foe.hit_points == 50
			and not _journal_has_attack_on("Goblin"),
			"A paralyzed attack should not damage the target.")
	_expect_paralyzed(labels_before, "Aria", "attack")
	actor.remove_property(_paralysis)
	_begin(actor)
	Journal.clear()
	Dice.seed_rng(1234)
	_expect(_actions.attack(actor, foe)
			and _journal_has_attack_on("Goblin"),
			"Without paralysis the attack should happen.")


func _test_fire_ranged() -> void:
	var actor: Entity = _make_actor("Aria", Vector2i(0, 80), true, true)
	var bow: Item = _make_item(_bow_data, false)
	var arrow: Item = _make_item(_arrow_data, false)
	actor.inventory = [bow, arrow]
	_expect(actor.equip(bow) == Entity.EquipResult.EQUIPPED,
			"The bow fixture should equip.")
	_expect(actor.equip(arrow) == Entity.EquipResult.EQUIPPED,
			"The arrow fixture should equip.")
	_expect(Ranged.can_use(actor),
			"The fixture should have a usable ranged loadout.")
	_begin(actor)
	Journal.clear()
	var labels_before: Array[String] = _floating_label_texts(_level)
	_expect(not _actions.fire_ranged(actor, Vector2i.RIGHT),
			"A paralyzed shot should refuse as no action performed.")
	_expect(arrow.is_equipped and actor.inventory.has(arrow),
			"A paralyzed shot should keep the projectile equipped.")
	_expect(not _journal_has("fired"),
			"A paralyzed shot should not journal a shot.")
	_expect_paralyzed(labels_before, "Aria", "fire_ranged")
	actor.remove_property(_paralysis)
	_begin(actor)
	Journal.clear()
	_expect(_actions.fire_ranged(actor, Vector2i.RIGHT),
			"Without paralysis the shot should fire.")
	_expect(not arrow.is_equipped and _journal_has("fired")
			and _board.get_origin(arrow).x > 0,
			"Without paralysis the projectile should fly right and land.")


func _test_fire_natural_ranged() -> void:
	var actor: Entity = _make_actor_with_data(
			"Cobra", _cobra_data, Vector2i(0, 100), true, true)
	var target: Entity = _make_actor("Hero", Vector2i(3, 100),
			false, false)
	_begin(actor)
	Journal.clear()
	var labels_before: Array[String] = _floating_label_texts(_level)
	_expect(not _actions.fire_natural_ranged(actor, Vector2i.RIGHT, _spit),
			"A paralyzed natural shot should refuse for free.")
	_expect(target.hit_points == 50
			and not _journal_has_attack_on("Hero"),
			"A paralyzed natural shot should not hit the target.")
	_expect_paralyzed(labels_before, "Cobra", "fire_natural_ranged")
	actor.remove_property(_paralysis)
	_begin(actor)
	Journal.clear()
	_expect(_actions.fire_natural_ranged(actor, Vector2i.RIGHT, _spit),
			"Without paralysis the natural shot should fire.")
	_actions.flush_pending_impacts()
	_expect(_actions.has_acted(),
			"A fired natural shot should spend the action.")


func _test_blink_break_and_hole() -> void:
	var blink_actor: Entity = _make_actor("Aria", Vector2i(0, 120),
			true, true)
	blink_actor.add_property(_blinking)
	var blink_door: Door = _make_door(Vector2i(1, 120), false, 0)
	_begin(blink_actor)
	Journal.clear()
	var labels_before: Array[String] = _floating_label_texts(_level)
	_expect(not _actions.blink(blink_actor, blink_door),
			"A paralyzed blink should refuse for free.")
	_expect(_board.get_origin(blink_actor) == Vector2i(0, 120),
			"A paralyzed blink should not cross the door.")
	_expect_paralyzed(labels_before, "Aria", "blink")
	blink_actor.remove_property(_paralysis)
	_begin(blink_actor)
	_expect(_actions.blink(blink_actor, blink_door)
			and _board.get_origin(blink_actor) == Vector2i(2, 120),
			"Without paralysis the blink should cross the door.")

	var break_actor: Entity = _make_actor("Bryn", Vector2i(0, 140),
			true, true)
	var break_door: Door = _make_door(Vector2i(1, 140), false, 1)
	_begin(break_actor)
	Journal.clear()
	labels_before = _floating_label_texts(_level)
	_expect(not _actions.break_object(break_actor, break_door),
			"A paralyzed break should refuse for free.")
	_expect(not break_door.is_broken(),
			"A paralyzed break should leave the door intact.")
	_expect_paralyzed(labels_before, "Bryn", "break_object")

	var terrain_actor: Entity = _make_actor("Cara", Vector2i(0, 160),
			true, true)
	var rock: TerrainData = TerrainData.new()
	rock.name = "Rock"
	rock.walkable = false
	rock.breakable = true
	rock.break_dc = 50
	_board.set_terrain(Vector2i(1, 160), rock)
	_begin(terrain_actor)
	Journal.clear()
	labels_before = _floating_label_texts(_level)
	_expect(not _actions.break_terrain(terrain_actor, Vector2i(1, 160)),
			"A paralyzed terrain break should refuse for free.")
	_expect(_board.get_terrain_damage(Vector2i(1, 160)) == 0
			and _board.get_terrain(Vector2i(1, 160)) == rock,
			"A paralyzed terrain break should deal no damage.")
	_expect_paralyzed(labels_before, "Cara", "break_terrain")

	# Hole escape is body movement: the PARALYZED refusal lands before any
	# climb-out roll, so no STUCK label and the hole keeps its captive.
	var trapped_actor: Entity = _make_actor("Dara", Vector2i(0, 180),
			true, true)
	var hole: Hole = Hole.new()
	hole.escape_dc = -10
	_level.add_child(hole)
	_board.place(hole, Vector2i(0, 180))
	_created_nodes.append(hole)
	trapped_actor.trapped_in = hole
	_begin(trapped_actor)
	Journal.clear()
	labels_before = _floating_label_texts(_level)
	_expect(not _actions.move(trapped_actor, Vector2i.LEFT),
			"A paralyzed trapped move should refuse for free.")
	_expect(trapped_actor.trapped_in == hole
			and _board.get_origin(trapped_actor) == Vector2i(0, 180),
			"A paralyzed trapped entity should stay in the hole.")
	_expect_paralyzed(labels_before, "Dara", "hole escape")
	_expect(not _floating_label_texts(_level).has("STUCK"),
			"A paralyzed escape attempt should never roll or label STUCK.")


func _test_use_stairs() -> void:
	_actions.universe = _universe
	var blocked_actor: Entity = _make_actor("Aria", Vector2i(0, 200),
			true, true)
	var blocked_pair: Array = _make_stair_pair(&"paralysis_blocked_level",
			Vector2i(0, 200))
	var blocked_stairs: Stairs = blocked_pair[0] as Stairs
	_begin(blocked_actor)
	Journal.clear()
	var labels_before: Array[String] = _floating_label_texts(_level)
	_expect(not _actions.use_stairs(blocked_actor, blocked_stairs),
			"A paralyzed stair use should refuse for free.")
	_expect(Level.of(blocked_actor) == _level
			and _board.get_origin(blocked_actor) == Vector2i(0, 200),
			"A paralyzed stair use should leave the actor in place.")
	_expect_paralyzed(labels_before, "Aria", "use_stairs")

	var free_actor: Entity = _make_actor("Bryn", Vector2i(0, 220),
			true, false)
	var free_pair: Array = _make_stair_pair(&"paralysis_free_level",
			Vector2i(0, 220))
	var free_stairs: Stairs = free_pair[0] as Stairs
	var free_target: Level = free_pair[1] as Level
	_begin(free_actor)
	_expect(_actions.use_stairs(free_actor, free_stairs)
			and Level.of(free_actor) == free_target,
			"Without paralysis the stair use should transfer the actor.")
	_actions.universe = null


func _test_use_teleport_pad() -> void:
	var blocked_actor: Entity = _make_actor("Aria", Vector2i(0, 240),
			true, true)
	var blocked_pad: TeleportPad = _make_pad_pair(Vector2i(0, 240),
			Vector2i(5, 240))
	_begin(blocked_actor)
	Journal.clear()
	var labels_before: Array[String] = _floating_label_texts(_level)
	_expect(not _actions.use_teleport_pad(blocked_actor, blocked_pad),
			"A paralyzed pad use should refuse for free.")
	_expect(_board.get_origin(blocked_actor) == Vector2i(0, 240),
			"A paralyzed pad use should leave the actor in place.")
	_expect_paralyzed(labels_before, "Aria", "use_teleport_pad")

	var free_actor: Entity = _make_actor("Bryn", Vector2i(0, 260),
			true, false)
	var free_pad: TeleportPad = _make_pad_pair(Vector2i(0, 260),
			Vector2i(5, 260))
	_begin(free_actor)
	_expect(_actions.use_teleport_pad(free_actor, free_pad)
			and _board.get_origin(free_actor) == Vector2i(5, 260),
			"Without paralysis the pad use should teleport the actor.")


func _test_allowed_actions() -> void:
	# Wait always spends the turn, with no PARALYZED refusal.
	var waiter: Entity = _make_actor("Aria", Vector2i(0, 280), true, true)
	_begin(waiter)
	Journal.clear()
	var labels_before: Array[String] = _floating_label_texts(_level)
	_expect(_actions.wait(waiter) and _actions.has_acted(),
			"A paralyzed wait should spend the turn.")
	_expect(_floating_label_texts(_level).size() == labels_before.size()
			and not Journal.entries.has("Aria is paralyzed."),
			"Wait should never refuse as paralyzed.")

	# Casting stays allowed and spends mana and the turn.
	var caster: Entity = _make_actor("Bryn", Vector2i(0, 300), true, true)
	caster.hit_points = 10
	caster.known_spells = [_healing_spell]
	caster.max_mana_points = 200
	caster.mana_points = 20
	_begin(caster)
	Journal.clear()
	_expect(_actions.cast_spell(caster, _healing_spell, Vector2i.ZERO)
			and _actions.has_acted(),
			"A paralyzed cast should succeed and spend the turn.")
	_expect(caster.mana_points == 20 - _healing_spell.mana_cost
			and caster.hit_points > 10,
			"A paralyzed cast should spend mana and heal.")

	# Zapping a wand stays allowed.
	var zapper: Entity = _make_actor("Cara", Vector2i(0, 320), true, true)
	zapper.hit_points = 10
	var wand: Wand = _make_wand(4)
	_equip_manual(zapper, _main_hand, wand)
	_begin(zapper)
	Journal.clear()
	_expect(_actions.zap_wand(zapper, wand, Vector2i.ZERO)
			and _actions.has_acted(),
			"A paralyzed zap should succeed and spend the turn.")
	_expect(wand.get_charges() == 3 and zapper.hit_points > 10,
			"A paralyzed zap should spend a charge and heal.")

	# Reading a book stays allowed.
	var reader: Entity = _make_actor("Dara", Vector2i(0, 340), true, true)
	var book: Item = _make_item(_make_book_data(), false)
	reader.inventory = [book]
	_begin(reader)
	Journal.clear()
	_expect(_actions.read(reader, book) and _actions.has_acted(),
			"A paralyzed read should succeed and spend the turn.")
	_expect(reader.known_spells.has(_healing_spell)
			and not reader.inventory.has(book),
			"A paralyzed read should learn and consume the book.")

	# Drinking stays allowed.
	var drinker: Entity = _make_actor("Elin", Vector2i(0, 360), true, true)
	var flask: GlassFlask = _flask_scene.instantiate() as GlassFlask
	flask.data = _potion_data
	_level.items_node.add_child(flask)
	_created_items.append(flask)
	drinker.inventory = [flask]
	_expect(flask.liquid_amount == 100,
			"The flask fixture should start full.")
	_begin(drinker)
	Journal.clear()
	_expect(_actions.drink(drinker, flask) and _actions.has_acted(),
			"A paralyzed drink should succeed and spend the turn.")
	_expect(flask.liquid_amount == 0
			and drinker.has_property_id(&"quickness"),
			"A paralyzed drink should empty the flask and apply.")

	# Taking, equipping, dropping and throwing stay allowed.
	var taker: Entity = _make_actor("Farah", Vector2i(0, 380), true, true)
	var taken: Item = _make_item(_dagger_data, true)
	_board.place(taken, Vector2i(0, 380))
	_begin(taker)
	Journal.clear()
	_expect(_actions.take(taker, taken) and _actions.has_acted(),
			"A paralyzed take should succeed and spend the turn.")
	_expect(taker.inventory.has(taken),
			"A paralyzed take should carry the item.")

	var equipper: Entity = _make_actor("Gwen", Vector2i(0, 400),
			true, true)
	var sword: Item = _make_item(_sword_data, false)
	equipper.inventory = [sword]
	_begin(equipper)
	Journal.clear()
	_expect(_actions.equip(equipper, sword) == Entity.EquipResult.EQUIPPED
			and _actions.has_acted(),
			"A paralyzed equip should succeed and spend the turn.")
	_expect(sword.is_equipped,
			"A paralyzed equip should equip the item.")

	var dropper: Entity = _make_actor("Hana", Vector2i(0, 420), true, true)
	var dropped_item: Item = _make_item(_dagger_data, false)
	dropper.inventory = [dropped_item]
	_begin(dropper)
	Journal.clear()
	_expect(_actions.drop(dropper, dropped_item) and _actions.has_acted(),
			"A paralyzed drop should succeed and spend the turn.")
	_expect(not dropper.inventory.has(dropped_item)
			and _board.get_origin(dropped_item) == Vector2i(0, 420),
			"A paralyzed drop should land on the actor's tile.")

	var thrower: Entity = _make_actor("Iris", Vector2i(0, 440), true, true)
	var thrown: Item = _make_item(_dagger_data, false)
	thrower.inventory = [thrown]
	_begin(thrower)
	Journal.clear()
	_expect(_actions.throw_item(thrower, thrown, Vector2i(3, 440))
			and _actions.has_acted(),
			"A paralyzed throw should succeed and spend the turn.")
	_expect(_board.get_origin(thrown) == Vector2i(3, 440)
			and Journal.entries.has("Iris threw the Dagger."),
			"A paralyzed throw should land on the target tile.")


func _test_gate_order() -> void:
	# Paralysis wins over the stun roll: no roll is consumed, no STUNNED.
	var actor: Entity = _make_actor("Aria", Vector2i(0, 460), true, true)
	actor.add_property(_stunned)
	_actions.stun_chance = 1.0
	_actions._rng.seed = 777
	_begin(actor)
	Journal.clear()
	var labels_before: Array[String] = _floating_label_texts(_level)
	_expect(not _actions.move(actor, Vector2i.RIGHT),
			"A paralyzed and stunned move should refuse for free.")
	_expect_paralyzed(labels_before, "Aria", "paralyzed stunned move")
	_expect(not Journal.entries.has("Aria is stunned."),
			"Paralysis should win over the stun roll.")
	var probe: RandomNumberGenerator = RandomNumberGenerator.new()
	probe.seed = 777
	_expect(_actions._rng.randf() == probe.randf(),
			"A paralyzed move should not consume the stun roll.")
	_actions.stun_chance = 0.0

	# Paralysis wins over confusion: no redirect, no CONFUSED label.
	var confused_actor: Entity = _make_actor("Bryn", Vector2i(0, 480),
			true, true)
	confused_actor.add_property(_confusion)
	_wall_around(Vector2i(0, 480), [Vector2i.LEFT])
	_actions.confusion_chance = 1.0
	_begin(confused_actor)
	Journal.clear()
	labels_before = _floating_label_texts(_level)
	_expect(not _actions.bump(confused_actor, Vector2i.RIGHT),
			"A paralyzed confused bump should refuse for free.")
	_expect(_board.get_origin(confused_actor) == Vector2i(0, 480),
			"A paralyzed bump should never take a confused redirect.")
	_expect(_last_label_is(labels_before, "PARALYZED")
			and not Journal.entries.has("Bryn stumbles."),
			"Paralysis should win over the confusion redirect.")
	_actions.confusion_chance = 0.0

	# Hard refusals come first: an out-of-reach attack and a zero-direction
	# move refuse silently, with no PARALYZED label.
	var unreachable: Entity = _make_actor("Cara", Vector2i(0, 500),
			true, true)
	var far_foe: Entity = _make_actor("Goblin", Vector2i(5, 500),
			false, false)
	_begin(unreachable)
	Journal.clear()
	labels_before = _floating_label_texts(_level)
	_expect(not _actions.attack(unreachable, far_foe)
			and not _actions.has_acted(),
			"An out-of-reach paralyzed attack should refuse for free.")
	_expect(_floating_label_texts(_level).size() == labels_before.size()
			and not Journal.entries.has("Cara is paralyzed."),
			"The reach hard refusal should precede the paralysis gate.")
	_expect(not _actions.move(unreachable, Vector2i.ZERO)
			and _floating_label_texts(_level).size() == labels_before.size(),
			"A zero-direction paralyzed move should refuse with no label.")


func _test_held_move() -> void:
	var actor: Entity = _make_actor("Aria", Vector2i(0, 520), true, true)
	_universe.held_move.start(&"right", actor)
	_expect(_universe.held_move.active,
			"The held-move fixture should start active.")
	_universe._path_move_active = true
	_universe._path_move_actor = actor
	_actions.universe = _universe
	_begin(actor)
	Journal.clear()
	_expect(not _actions.bump(actor, Vector2i.RIGHT),
			"A paralyzed held bump should refuse for free.")
	_expect(not _universe.held_move.active
			and not _universe._path_move_active
			and _actions.last_move_redirected
			and not _actions.has_acted(),
			"Paralysis should cancel held-key/click-to-move on refusal.")
	_actions.universe = null
	_universe._path_move_actor = null


func _test_cpu_brain() -> void:
	# A paralyzed CPU cobra lined up on a distant target: its ranged,
	# step and wander tasks all fall through silently — the brain turn
	# spends nothing, shows no label and touches nobody. The turn
	# manager's wait fallback (as in _run_cpu) then spends the action.
	var cobra: Entity = _make_brain_actor(
			"Cobra", _cobra_data, Vector2i(0, 600), _melee_tree, true)
	cobra.team = Helper.EntityTeam.FOE
	cobra.fov = 10
	var hero: Entity = _make_actor("Hero", Vector2i(6, 600), true, false)
	hero.team = Helper.EntityTeam.FRIEND
	var brain: BrainComponent = cobra.brain as BrainComponent
	brain.configure(_actions, _turn_manager.perception)
	for _frame: int in 3:
		await get_tree().process_frame
	_universe.party = [hero]
	_universe.current_player_entity = hero
	_begin(cobra)
	Journal.clear()
	var labels_before: Array[String] = _floating_label_texts(_level)
	brain.take_turn()
	await get_tree().process_frame
	_expect(_board.get_origin(cobra) == Vector2i(0, 600),
			"A paralyzed CPU cobra should not spit or step.")
	_expect(hero.hit_points == 50
			and not _journal_has_attack_on("Hero"),
			"A paralyzed CPU cobra should not attack the hero.")
	_expect(_actions.has_acted(),
			"A paralyzed CPU brain should fall through to its wait branch "
			+ "and spend silently.")
	_expect(_floating_label_texts(_level).size() == labels_before.size(),
			"A paralyzed CPU brain should show no PARALYZED labels.")
	_expect(not Journal.entries.has("Cobra is paralyzed."),
			"A paralyzed CPU entity should write no journal line.")
	_universe.party = [_observer]
	_universe.current_player_entity = _observer

	# Wander branch: a paralyzed idle creature stays put, silently.
	var wanderer: Entity = _make_brain_actor(
			"Deer", _cobra_data, Vector2i(0, 640), _wander_tree, true)
	var wander_brain: BrainComponent = wanderer.brain as BrainComponent
	wander_brain.configure(_actions, _turn_manager.perception)
	for _frame: int in 3:
		await get_tree().process_frame
	_begin(wanderer)
	Journal.clear()
	labels_before = _floating_label_texts(_level)
	wander_brain.take_turn()
	await get_tree().process_frame
	_expect(_board.get_origin(wanderer) == Vector2i(0, 640)
			and not _actions.has_acted(),
			"A paralyzed CPU wanderer should neither move nor spend.")
	_expect(_floating_label_texts(_level).size() == labels_before.size(),
			"A paralyzed CPU wanderer should show no labels.")


func _test_free_action() -> void:
	var immune_ids: Array[StringName] = []
	for immunity: PropertyData in _free_action.immunities:
		if immunity:
			immune_ids.append(immunity.id)
	_expect(_paralysis.id == &"paralysis"
			and immune_ids.has(_paralysis.id),
			"The authored free_action should immunise paralysis.")

	var actor: Entity = _make_actor("Aria", Vector2i(0, 700), true, false)
	actor.add_property(_free_action)
	var transient: TransientEffectData = TransientEffectData.new()
	transient.properties = [_paralysis]
	transient.min_turns = 2
	transient.max_turns = 2
	_expect(not actor.apply_transient_effects([transient], true),
			"Transient paralysis should not apply to a free_action entity "
			+ "when its roll passes.")
	_expect(not actor.is_paralyzed(),
			"A free_action entity should never acquire paralysis.")
	_expect(actor.active_transient_effects.is_empty(),
			"A blocked paralysis transient should leave no active effect.")
	# Innate-style acquisition is suppressed the same way.
	actor.add_property(_paralysis)
	_expect(not actor.is_paralyzed(),
			"Added paralysis should stay suppressed under free_action.")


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
	target_level.name = "ParalysisTarget"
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


func _make_book_data() -> BookData:
	var book: BookData = BookData.new()
	book.name = "Book of Healing"
	book.grants = _healing_spell
	return book


func _make_actor(entity_name: String, origin: Vector2i, playable: bool,
		paralyzed: bool) -> Entity:
	return _make_actor_with_data(
			entity_name, _human_entity_data(), origin, playable, paralyzed)


func _make_actor_with_data(entity_name: String, entity_data: EntityData,
		origin: Vector2i, playable: bool,
		paralyzed: bool) -> Entity:
	var entity: Entity = Entity.new()
	entity.data = entity_data
	entity.entity_class = _class_data
	entity.display_name = entity_name
	entity.is_playable = playable
	entity.walkable = false
	_add_polygon(entity)
	_level.entities_node.add_child(entity)
	entity.max_hit_points = 50
	entity.hit_points = 50
	entity.skills[_literacy_skill] = SkillProgression.min_value()
	_board.place(entity, origin)
	_created_entities.append(entity)
	if paralyzed:
		entity.add_property(_paralysis)
	return entity


func _make_brain_actor(entity_name: String, entity_data: EntityData,
		origin: Vector2i, tree: BehaviorTree, paralyzed: bool) -> Entity:
	var entity: Entity = Entity.new()
	entity.data = entity_data
	entity.display_name = entity_name
	entity.walkable = false
	var brain: BrainComponent = BrainComponent.new()
	brain.behavior_tree = tree
	entity.add_child(brain)
	_created_brains.append(brain)
	_level.entities_node.add_child(entity)
	_board.place(entity, origin)
	entity.max_hit_points = 50
	entity.hit_points = 50
	if paralyzed:
		entity.add_property(_paralysis)
	return entity


func _human_entity_data() -> EntityData:
	var entity_data: EntityData = EntityData.new()
	entity_data.race = _human_race
	entity_data.base_abilities = _base_abilities
	return entity_data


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


func _expect_paralyzed(labels_before: Array[String], actor_name: String,
		context: String) -> void:
	_expect(not _actions.has_acted(),
			"A paralyzed %s should spend no action." % context)
	_expect(_last_label_is(labels_before, "PARALYZED"),
			"A paralyzed %s should label PARALYZED." % context)
	_expect(Journal.entries.has("%s is paralyzed." % actor_name),
			"A paralyzed %s should journal for a playable actor." % context)


func _last_label_is(labels_before: Array[String], expected: String) -> bool:
	var labels_after: Array[String] = _floating_label_texts(_level)
	return (labels_after.size() == labels_before.size() + 1
			and not labels_after.is_empty()
			and labels_after[labels_after.size() - 1] == expected)


func _wall_around(origin: Vector2i, open_dirs: Array[Vector2i]) -> void:
	for dir: Vector2i in Board.NEIGHBOURS:
		if not open_dirs.has(dir):
			_board.set_terrain(origin + dir, _wall_terrain)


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
