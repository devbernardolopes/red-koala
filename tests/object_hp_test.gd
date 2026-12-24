extends Node

## Breakable objects take typed damage (phase 6a): doors, chests, crates,
## boulders and the sign carry HP scaled by material modifiers like terrain
## structures, damaged by every source (melee bump/reach, ranged, natural
## ranged, thrown, magic, terrain fire effects) in front of any terrain
## behind them. Melee prompts only while intact (doors keep their choice
## panel), pushable objects still push on bump, chests stay as broken
## debris spilling drops, and traps detonate with the destroying source.
## Expectations derive from the authored scenes/materials and the synthetic
## weapon fields authored here.

class ObjectHpTestUniverse:
	extends Universe

	func _ready() -> void:
		# The test wires every member by hand (see structure_projectile test).
		pass

	func _world_tile_at_cursor() -> Vector2i:
		return Vector2i.ZERO


class ObjectHpTestTurnManager:
	extends TurnManager

	var test_board: Board = null
	var spent_actions: int = 0

	func on_player_action() -> void:
		if state == State.PLAYER and actions and actions.has_acted():
			spent_actions += 1
		actions.begin_turn(current_actor)
		actions.board = test_board


var failures: PackedStringArray = []
var _universe: ObjectHpTestUniverse = null
var _board: Board = null
var _hud: Hud = null
var _turn_manager: ObjectHpTestTurnManager = null
var _actions: EntityActions = null
var _items_node: Node2D = null
var _decals_node: Node2D = null
var _floor_data: TerrainData = null
var _brick_data: TerrainData = null
var _wood: MaterialData = null
var _clay: MaterialData = null
var _main_hand: AnatomyData = null
var _quiver: AnatomyData = null
var _melee_actor: Entity = null
var _ranged_actor: Entity = null
var _natural_actor: Entity = null
var _throw_actor: Entity = null
var _magic_actor: Entity = null
var _wand: Wand = null
var _synth_sword_data: WeaponData = null
var _synth_spear_data: WeaponData = null
var _synth_dagger_data: WeaponData = null
var _clay_brick_scene: PackedScene = null
var _break_prompts: int = 0
var _choice_prompts: int = 0
var _lock_prompts: int = 0


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	await _test_object_hp()
	if failures.is_empty():
		print("Object HP tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _load_terrain(filename: String) -> TerrainData:
	return load("res://resources/terrain/" + filename) as TerrainData


func _test_object_hp() -> void:
	var hud_scene: PackedScene = load("res://scenes/hud/hud.tscn") as PackedScene
	_main_hand = load(
			"res://resources/bodyparts/shared/main_hand.tres") as AnatomyData
	_quiver = load(
			"res://resources/bodyparts/shared/quiver.tres") as AnatomyData
	_floor_data = _load_terrain("dungeon_floor.tres")
	_brick_data = _load_terrain("brick_wall.tres")
	_wood = load("res://resources/materials/wood.tres") as MaterialData
	_clay = load("res://resources/materials/clay.tres") as MaterialData
	var slash_data: DamageData = load(
			"res://resources/damages/slash.tres") as DamageData
	var pierce_data: DamageData = load(
			"res://resources/damages/pierce.tres") as DamageData
	var bludgeon_data: DamageData = load(
			"res://resources/damages/bludgeon.tres") as DamageData
	var fire_resistance: ResistanceData = load(
			"res://resources/resistances/fire.tres") as ResistanceData
	var clay_brick_scene: PackedScene = load(
			"res://scenes/items/weapons/clay_brick.tscn") as PackedScene
	_clay_brick_scene = clay_brick_scene
	var fire_scene: PackedScene = load(
			"res://scenes/projectiles/fire_projectile.tscn") as PackedScene
	_expect(hud_scene != null and _main_hand != null and _quiver != null
			and _floor_data != null and _brick_data != null
			and _wood != null and _clay != null and slash_data != null
			and pierce_data != null and bludgeon_data != null
			and fire_resistance != null and clay_brick_scene != null
			and fire_scene != null,
			"Object HP test content should load.")
	if not (hud_scene and _main_hand and _quiver and _floor_data
			and _brick_data and _wood and _clay and slash_data
			and pierce_data and bludgeon_data and fire_resistance
			and clay_brick_scene and fire_scene):
		return
	_expect(int(_wood.damage_modifiers.get(&"slash", 0)) < 0
			and int(_wood.damage_modifiers.get(&"fire", 0)) < 0
			and int(_wood.damage_modifiers.get(&"bludgeon", 0)) > 0
			and int(_clay.damage_modifiers.get(&"fire", 0)) >= 100,
			"Precondition: authored wood/clay modifiers should match the "
			+ "test's expectations.")

	_test_authored_scenes()

	# Synthetic weapons with fixed rolls: sword slash raw 2, dagger slash
	# raw 2, spear slash raw 2 with reach 2, bow/arrow pierce raw 2,
	# natural slash raw 3, wand slash raw 3. Actor abilities are all 10,
	# so ability/skill modifiers are 0 everywhere (exact damage).
	_synth_sword_data = _synth_weapon(slash_data, 1, 1, 1)
	_synth_spear_data = _synth_weapon(slash_data, 1, 1, 1)
	_synth_spear_data.reach = 2
	_synth_dagger_data = _synth_weapon(slash_data, 1, 1, 1)
	_synth_dagger_data.requires_weapon = false
	var synth_arrow_data: WeaponData = _synth_weapon(pierce_data, 1, 1, 1)
	synth_arrow_data.ranged = true
	synth_arrow_data.requires_weapon = true
	var synth_bow_data: WeaponData = _synth_weapon(pierce_data, 1, 1, 0)
	synth_bow_data.ranged = true
	synth_bow_data.projectiles = [synth_arrow_data] as Array[WeaponData]
	var natural_attack: NaturalAttackData = NaturalAttackData.new()
	natural_attack.damage_dice = 1
	natural_attack.damage_sides = 1
	natural_attack.damage_bonus = 2
	natural_attack.damage_type = slash_data
	natural_attack.ranged = true
	natural_attack.min_range = 8
	natural_attack.max_range = 8

	_melee_actor = _make_actor("Swordsman", [_main_hand], Vector2i(0, 0))
	_equip(_melee_actor, _main_hand, _make_item(_synth_sword_data))
	_ranged_actor = _make_actor("Archer", [_main_hand, _quiver], Vector2i(0, 8))
	var bow_item: Item = _make_item(synth_bow_data)
	var arrows: Item = _make_item(synth_arrow_data)
	arrows.quantity = 30
	_ranged_actor.inventory = [arrows]
	_equip(_ranged_actor, _main_hand, bow_item)
	_equip(_ranged_actor, _quiver, arrows)
	_natural_actor = _make_actor(
			"Spitter", [_main_hand], Vector2i(0, 12), natural_attack)
	var throw_part: AnatomyData = AnatomyData.new()
	throw_part.id = &"test_throw_part"
	throw_part.can_throw_items = true
	_throw_actor = _make_actor("Thrower", [_main_hand, throw_part],
			Vector2i(0, 14))
	_magic_actor = _make_actor("Caster", [_main_hand], Vector2i(0, 16))
	var effect: MysticEffectData = MysticEffectData.new()
	effect.kind = MagicEffectData.Kind.DAMAGE
	effect.target_kind = Helper.SpellTarget.DIRECTION
	effect.dice = 1
	effect.sides = 1
	effect.bonus = 2
	effect.damage_type = slash_data
	effect.min_range = 8
	effect.max_range = 8
	var wand_data: WandData = WandData.new()
	wand_data.name = "Test Wand"
	wand_data.max_charges = 99
	wand_data.effects = [effect] as Array[MysticEffectData]
	wand_data.projectile_scene = fire_scene
	_wand = Wand.new()
	_wand.data = wand_data
	_wand.charges = 99
	_equip(_magic_actor, _main_hand, _wand)

	_universe = ObjectHpTestUniverse.new()
	_hud = hud_scene.instantiate() as Hud
	_hud.name = "Hud"
	_universe.add_child(_hud)
	var canvas_modulate: CanvasModulate = CanvasModulate.new()
	canvas_modulate.name = "CanvasModulate"
	_universe.add_child(canvas_modulate)
	var filters: CanvasLayer = CanvasLayer.new()
	filters.name = "Filters"
	_universe.add_child(filters)
	_turn_manager = ObjectHpTestTurnManager.new()
	_turn_manager.name = "TurnManager"
	_universe.add_child(_turn_manager)

	var level: Level = Level.new()
	_universe.add_child(level)
	_board = Board.new()
	_board.name = "Board"
	level.add_child(_board)
	level.board = _board
	_items_node = Node2D.new()
	_items_node.name = "Items"
	level.add_child(_items_node)
	_decals_node = Node2D.new()
	_decals_node.name = "Decals"
	level.add_child(_decals_node)
	var entities_node: Node2D = Node2D.new()
	entities_node.name = "Entities"
	level.add_child(entities_node)
	for actor: Entity in [_melee_actor, _ranged_actor, _natural_actor,
			_throw_actor, _magic_actor]:
		entities_node.add_child(actor)

	_actions = EntityActions.new()
	_turn_manager.add_child(_actions)
	_actions.board = _board
	_actions.perception = Perception.new(_board)
	_actions.stun_chance = 0.0
	_actions.confusion_chance = 0.0
	_actions.fumble_chance = 0.0
	_turn_manager.actions = _actions
	_turn_manager.perception = _actions.perception
	_turn_manager.test_board = _board
	_actions.break_confirmation_requested.connect(_on_break_prompt)
	_actions.interaction_choices_requested.connect(_on_choice_prompt)
	_actions.lock_confirmation_requested.connect(_on_lock_prompt)

	add_child(_universe)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame

	level.board = _board
	level.ensure_references()
	# Entering the tree reset each actor's pools from its (classless)
	# progression; restore the authored 50 HP so trap splash in the locked
	# chest test wounds bystanders instead of killing them.
	for actor: Entity in [_melee_actor, _ranged_actor, _natural_actor,
			_throw_actor, _magic_actor]:
		actor.max_hit_points = 50
		actor.hit_points = 50
	_universe.hud = _hud
	_universe.turn_manager = _turn_manager
	_universe.active_level = level
	_universe.party = [_melee_actor]
	_universe.current_player_entity = _melee_actor
	_universe.held_move = HeldMove.new()
	Journal.speaker = _melee_actor
	if not _board.terrain_destroyed.is_connected(level._on_board_terrain_destroyed):
		_board.terrain_destroyed.connect(level._on_board_terrain_destroyed)

	for row: int in [0, 2, 4, 6, 8, 10, 12, 14, 16, 18, 20, 22]:
		for x: int in range(0, 6):
			_board.set_terrain(Vector2i(x, row), _floor_data)
	for actor: Entity in [_melee_actor, _ranged_actor, _natural_actor,
			_throw_actor, _magic_actor]:
		_board.place(actor, _actor_start(actor))

	_test_direct_scaling(fire_resistance)
	_test_melee_bump()
	_test_pushable_crate()
	_test_door_choices()
	_test_locked_chest(fire_resistance)
	_test_ranged_source()
	_test_front_entity()
	_test_natural_source()
	_test_throw_source()
	_test_magic_source()
	_test_object_before_terrain()
	_test_reach_strike()
	_test_damage_effect(fire_resistance)
	_test_info_builder()
	_test_ranged_aiming()

	Input.action_release(&"right")
	Journal.speaker = null
	_universe.free()


func _actor_start(actor: Entity) -> Vector2i:
	if actor == _ranged_actor:
		return Vector2i(0, 8)
	if actor == _natural_actor:
		return Vector2i(0, 12)
	if actor == _throw_actor:
		return Vector2i(0, 14)
	if actor == _magic_actor:
		return Vector2i(0, 16)
	return Vector2i(0, 0)


func _begin(actor: Entity) -> void:
	_turn_manager.state = TurnManager.State.PLAYER
	_turn_manager.current_actor = actor
	_turn_manager.spent_actions = 0
	_actions.begin_turn(actor)
	_actions.board = _board
	Journal.clear()


func _on_break_prompt(_entity: Entity, _target: Base) -> void:
	_break_prompts += 1


func _on_choice_prompt(_entity: Entity, _target: Base,
		_choices: Array[Dictionary]) -> void:
	_choice_prompts += 1


func _on_lock_prompt(_entity: Entity, _target: Base) -> void:
	_lock_prompts += 1


func _synth_weapon(damage_type: DamageData, dice: int, sides: int,
		bonus: int) -> WeaponData:
	var data: WeaponData = WeaponData.new()
	data.damage_dice = dice
	data.damage_sides = sides
	data.damage_bonus = bonus
	data.damage_type = damage_type
	return data


func _make_actor(actor_name: String, anatomy: Array[AnatomyData],
		origin: Vector2i, natural_attack: NaturalAttackData = null) -> Entity:
	var race: RaceData = RaceData.new()
	var body: BodyData = BodyData.new()
	body.anatomy = anatomy
	race.body = body
	if natural_attack:
		race.natural_attacks = [natural_attack]
	var abilities: AbilityScores = AbilityScores.new()
	for code: StringName in AbilityScores.CODES:
		abilities.set_score(code, 10)
	var entity_data: EntityData = EntityData.new()
	entity_data.race = race
	entity_data.base_abilities = abilities
	var entity: Entity = Entity.new()
	entity.data = entity_data
	entity.display_name = actor_name
	entity.is_playable = true
	entity.walkable = false
	entity.team = Helper.EntityTeam.FRIEND
	entity.max_hit_points = 50
	entity.hit_points = 50
	entity.position = Board.tile_to_world(origin)
	var polygon: Polygon2D = Polygon2D.new()
	polygon.polygon = PackedVector2Array([
		Vector2(-8, -8), Vector2(8, -8), Vector2(8, 8), Vector2(-8, 8),
	])
	entity.add_child(polygon)
	return entity


func _make_item(item_data: ItemData) -> Item:
	var item: Item = Item.new()
	item.data = item_data
	return item


func _equip(entity: Entity, part: AnatomyData, item: Item) -> void:
	var slot_items: Array = entity.equipment.get(part, [])
	slot_items.append(item)
	entity.equipment[part] = slot_items
	item.is_equipped = true


func _make_crate(cell: Vector2i, material: MaterialData, hp: int,
		pushable_value: bool = false) -> Crate:
	var crate: Crate = Crate.new()
	crate.walkable = false
	crate.pushable = pushable_value
	crate.object_material = material
	crate.max_hp = hp
	_decals_node.add_child(crate)
	_board.place(crate, cell)
	return crate


func _make_door(cell: Vector2i, hp: int, material: MaterialData) -> Door:
	var door: Door = Door.new()
	var wall: Wall = Wall.new()
	wall.name = "Wall"
	door.add_child(wall)
	door.walkable = false
	door.blocks_sight = true
	door.object_material = material
	door.max_hp = hp
	_decals_node.add_child(door)
	door.wall.visible = false
	_board.place(door, cell)
	return door


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)


