extends Node

## Party possession in the turn manager: only the controlled member is ever
## prompted or auto-switched to; idle members defer their pass action (still
## switchable, even when faster) and forfeit it at pass end when another
## member acts instead. Team changes reconcile membership centrally.

class PartyUniverse:
	extends Universe

	var live_actors: Array[Entity] = []
	var activated: Array[Entity] = []

	func get_live_actors() -> Array[Entity]:
		return live_actors.duplicate()

	func is_level_live(level: Level) -> bool:
		return level != null

	func get_brain(_entity: Entity) -> BrainComponent:
		return null

	func set_active_player(entity: Entity) -> void:
		activated.append(entity)
		current_player_entity = entity


var failures: PackedStringArray = []

var _level: Level = null
var _board: Board = null
var _universe: PartyUniverse = null
var _turn_manager: TurnManager = null
var _leader: Entity = null
var _fast: Entity = null
var _foe: Entity = null
var _created_entities: Array[Entity] = []
var _human_race: RaceData = null
var _class_data: ClassData = null
var _base_abilities: AbilityScores = null


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_human_race = load("res://resources/races/human.tres") as RaceData
	_class_data = load("res://resources/classes/barbarian.tres") as ClassData
	_expect(_human_race != null and _class_data != null,
			"Party turn test content should load.")
	if not (_human_race and _class_data):
		_finish()
		return
	_base_abilities = AbilityScores.new()
	for code: StringName in AbilityScores.CODES:
		_base_abilities.set_score(code, 10)

	_level = Level.new()
	_board = Board.new()
	_board.name = "Board"
	_level.add_child(_board)
	_level.board = _board
	var entities_node: Node2D = Node2D.new()
	entities_node.name = "Entities"
	_level.add_child(entities_node)
	add_child(_level)
	_level.ensure_references()

	_universe = PartyUniverse.new()
	_universe.active_level = _level
	_turn_manager = TurnManager.new()
	_turn_manager.instant = true
	add_child(_turn_manager)
	_universe.turn_manager = _turn_manager

	# Speeds: the idle member is the fastest, the controlled leader the
	# slowest, the foe in between.
	_leader = _make_actor("Leader", Vector2i(0, 0), 10.0)
	_fast = _make_actor("Fast", Vector2i(10, 0), 20.0)
	_foe = _make_actor("Foe", Vector2i(20, 0), 15.0)
	_universe.live_actors = [_leader, _fast, _foe]

	# Board registration normally connects team changes; do it explicitly.
	_universe._connect_entity(_leader)
	_universe._connect_entity(_fast)
	_universe._connect_entity(_foe)
	_leader.team = Helper.EntityTeam.FRIEND
	_fast.team = Helper.EntityTeam.FRIEND
	_expect(_universe.party.has(_leader) and _universe.party.has(_fast)
			and _leader.is_playable and _fast.is_playable,
			"Becoming FRIEND should join the party and mark members playable.")
	_expect(not _universe.party.has(_foe),
			"A non-FRIEND entity should not join the party.")
	_universe.current_player_entity = _leader

	_turn_manager.setup(_universe)
	_turn_manager.start()
	await get_tree().process_frame

	_expect(_turn_manager.is_player_turn()
			and _turn_manager.get_current_actor() == _leader
			and _universe.current_player_entity == _leader,
			"The controlled leader should be prompted first, with no "
			+ "auto-switch to the faster idle member.")
	_expect(not _universe.activated.has(_fast),
			"Control must never jump to the idle member on its own.")
	_expect(_turn_manager._deferred_party.has(_fast)
			and _fast.energy == 20,
			"The faster idle member's pass action should be deferred, "
			+ "not spent, when its slot passes.")
	_expect(_turn_manager.can_control_now(_fast),
			"A deferred faster member must stay switchable at the "
			+ "leader's prompt.")
	_expect(not _turn_manager.select_party_member(_foe)
			and not _turn_manager.select_party_member(_leader),
			"Switching to a foe or to the current member should be refused.")

	_expect(_turn_manager.select_party_member(_fast),
			"Switching to the deferred member should succeed.")
	_expect(_turn_manager.get_current_actor() == _fast
			and _universe.current_player_entity == _fast
			and _turn_manager.is_player_turn(),
			"The switched-to member should hold the prompt and control.")
	_expect(_turn_manager.request_wait(),
			"The switched-to member should be able to wait.")
	await get_tree().process_frame
	# Pass 1 ends: the abandoned leader forfeits its pass action (10 -> 9),
	# then pass 2 prompts the now-controlled fast member at its own slot.
	_expect(_leader.energy == 9 and _fast.energy == 19,
			"Waiting after a switch should spend the actor and forfeit "
			+ "the abandoned member's pass action.")
	_expect(_turn_manager.get_current_actor() == _fast
			and _turn_manager.is_player_turn(),
			"After a switch, prompts should keep coming to the new "
			+ "controlled member at its own slots.")
	var foe_energy: int = _foe.energy
	_expect(_turn_manager.request_wait(),
			"The controlled member should act again in the next pass.")
	await get_tree().process_frame
	_expect(_foe.energy == foe_energy - 1 and _leader.energy == 8,
			"Foes should act between party prompts and the idle member "
			+ "should forfeit again at pass end.")

	# Tab cycling reaches the other eligible member in the same pass.
	_expect(_turn_manager.cycle_player()
			and _turn_manager.get_current_actor() == _leader,
			"Cycling should hand the prompt to the other eligible member.")
	_expect(_turn_manager.request_wait(),
			"The cycled-to member should act.")
	await get_tree().process_frame
	_expect(_leader.energy == 7 and _fast.energy == 17,
			"Cycling back should forfeit the skipped member's pass "
			+ "action at pass end.")
	_expect(_turn_manager.get_current_actor() == _leader
			and _turn_manager.is_player_turn(),
			"Control should stay with the last switched-to member.")

	# Team changes reconcile membership without disturbing the prompt of
	# members that stay.
	_fast.team = Helper.EntityTeam.FOE
	_expect(not _universe.party.has(_fast) and not _fast.is_playable
			and _universe.current_player_entity == _leader
			and _turn_manager.get_current_actor() == _leader,
			"Leaving FRIEND should remove the member and leave control "
			+ "and the current prompt untouched.")
	_leader.team = Helper.EntityTeam.FOE
	_expect(not _universe.party.has(_leader)
			and not is_instance_valid(_universe.current_player_entity)
			and _turn_manager.state == TurnManager.State.IDLE,
			"When the controlled member leaves, control must not get "
			+ "stuck on it and the loop must go idle with nobody left.")
	_leader.team = Helper.EntityTeam.FRIEND
	_expect(_universe.party.has(_leader) and _leader.is_playable
			and _universe.current_player_entity == _leader,
			"Rejoining FRIEND should restore membership, playability and "
			+ "control of the new member.")

	_finish()


func _make_actor(entity_name: String, origin: Vector2i,
		speed: float) -> Entity:
	var entity_data: EntityData = EntityData.new()
	entity_data.race = _human_race
	entity_data.base_abilities = _base_abilities
	var entity: Entity = Entity.new()
	entity.data = entity_data
	entity.entity_class = _class_data
	entity.display_name = entity_name
	entity.walkable = false
	var visual: Polygon2D = Polygon2D.new()
	visual.polygon = PackedVector2Array([
		Vector2(-8, -8), Vector2(8, -8), Vector2(8, 8), Vector2(-8, 8),
	])
	entity.add_child(visual)
	_level.get_node("Entities").add_child(entity)
	entity.max_hit_points = 50
	entity.hit_points = 50
	entity.total_speed = speed
	_board.place(entity, origin)
	_created_entities.append(entity)
	return entity


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)


func _finish() -> void:
	for entity: Entity in _created_entities:
		if is_instance_valid(entity):
			entity.free()
	if is_instance_valid(_turn_manager):
		_turn_manager.free()
	if is_instance_valid(_level):
		_level.free()
	await get_tree().process_frame
	if failures.is_empty():
		print("Party turn tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish_quit", 1 if not failures.is_empty() else 0)


func _finish_quit(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)
