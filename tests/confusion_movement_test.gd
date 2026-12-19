extends Node

## Confused movement: a forced roll replaces the attempt with a random
## other step (walls and corner-cut diagonals excluded, pads/holes/crates
## included) or a random visible adjacent attack, once per bump/move
## attempt. No candidates means the original attempt proceeds unlabelled.

var failures: PackedStringArray = []

var _mind: AnatomyData = null
var _confusion: PropertyData = null
var _blindness: PropertyData = null
var _invisibility: PropertyData = null
var _see_invisible: PropertyData = null
var _wall_terrain: TerrainData = null
var _level: Level = null
var _board: Board = null
var _actions: EntityActions = null


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_mind = load(
			"res://resources/bodyparts/shared/mind.tres") as AnatomyData
	_confusion = load(
			"res://resources/properties/confusion.tres") as PropertyData
	_blindness = load(
			"res://resources/properties/blindness.tres") as PropertyData
	_invisibility = load(
			"res://resources/properties/invisibility.tres") as PropertyData
	_see_invisible = load(
			"res://resources/properties/see_invisible.tres") as PropertyData
	_wall_terrain = TerrainData.new()
	_wall_terrain.walkable = false
	_expect(_mind != null and _confusion != null and _blindness != null
			and _invisibility != null and _see_invisible != null,
			"Mind part and properties should load.")
	_expect(_mind.can_be_confused,
			"The authored mind should be confusable.")
	if not (_mind and _confusion and _blindness and _invisibility
			and _see_invisible):
		_report_and_finish()
		return

	_level = Level.new()
	add_child(_level)
	_board = Board.new()
	_board.name = "Board"
	_level.add_child(_board)
	_level.board = _board
	_actions = EntityActions.new()
	_actions.perception = Perception.new(_board)
	_actions.confusion_chance = 1.0
	add_child(_actions)

	_test_never_attempted_or_wall()
	_test_pad_can_be_chosen()
	_test_hole_can_be_chosen()
	_test_pushable_can_be_chosen()
	_test_only_foe_attacks()
	_test_ally_can_be_attacked()
	_test_invisible_candidates_need_to_see_invisible()
	_test_blind_attacks_nothing()
	_test_no_candidates_moves_as_intended()
	_test_chance_zero_never_redirects()
	_test_cpu_move_redirects()
	_test_bump_rolls_once()

	_actions.free()
	_level.free()
	_report_and_finish()


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _report_and_finish() -> void:
	if failures.is_empty():
		print("Confusion movement tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _test_never_attempted_or_wall() -> void:
	var centre: Vector2i = Vector2i(0, 0)
	var actor: Entity = _make_entity("Aria", centre, true)
	actor.add_property(_confusion)
	_wall_around(centre, [Vector2i.DOWN, Vector2i.LEFT])
	var allowed: Array[Vector2i] = [
		centre + Vector2i.DOWN,
		centre + Vector2i.LEFT,
		centre + Vector2i(-1, 1),
	]
	for _trial: int in 8:
		_board.place(actor, centre)
		_actions.begin_turn(actor)
		Journal.clear()
		var labels_before: Array[String] = _floating_label_texts(_level)
		_expect(_actions.bump(actor, Vector2i.RIGHT),
				"A redirected bump should spend the action.")
		_expect(_actions.has_acted(),
				"A redirected bump should mark the action spent.")
		var result_origin: Vector2i = _board.get_origin(actor)
		_expect(
				result_origin != centre + Vector2i.RIGHT
				and allowed.has(result_origin),
				"Redirect should never pick the attempted or a wall tile "
				+ "(got %s)." % str(result_origin))
		var labels_after: Array[String] = _floating_label_texts(_level)
		_expect(
				labels_after.size() == labels_before.size() + 1
				and labels_after[labels_after.size() - 1] == "CONFUSED",
				"A redirect should label CONFUSED exactly once.")
		_expect(
				Journal.entries.has("Aria stumbles."),
				"A playable redirect should journal the stumble.")


func _test_pad_can_be_chosen() -> void:
	var centre: Vector2i = Vector2i(20, 0)
	var actor: Entity = _make_entity("Aria", centre, true)
	actor.add_property(_confusion)
	var destination_tile: Vector2i = Vector2i(30, 0)
	var source_pad: TeleportPad = TeleportPad.new()
	var destination_pad: TeleportPad = TeleportPad.new()
	source_pad.destination = destination_pad
	_level.add_child(source_pad)
	_level.add_child(destination_pad)
	_board.place(source_pad, centre + Vector2i.DOWN)
	_board.place(destination_pad, destination_tile)
	_wall_around(centre, [Vector2i.DOWN])
	_actions.begin_turn(actor)
	_expect(_actions.bump(actor, Vector2i.RIGHT),
			"A redirect onto a pad should spend the action.")
	_expect(
			_board.get_origin(actor) == centre + Vector2i.DOWN,
			"The only candidate (the pad) should be stepped onto and "
			+ "rest there: pads no longer teleport on arrival.")


func _test_hole_can_be_chosen() -> void:
	var centre: Vector2i = Vector2i(0, 20)
	var actor: Entity = _make_entity("Aria", centre, true)
	actor.add_property(_confusion)
	var hole: Hole = Hole.new()
	_level.add_child(hole)
	_board.place(hole, centre + Vector2i.DOWN)
	_wall_around(centre, [Vector2i.DOWN])
	_actions.begin_turn(actor)
	_expect(_actions.bump(actor, Vector2i.RIGHT),
			"A redirect onto a hole should spend the action.")
	_expect(
			_board.get_origin(actor) == centre + Vector2i.DOWN,
			"The only candidate (the hole) should be stepped onto.")


func _test_pushable_can_be_chosen() -> void:
	var centre: Vector2i = Vector2i(0, 30)
	var actor: Entity = _make_entity("Aria", centre, true)
	actor.add_property(_confusion)
	var crate: Crate = Crate.new()
	crate.pushable = true
	crate.walkable = false
	_level.add_child(crate)
	_board.place(crate, centre + Vector2i.DOWN)
	_wall_around(centre, [Vector2i.DOWN])
	_actions.begin_turn(actor)
	_expect(_actions.bump(actor, Vector2i.RIGHT),
			"A redirect pushing a crate should spend the action.")
	_expect(
			_board.get_origin(actor) == centre + Vector2i.DOWN
			and _board.get_origin(crate) == centre + Vector2i(0, 2),
			"The only candidate (the crate) should be pushed.")


func _test_only_foe_attacks() -> void:
	var centre: Vector2i = Vector2i(0, 40)
	var actor: Entity = _make_entity("Aria", centre, true)
	actor.add_property(_confusion)
	var foe: Entity = _make_entity(
			"Goblin", centre + Vector2i.RIGHT, false)
	foe.team = Helper.EntityTeam.FOE
	_wall_around(centre, [Vector2i.RIGHT])
	_actions.begin_turn(actor)
	Journal.clear()
	var labels_before: Array[String] = _floating_label_texts(_level)
	_expect(_actions.bump(actor, Vector2i.UP),
			"A redirect attack should spend the action.")
	_expect(
			_board.get_origin(actor) == centre,
			"An attack redirect should not move the actor.")
	_expect(
			_floating_label_texts(_level).size() > labels_before.size()
			and _floating_label_texts(_level).has("CONFUSED"),
			"An attack redirect should label CONFUSED.")
	_expect(_journal_has_attack_on("Goblin"),
			"The only candidate (the foe) should be attacked.")


func _test_ally_can_be_attacked() -> void:
	var centre: Vector2i = Vector2i(0, 50)
	var actor: Entity = _make_entity("Aria", centre, true)
	actor.team = Helper.EntityTeam.FRIEND
	actor.add_property(_confusion)
	var ally: Entity = _make_entity(
			"Ally", centre + Vector2i.DOWN, false)
	ally.team = Helper.EntityTeam.FRIEND
	_wall_around(centre, [Vector2i.DOWN])
	_actions.begin_turn(actor)
	Journal.clear()
	_expect(_actions.bump(actor, Vector2i.RIGHT),
			"A redirect attack on an ally should spend the action.")
	_expect(
			_board.get_origin(actor) == centre
			and _journal_has_attack_on("Ally"),
			"An adjacent ally should be an attack candidate.")


func _test_invisible_candidates_need_to_see_invisible() -> void:
	var centre: Vector2i = Vector2i(0, 60)
	var actor: Entity = _make_entity("Aria", centre, true)
	actor.add_property(_confusion)
	var foe: Entity = _make_entity(
			"Goblin", centre + Vector2i.RIGHT, false)
	foe.add_property(_invisibility)
	_wall_around(centre, [Vector2i.RIGHT])
	_actions.begin_turn(actor)
	Journal.clear()
	var labels_before: Array[String] = _floating_label_texts(_level)
	_expect(not _actions.bump(actor, Vector2i.UP),
			"An invisible foe alone should leave the wall bump unspent.")
	_expect(
			not _actions.has_acted()
			and _board.get_origin(actor) == centre
			and _floating_label_texts(_level).size() == labels_before.size(),
			"An invisible foe should not be a candidate or label CONFUSED.")
	actor.add_property(_see_invisible)
	_actions.begin_turn(actor)
	Journal.clear()
	_expect(_actions.bump(actor, Vector2i.UP),
			"With see-invisible the foe should become a candidate.")
	_expect(
			_board.get_origin(actor) == centre
			and _journal_has_attack_on("Goblin"),
			"Seeing the invisible foe should let the redirect attack it.")


func _test_blind_attacks_nothing() -> void:
	var centre: Vector2i = Vector2i(0, 70)
	var actor: Entity = _make_entity("Aria", centre, true)
	# Blindness requires the can_see anatomy flag; give the actor eyes
	# so the property takes hold.
	var eyes: AnatomyData = load(
			"res://resources/bodyparts/flesh/eyes.tres") as AnatomyData
	(actor.data as EntityData).race.body.anatomy.append(eyes)
	actor.add_property(_confusion)
	actor.add_property(_blindness)
	var foe: Entity = _make_entity(
			"Goblin", centre + Vector2i.RIGHT, false)
	_wall_around(centre, [Vector2i.RIGHT])
	_actions.begin_turn(actor)
	Journal.clear()
	_expect(not _actions.bump(actor, Vector2i.UP),
			"A blind actor should get no attack redirect.")
	_expect(
			not _actions.has_acted()
			and _board.get_origin(actor) == centre
			and not Journal.entries.has("Aria stumbles."),
			"A blind actor should simply bump the wall as intended.")


func _test_no_candidates_moves_as_intended() -> void:
	var centre: Vector2i = Vector2i(0, 80)
	var actor: Entity = _make_entity("Aria", centre, true)
	actor.add_property(_confusion)
	_wall_around(centre, [Vector2i.RIGHT])
	_actions.begin_turn(actor)
	Journal.clear()
	var labels_before: Array[String] = _floating_label_texts(_level)
	_expect(_actions.bump(actor, Vector2i.RIGHT),
			"With no candidates the intended step should still happen.")
	_expect(
			_board.get_origin(actor) == centre + Vector2i.RIGHT
			and _floating_label_texts(_level).size() == labels_before.size()
			and not Journal.entries.has("Aria stumbles."),
			"With no candidates there should be no label or stumble line.")


func _test_chance_zero_never_redirects() -> void:
	var centre: Vector2i = Vector2i(0, 90)
	var actor: Entity = _make_entity("Aria", centre, true)
	actor.add_property(_confusion)
	_actions.confusion_chance = 0.0
	_actions.begin_turn(actor)
	var labels_before: Array[String] = _floating_label_texts(_level)
	_expect(_actions.bump(actor, Vector2i.RIGHT),
			"At chance 0 the intended step should happen.")
	_expect(
			_board.get_origin(actor) == centre + Vector2i.RIGHT
			and _floating_label_texts(_level).size() == labels_before.size(),
			"At chance 0 there should be no CONFUSED label.")
	_actions.confusion_chance = 1.0


func _test_cpu_move_redirects() -> void:
	var centre: Vector2i = Vector2i(0, 100)
	var actor: Entity = _make_entity("Louse", centre, false)
	actor.add_property(_confusion)
	_wall_around(centre, [Vector2i.LEFT])
	_actions.begin_turn(actor)
	_expect(_actions.move(actor, Vector2i.RIGHT),
			"A CPU move redirect should spend the action like a step.")
	_expect(
			_board.get_origin(actor) == centre + Vector2i.LEFT,
			"A direct move() should redirect to the only open tile.")


func _test_bump_rolls_once() -> void:
	# Open ground: every direction except the attempted RIGHT is a step
	# candidate, in Board.NEIGHBOURS order. A seeded RNG makes the pick
	# predictable: exactly one chance roll (randf) followed by one pick
	# (randi_range) lands on a specific tile, while an accidental second
	# chance roll inside bump's inner move would land elsewhere. The seed
	# is chosen here so those two sequences disagree.
	var centre: Vector2i = Vector2i(0, 110)
	var actor: Entity = _make_entity("Aria", centre, true)
	actor.add_property(_confusion)
	var candidates: Array[Vector2i] = []
	for dir: Vector2i in Board.NEIGHBOURS:
		if dir != Vector2i.RIGHT:
			candidates.append(dir)
	var chosen_seed: int = 0
	var expected_pick: int = 0
	for seed_value: int in range(1, 1000):
		var single_roll: RandomNumberGenerator = RandomNumberGenerator.new()
		single_roll.seed = seed_value
		single_roll.randf()
		var single_pick: int = single_roll.randi_range(
				0, candidates.size() - 1)
		var double_roll: RandomNumberGenerator = RandomNumberGenerator.new()
		double_roll.seed = seed_value
		double_roll.randf()
		double_roll.randf()
		var double_pick: int = double_roll.randi_range(
				0, candidates.size() - 1)
		if single_pick != double_pick:
			chosen_seed = seed_value
			expected_pick = single_pick
			break
	_expect(chosen_seed != 0,
			"A seed whose single- and double-roll picks differ should exist.")
	_actions._rng.seed = chosen_seed
	_actions.begin_turn(actor)
	_expect(_actions.bump(actor, Vector2i.RIGHT),
			"The seeded redirect bump should spend the action.")
	_expect(
			_board.get_origin(actor) == centre + candidates[expected_pick],
			"One chance roll then one pick should land on the predicted "
			+ "tile (seed %d, pick %d)." % [chosen_seed, expected_pick])
	_expect(_actions.last_move_redirected,
			"The seeded bump should report its redirect.")


func _make_entity(entity_display_name: String, origin: Vector2i,
		playable: bool) -> Entity:
	var race: RaceData = RaceData.new()
	var body: BodyData = BodyData.new()
	body.anatomy = [_mind]
	race.body = body
	var entity_data: EntityData = EntityData.new()
	entity_data.race = race
	var entity: Entity = Entity.new()
	entity.data = entity_data
	entity.display_name = entity_display_name
	entity.is_playable = playable
	entity.walkable = false
	entity.max_hit_points = 50
	entity.hit_points = 50
	_level.add_child(entity)
	_board.place(entity, origin)
	return entity


func _wall_around(origin: Vector2i, open_dirs: Array[Vector2i]) -> void:
	for dir: Vector2i in Board.NEIGHBOURS:
		if not open_dirs.has(dir):
			_board.set_terrain(origin + dir, _wall_terrain)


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