func _test_authored_scenes() -> void:
	var door_scene: PackedScene = load(
			"res://scenes/door.tscn") as PackedScene
	var chest_scene: PackedScene = load(
			"res://scenes/decals/wooden_chest.tscn") as PackedScene
	var crate_scene: PackedScene = load(
			"res://scenes/blocks/crate.tscn") as PackedScene
	var boulder_scene: PackedScene = load(
			"res://scenes/blocks/clay_boulder.tscn") as PackedScene
	var sign_scene: PackedScene = load(
			"res://scenes/decals/wooden_sign.tscn") as PackedScene
	_expect(door_scene != null and chest_scene != null and crate_scene != null
			and boulder_scene != null and sign_scene != null,
			"Authored object scenes should load.")
	if not (door_scene and chest_scene and crate_scene and boulder_scene
			and sign_scene):
		return
	var door: Base = door_scene.instantiate() as Base
	var chest: Base = chest_scene.instantiate() as Base
	var crate: Base = crate_scene.instantiate() as Base
	var boulder: Base = boulder_scene.instantiate() as Base
	var sign: Base = sign_scene.instantiate() as Base
	_expect(door.max_hp > 0 and door.object_material == _wood
			and door.is_breakable() and door.is_flammable(),
			"Authored door should be breakable wood with HP.")
	_expect(chest.max_hp > 0 and chest.object_material == _wood
			and chest.is_flammable(),
			"Authored chest should be breakable, flammable wood.")
	_expect(crate.max_hp > 0 and crate.object_material == _wood
			and crate.pushable and crate.is_flammable(),
			"Authored crate should be pushable breakable wood.")
	_expect(boulder.max_hp > 0 and boulder.object_material == _clay
			and not boulder.is_flammable(),
			"Authored boulder should be breakable clay (not flammable).")
	_expect(sign.max_hp > 0 and sign.object_material == _wood,
			"Authored sign should carry HP and wood this phase.")
	for node: Node in [door, chest, crate, boulder, sign]:
		node.free()


