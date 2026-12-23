class_name HeldMove
extends RefCounted

## State for a direction key the player is holding down.
##
## [Universe] owns one instance and drives it from [method Node._process]. This
## class only keeps the held action, the actor that started it, the repeat
## cooldown and the hostiles visible when the hold began, so the turn loop
## stays in charge of what a step actually does.
## The actor's [signal Entity.damaged] is connected while the hold is active:
## taking a hit cancels the hold before the player can walk away from it.

## Delay before the first repeat, so a normal tap can never double-step.
const INITIAL_DELAY: float = 0.18
## Seconds between repeats. Slides are velocity-preserving springs (see
## [member VisualAnimator.slide_offset]), so a repeat intentionally lands
## before the previous step settles: that overlap is what makes held and
## click-to-move travel glide instead of stopping at every tile.
const REPEAT_INTERVAL: float = VisualAnimator.STEP_INTERVAL

var action: StringName = &""
var actor: Entity = null
var cooldown: float = 0.0
var active: bool = false
## Hostiles visible when this hold began, taken before its first step so a
## foe revealed by that step counts as new. Kept here (not on the universe)
## so cancelling a click-to-move path cannot wipe the held-key baseline.
var baseline_hostiles: Array[Entity] = []


func start(new_action: StringName, new_actor: Entity,
		new_baseline_hostiles: Array[Entity] = []) -> void:
	cancel()
	action = new_action
	actor = new_actor
	baseline_hostiles.assign(new_baseline_hostiles)
	cooldown = INITIAL_DELAY
	active = is_instance_valid(actor)
	if active:
		actor.damaged.connect(_on_actor_damaged)


func cancel() -> void:
	if is_instance_valid(actor) and actor.damaged.is_connected(_on_actor_damaged):
		actor.damaged.disconnect(_on_actor_damaged)
	active = false
	action = &""
	actor = null
	cooldown = 0.0
	baseline_hostiles.clear()


func _on_actor_damaged(_amount: int, _source: Entity) -> void:
	cancel()
