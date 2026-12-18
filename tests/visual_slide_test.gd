extends Node

## Tile slides: a critically damped spring drives the visual offset to zero.
## A chained step landing mid-slide must keep the spring's velocity (so
## click-to-move and held directions glide rather than stopping at every
## tile), the visual position must not jump when a step chains, a slide from
## rest must settle without overshooting, and over-long moves must snap.

var failures: PackedStringArray = []


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_slide_spring()
	_test_automated_move_state()
	if failures.is_empty():
		print("Visual slide tests passed.")
	else:
		for failure: String in failures:
			push_error(failure)
	call_deferred("_finish", 1 if not failures.is_empty() else 0)


func _finish(exit_code: int) -> void:
	await get_tree().process_frame
	get_tree().quit(exit_code)


func _test_slide_spring() -> void:
	var base: Base = Base.new()
	add_child(base)
	var animator: VisualAnimator = base.get_visual()
	_expect(animator != null, "A Base with a polygon should get a VisualAnimator.")
	if not animator:
		base.free()
		return

	# One logical step right: the board has already moved the element, so the
	# visual starts a full tile behind at rest.
	base.position = Vector2(Helper.LENGTH, 0)
	animator.slide_from(Vector2.ZERO)
	_expect(
			animator.slide_offset == Vector2(-Helper.LENGTH, 0),
			"slide_from should offset the visual to the previous tile.")
	_expect(
			animator._slide_velocity == Vector2.ZERO,
			"A slide from rest should start with zero velocity.")
	_expect(
			animator.is_processing(),
			"An active slide should enable processing.")

	# Advance part-way: the spring accelerates toward the logical position
	# without overshooting to the far side.
	for _step: int in 6:
		animator._process(1.0 / 60.0)
	_expect(
			animator.slide_offset.x < 0.0
			and animator.slide_offset.x > -float(Helper.LENGTH),
			"A slide from rest should approach without overshooting.")
	_expect(
			animator._slide_velocity.x > 0.0,
			"A slide should gain velocity toward the logical position.")

	# Chain the next step mid-slide: velocity carries over and the visual
	# position does not jump.
	var visual_before: Vector2 = base.position + animator.slide_offset
	var velocity_before: Vector2 = animator._slide_velocity
	base.position += Vector2(Helper.LENGTH, 0)
	animator.slide_from(base.position - Vector2(Helper.LENGTH, 0))
	_expect(
			(base.position + animator.slide_offset).is_equal_approx(visual_before),
			"A chained step should not make the visual jump.")
	_expect(
			animator._slide_velocity == velocity_before,
			"A chained step should preserve the slide velocity.")
	_expect(
			velocity_before.length() > 0.0,
			"The preserved velocity should be the cruising speed, not rest.")

	# Let the chained slide settle: it comes to rest exactly, still on the
	# approach side, and stops processing.
	for _step: int in 240:
		if not animator.is_processing():
			break
		animator._process(1.0 / 60.0)
		_expect(
				animator.slide_offset.x <= 0.0,
				"A chained slide should settle without overshooting.")
		if not failures.is_empty():
			break
	_expect(
			animator.slide_offset == Vector2.ZERO
			and animator._slide_velocity == Vector2.ZERO
			and not animator.is_processing(),
			"A settled slide should snap to rest and stop processing.")

	# A move longer than the snap distance lands instantly, mid-slide or not.
	animator.slide_from(
			base.position + Vector2(VisualAnimator.SNAP_DISTANCE + Helper.LENGTH, 0))
	_expect(
			animator.slide_offset == Vector2.ZERO
			and animator._slide_velocity == Vector2.ZERO
			and not animator.is_processing(),
			"A move beyond the snap distance should not slide.")
	base.free()


func _test_automated_move_state() -> void:
	# The pacing used during automated travel must never exceed normal pacing.
	var turn_manager: TurnManager = TurnManager.new()
	_expect(
			turn_manager.automated_move_action_delay
				<= turn_manager.action_delay,
			"Automated-move CPU pacing should not exceed normal CPU pacing.")
	turn_manager.free()

	# Both sustained inputs count as automated movement; neither does at rest.
	var universe: Universe = Universe.new()
	_expect(
			not universe.is_automated_move_active(),
			"No automated move should be active at rest.")
	universe._path_move_active = true
	_expect(
			universe.is_automated_move_active(),
			"A click-to-move path should count as automated movement.")
	universe._path_move_active = false
	universe.held_move = HeldMove.new()
	universe.held_move.active = true
	_expect(
			universe.is_automated_move_active(),
			"A held direction should count as automated movement.")
	universe.free()


func _expect(condition: bool, failure: String) -> void:
	if not condition:
		failures.append(failure)