func _test_direct_scaling(fire_resistance: ResistanceData) -> void:
	var crate: Crate = _make_crate(Vector2i(5, 0), _wood, 20)
	# Fire/weakness: wood fire -100 doubles; slash -50 is x1.5;
	# bludgeon +50 resists to half. Amounts chosen to land exactly.
	var outcome: Dictionary = crate.damage_object_typed(4, &"fire", _melee_actor)
	_expect(int(outcome["dealt"]) == 8 and crate.get_current_hp() == 12,
			"Fire damage should double against wood.")
	outcome = crate.damage_object_typed(4, &"slash", _melee_actor)
	_expect(int(outcome["dealt"]) == 6 and crate.get_current_hp() == 6,
			"Slash damage should deal 1.5x against wood.")
	outcome = crate.damage_object_typed(4, &"bludgeon", _melee_actor)
	_expect(int(outcome["dealt"]) == 2 and crate.get_current_hp() == 4,
			"Bludgeon damage should deal half against wood.")
	outcome = crate.damage_object_typed(1, &"bludgeon", _melee_actor)
	_expect(int(outcome["dealt"]) == 1 and crate.get_current_hp() == 3,
			"Resisted damage should still land the minimum 1.")
	outcome = crate.damage_object_typed(3, &"fire", _melee_actor)
	_expect(int(outcome["dealt"]) == 6 and bool(outcome["destroyed"])
			and _board.get_damageable_object_at(Vector2i(5, 0)) == null,
			"Overkill fire damage should destroy the crate (deregistered).")

	var immune_material: MaterialData = MaterialData.new()
	immune_material.damage_modifiers = {&"slash": 100}
	var immune_crate: Crate = _make_crate(Vector2i(5, 2), immune_material, 10)
	outcome = immune_crate.damage_object_typed(5, &"slash", _melee_actor)
	_expect(int(outcome["dealt"]) == 0 and not bool(outcome["destroyed"])
			and immune_crate.get_current_hp() == 10,
			"A material immune to a kind should take no damage from it.")
	_expect(int(immune_material.scale_damage(5, &"slash")) == 0
			and int(_wood.scale_damage(4, fire_resistance.id)) == 8,
			"MaterialData.scale_damage should be the shared formula.")
	immune_crate.queue_free()

	# The authored clay boulder is immune to fire (clay fixture above).
	var boulder_scene: PackedScene = load(
			"res://scenes/blocks/clay_boulder.tscn") as PackedScene
	var boulder: Base = boulder_scene.instantiate() as Base
	outcome = boulder.damage_object_typed(5, &"fire", null)
	_expect(int(outcome["dealt"]) == 0 and boulder.get_current_hp() == 20,
			"The authored clay boulder should shrug off fire damage.")
	boulder.free()


func _test_melee_bump() -> void:
	_board.place(_melee_actor, Vector2i(0, 0))
	var crate: Crate = _make_crate(Vector2i(1, 0), _wood, 9)
	_begin(_melee_actor)
	var prompts_before: int = _break_prompts
	_expect(not _actions.bump(_melee_actor, Vector2i.RIGHT),
			"Bumping an intact object should open its break prompt.")
	_expect(_break_prompts == prompts_before + 1
			and crate.get_current_hp() == 9
			and _board.get_origin(_melee_actor) == Vector2i(0, 0),
			"The intact bump should prompt without damage or movement.")
	# Confirming the prompt strikes: sword raw 2, slash vs wood = 3.
	_begin(_melee_actor)
	_expect(_actions.break_object(_melee_actor, crate)
			and crate.get_current_hp() == 6,
			"A confirmed break should strike for 3 (slash vs wood).")
	# Once damaged, bumps strike directly with no new prompt.
	_begin(_melee_actor)
	prompts_before = _break_prompts
	_expect(_actions.bump(_melee_actor, Vector2i.RIGHT)
			and _break_prompts == prompts_before
			and crate.get_current_hp() == 3,
			"A damaged object should be struck directly by a bump.")
	_begin(_melee_actor)
	_expect(_actions.bump(_melee_actor, Vector2i.RIGHT)
			and _actions.last_attack_killed
			and _board.get_damageable_object_at(Vector2i(1, 0)) == null,
			"The destroying bump should free the crate and end a hold "
			+ "(last_attack_killed).")


func _test_pushable_crate() -> void:
	_board.place(_melee_actor, Vector2i(0, 2))
	var crate: Crate = _make_crate(Vector2i(1, 2), _wood, 20, true)
	_begin(_melee_actor)
	var prompts_before: int = _break_prompts
	_expect(_actions.bump(_melee_actor, Vector2i.RIGHT),
			"Bumping a pushable crate should push it.")
	_expect(_break_prompts == prompts_before
			and crate.get_current_hp() == 20
			and _board.get_origin(crate) == Vector2i(2, 2)
			and _board.get_origin(_melee_actor) == Vector2i(1, 2),
			"The push should move crate and actor with no break prompt "
			+ "or damage.")
	_board.place(_melee_actor, Vector2i(0, 0))


func _test_door_choices() -> void:
	_board.place(_melee_actor, Vector2i(0, 4))
	var door: Door = _make_door(Vector2i(1, 4), 12, _wood)
	var choices: Array[Dictionary] = door.get_interaction_choices(_melee_actor)
	var metas: Array[StringName] = []
	for choice: Dictionary in choices:
		metas.append(StringName(choice.get("meta", &"")))
	_expect(metas.has(Door.ACTION_OPEN) and metas.has(Door.ACTION_BREAK)
			and metas.has(&"info"),
			"A door's choices should offer Open, Break and Info.")
	# Damage the door; a bump still opens the choice panel (no damage).
	var outcome: Dictionary = door.damage_object_typed(2, &"slash", _melee_actor)
	_expect(int(outcome["dealt"]) == 3 and door.get_current_hp() == 9,
			"Precondition: the door should now be damaged.")
	_begin(_melee_actor)
	var choice_prompts_before: int = _choice_prompts
	var break_prompts_before: int = _break_prompts
	_expect(not _actions.bump(_melee_actor, Vector2i.RIGHT),
			"Bumping a damaged door should open its choices, not strike.")
	_expect(_choice_prompts == choice_prompts_before + 1
			and _break_prompts == break_prompts_before
			and door.get_current_hp() == 9,
			"The damaged-door bump should prompt choices, undamaged.")
	_begin(_melee_actor)
	_expect(_actions.interact_with_object(_melee_actor, door, Door.ACTION_OPEN)
			and door.walkable,
			"Opening a damaged door through its choices should still work.")
	_board.place(_melee_actor, Vector2i(0, 0))


func _test_locked_chest(fire_resistance: ResistanceData) -> void:
	_board.place(_melee_actor, Vector2i(0, 6))
	var trap: TrapData = TrapData.new()
	var trap_effect: DamageEffect = DamageEffect.new()
	trap_effect.damage_type = fire_resistance
	trap_effect.dice_count = 1
	trap_effect.dice_sides = 6
	trap.effect = trap_effect
	trap.radius = 1
	var lock_data: LockData = LockData.new()
	lock_data.trap = trap
	var chest: WoodenChest = WoodenChest.new()
	chest.walkable = false
	chest.object_material = _wood
	chest.max_hp = 12
	chest.lock_data = lock_data
	var drop_item: Item = Item.new()
	chest.drops = [drop_item] as Array[Item]
	_decals_node.add_child(chest)
	_board.place(chest, Vector2i(1, 6))
	_expect(chest.is_locked(), "Precondition: the chest should start locked.")
	# Intact locked bump: locked journal + break prompt, no damage.
	_begin(_melee_actor)
	var break_prompts_before: int = _break_prompts
	_expect(not _actions.bump(_melee_actor, Vector2i.RIGHT),
			"Bumping a locked intact chest should prompt (locked/break).")
	_expect(_break_prompts == break_prompts_before + 1
			and chest.get_current_hp() == 12,
			"The locked bump should prompt without damage.")
	# Damage it, then a bump strikes directly (no locked prompt).
	chest.damage_object_typed(2, &"slash", _melee_actor)
	_begin(_melee_actor)
	break_prompts_before = _break_prompts
	var lock_prompts_before: int = _lock_prompts
	_expect(_actions.bump(_melee_actor, Vector2i.RIGHT),
			"Bumping a damaged locked chest should strike it directly.")
	_expect(_break_prompts == break_prompts_before
			and _lock_prompts == lock_prompts_before
			and chest.get_current_hp() == 12 - 3 - 3,
			"The damaged locked bump should strike with no lock prompt.")
	# Destroy it: spills drops, stays broken/walkable, trap fires on source.
	var hp_before_trap: int = _melee_actor.hit_points
	chest.damage_object_typed(99, &"fire", _melee_actor)
	_expect(chest.is_broken() and chest.walkable
			and not chest.is_breakable(),
			"A destroyed chest should stay as walkable broken debris.")
	_expect(_board.get_elements_at(Vector2i(1, 6)).has(drop_item),
			"A destroyed chest should spill its authored drops on its cell.")
	_expect(_melee_actor.hit_points < hp_before_trap,
			"The chest's trap should detonate on its destroyer.")
	_board.place(_melee_actor, Vector2i(0, 0))


func _test_ranged_source() -> void:
	_board.place(_ranged_actor, Vector2i(0, 8))
	var crate: Crate = _make_crate(Vector2i(3, 8), _wood, 3)
	# Pierce raw 2 vs wood (50% resist) deals 1 per shot: 3 shots.
	for shot: int in range(3):
		_begin(_ranged_actor)
		_expect(_actions.fire_ranged(_ranged_actor, Vector2i.RIGHT),
				"Each pierce shot should spend its action.")
		if shot < 2:
			_expect(is_instance_valid(crate)
					and crate.get_current_hp() == 3 - 1 - shot,
					"A pierce shot should deal 1 to wood per hit.")
	_expect(_board.get_damageable_object_at(Vector2i(3, 8)) == null,
			"Three pierce shots should destroy the 3 HP crate.")


func _test_front_entity() -> void:
	_board.place(_ranged_actor, Vector2i(0, 10))
	var dummy: Entity = _make_actor("Dummy", [_main_hand], Vector2i(2, 10))
	_decals_node.add_child(dummy)
	dummy.team = Helper.EntityTeam.FOE
	_board.place(dummy, Vector2i(2, 10))
	var crate: Crate = _make_crate(Vector2i(3, 10), _wood, 10)
	_begin(_ranged_actor)
	_actions.fire_ranged(_ranged_actor, Vector2i.RIGHT)
	_expect(crate.get_current_hp() == 10,
			"A shot stopped by an entity should not damage the object "
			+ "behind it.")


func _test_natural_source() -> void:
	_board.place(_natural_actor, Vector2i(0, 12))
	var crate: Crate = _make_crate(Vector2i(3, 12), _wood, 10)
	_begin(_natural_actor)
	_expect(_actions.fire_natural_ranged(_natural_actor, Vector2i.RIGHT),
			"The natural shot should spend its action.")
	_expect(is_instance_valid(crate) and crate.get_current_hp() == 5,
			"A natural slash shot (raw 3) should deal 5 to wood.")
	_begin(_natural_actor)
	_actions.fire_natural_ranged(_natural_actor, Vector2i.RIGHT)
	_expect(_board.get_damageable_object_at(Vector2i(3, 12)) == null,
			"A second natural slash shot should destroy the crate.")


func _make_dagger() -> Item:
	var dagger: Item = _clay_brick_scene.instantiate() as Item
	dagger.data = _synth_dagger_data
	return dagger


func _test_throw_source() -> void:
	_board.place(_throw_actor, Vector2i(0, 14))
	var crate: Crate = _make_crate(Vector2i(3, 14), _wood, 6)
	for throw_index: int in range(2):
		_begin(_throw_actor)
		var dagger: Item = _make_dagger()
		_throw_actor.inventory.append(dagger)
		_expect(_actions.throw_item(_throw_actor, dagger, Vector2i(3, 14)),
				"Each throw should spend its action.")
		if throw_index == 0:
			_expect(is_instance_valid(crate)
					and crate.get_current_hp() == 3,
					"A thrown dagger (raw 2 slash) should deal 3 to wood.")
	_expect(_board.get_damageable_object_at(Vector2i(3, 14)) == null,
			"Two thrown daggers should destroy the 6 HP crate.")


func _test_magic_source() -> void:
	_board.place(_magic_actor, Vector2i(0, 16))
	var crate: Crate = _make_crate(Vector2i(3, 16), _wood, 10)
	_begin(_magic_actor)
	_expect(_actions.zap_wand(_magic_actor, _wand, Vector2i.RIGHT),
			"The zap should spend its action (and a charge).")
	_expect(is_instance_valid(crate) and crate.get_current_hp() == 5,
			"A magic slash hit (raw 3) should deal 5 to wood.")
	_begin(_magic_actor)
	_actions.zap_wand(_magic_actor, _wand, Vector2i.RIGHT)
	_expect(_board.get_damageable_object_at(Vector2i(3, 16)) == null,
			"A second zap should destroy the crate.")


func _test_object_before_terrain() -> void:
	_board.place(_ranged_actor, Vector2i(0, 18))
	var cell: Vector2i = Vector2i(3, 18)
	_board.set_terrain(cell, _brick_data)
	var crate: Crate = _make_crate(cell, _wood, 10)
	_begin(_ranged_actor)
	_actions.fire_ranged(_ranged_actor, Vector2i.RIGHT)
	_expect(crate.get_current_hp() == 9
			and _board.get_terrain_damage(cell) == 0,
			"A shot should damage the object in front, not the terrain "
			+ "behind it.")


func _test_reach_strike() -> void:
	_board.place(_melee_actor, Vector2i(0, 20))
	var crate: Crate = _make_crate(Vector2i(2, 20), _wood, 10)
	# Swap the sword for the reach spear in the main hand.
	_melee_actor.equipment[_main_hand] = []
	var spear: Item = _make_item(_synth_spear_data)
	_melee_actor.inventory.append(spear)
	_equip(_melee_actor, _main_hand, spear)
	_begin(_melee_actor)
	_expect(_actions.strike_tile(_melee_actor, Vector2i(2, 20)),
			"A reach strike should spend its action on the object.")
	_expect(crate.get_current_hp() == 7,
			"A reach spear strike (raw 2 slash) should deal 3 to wood "
			+ "at distance 2.")
	_board.place(_melee_actor, Vector2i(0, 0))


func _test_damage_effect(fire_resistance: ResistanceData) -> void:
	var door: Door = _make_door(Vector2i(3, 4), 30, _wood)
	var effect: DamageEffect = DamageEffect.new()
	effect.damage_type = fire_resistance
	effect.dice_count = 1
	effect.dice_sides = 6
	effect.apply_reporting(_melee_actor, _board, Vector2i(3, 4), false)
	_expect(door.get_current_hp() < 30 and not door.is_broken(),
			"A fire terrain effect should burn the door by HP (fire vs "
			+ "wood), not destroy it outright.")


func _test_info_builder() -> void:
	var crate: Crate = _make_crate(Vector2i(5, 20), _wood, 17)
	crate.damage_object_typed(2, &"slash", _melee_actor)
	var drop_item: Item = Item.new()
	drop_item.name = "SecretLoot"
	crate.drops = [drop_item] as Array[Item]
	var data: Dictionary = ObjectInfoBuilder.build(crate)
	var rows_text: String = ""
	for section_value: Variant in data.get("sections", []):
		var section: Dictionary = section_value as Dictionary
		for row_value: Variant in section.get("rows", []):
			var row: Dictionary = row_value as Dictionary
			rows_text += "%s=%s;" % [row.get("label", ""), row.get("value", "")]
	_expect(rows_text.contains("HP=14 / 17")
			and rows_text.contains("Material=Wood")
			and not rows_text.contains("SecretLoot")
			and not rows_text.contains("Drops"),
			"Object info should show HP/material but never the drops.")
	_expect(String(data.get("title", "")) == crate.get_display_name(),
			"Object info title should be the object's display name.")
	crate.queue_free()


func _test_ranged_aiming() -> void:
	_board.place(_ranged_actor, Vector2i(0, 22))
	var crate: Crate = _make_crate(Vector2i(1, 22), _wood, 10)
	_universe.current_player_entity = _ranged_actor
	_begin(_ranged_actor)
	_turn_manager.current_actor = _ranged_actor
	var aim: AimController = _universe.aim_controller
	aim.start_ranged()
	_expect(aim.is_active() and aim._valid_tiles.has(Vector2i(1, 22)),
			"Ranged aim should offer the adjacent damageable object tile.")
	aim.cancel()
	_board.place(_ranged_actor, Vector2i(0, 8))
