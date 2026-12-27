class_name BrainBlackboard
extends RefCounted

## Blackboard keys shared between [BrainComponent] and the behavior tree tasks.
##
## [BrainComponent] fills the dependency keys before every tick; tasks own the
## target keys. Keeping the names in one place avoids typos across resources.

## Safely reads an [Entity] stored on [param blackboard] under [param key]:
## null when unset, freed, or of another type. Casting a freed Variant
## `as Entity` is a script error, and blackboard targets routinely outlive
## their entities (a kill frees the target mid-round, the stale reference
## surfaces next tick) — always fetch entity keys through here, never with
## a direct cast. [method is_instance_valid] on the raw Variant is safe;
## the cast only runs on a live object.
static func entity_var(blackboard: Blackboard, key: StringName) -> Entity:
	var raw: Variant = blackboard.get_var(key, null, false)
	if not is_instance_valid(raw):
		return null
	return raw as Entity


## The entity in an untyped [param value], or null when it is not one or
## has been freed. Same freed-Variant rule as [method entity_var], for
## elements of entity arrays stored on the blackboard.
static func as_entity(value: Variant) -> Entity:
	if not is_instance_valid(value):
		return null
	return value as Entity


const ACTIONS := &"actions"
const PERCEPTION := &"perception"
const BOARD := &"board"

## Array[Entity], refreshed before every tick.
const VISIBLE_HOSTILES := &"visible_hostiles"
## Array[Entity] of everything the agent can currently see, refreshed before
## every tick in the same pass as [constant VISIBLE_HOSTILES]. Tasks that
## care about non-hostiles (kin, bystanders) read this instead of rescanning.
const VISIBLE_ENTITIES := &"visible_entities"
## Number of brain ticks taken so far, starting at 1 on the first tick.
## Lets tasks measure elapsed time (“attacked 3 turns ago”) without timers.
const TURN := &"turn"
## The agent's origin tile this tick, refreshed before every tick.
const SELF_ORIGIN := &"self_origin"
## The agent's origin tile on its first tick: its authored “home” tile for
## patrol radii and go-home behaviours. Set once, then kept for the brain's
## lifetime.
const HOME_ORIGIN := &"home_origin"
## Entity that most recently damaged the agent, or null. Fed by
## [BrainComponent] from the agent's `damaged` signal, so it works even
## against attackers the agent's team rules never call hostiles (a neutral
## victim has an empty visible-hostiles list). The entity may since have
## died or left; tasks must validate it before use.
const LAST_ATTACKER := &"last_attacker"
## [constant TURN] value on which [constant LAST_ATTACKER] last hit the
## agent, or 0 when nothing has hit it yet.
const LAST_ATTACKER_TURN := &"last_attacker_turn"
## Entity currently being pursued, if any.
const TARGET := &"target"
## Last tile the target was seen on. Remembered after losing sight.
const LAST_KNOWN_TARGET_POS := &"last_known_target_pos"
## Whether [constant LAST_KNOWN_TARGET_POS] holds a position worth searching.
const HAS_LAST_KNOWN_TARGET_POS := &"has_last_known_target_pos"
## Firing direction stored by the natural ranged line condition for the
## natural ranged attack action that follows it in the same sequence.
const NATURAL_RANGED_DIRECTION := &"natural_ranged_direction"
## Remaining tiles of the step-toward-target task's cached path, in walk
## order. Reused across ticks while its next step stays legal and the goal
## has not drifted far (see the task), so a chasing actor does not rerun
## A* every turn; cleared whenever the path is exhausted or invalid.
const TARGET_PATH := &"target_path"
## Goal the cached [constant TARGET_PATH] was planned for: the target's
## origin at plan time for a pursuit, or the exact last-known tile for a
## search. Replanning triggers when a pursuit goal drifts too far from it.
const TARGET_PATH_ORIGIN := &"target_path_origin"
## Entity the cached path pursues, or null for a last-known-tile search.
## A different (or null) target invalidates the cached path.
const TARGET_PATH_TARGET := &"target_path_target"
## Tile the agent is currently walking to for non-combat movement
## (patrol points, desired items), and whether one is set. Set by picker
## tasks, consumed and cleared on arrival by the destination step task.
const DESTINATION_ORIGIN := &"destination_origin"
const HAS_DESTINATION := &"has_destination"
## Remaining tiles of the destination step task's cached path, in walk
## order, with the destination tile it was planned for. Reused while the
## destination is unchanged and the next step stays legal; cleared on
## arrival, destination change, or a failed move.
const DESTINATION_PATH := &"destination_path"
const DESTINATION_PATH_ORIGIN := &"destination_path_origin"
## Ticks left before an unreachable destination is retried, mirroring
## [constant TARGET_PATH_FAIL_TICKS] for pursuits.
const DESTINATION_PATH_FAIL_TICKS := &"destination_path_fail_ticks"
## Kin entity a sees-kin-under-attack condition found being attacked, and
## the adjacent enemy found attacking it. [JoinFight] consumes the pair;
## both are revalidated there since a tick may intervene afterwards.
const JOIN_VICTIM := &"join_victim"
const JOIN_ATTACKER := &"join_attacker"
## Current routine phase name (e.g. patrol/gather/door/rest/wait), seeded
## from the brain's start phase on the first tick and changed only by
## routine advance tasks. Phase branches in a tree guard on it, so a
## higher-priority interruption (flee/combat) can resume the routine later.
const ROUTINE_PHASE := &"routine_phase"
## Ticks counted inside the current routine phase by advance-after tasks.
const ROUTINE_PHASE_TICKS := &"routine_phase_ticks"
const ROUTINE_PHASE_TICKS_PHASE := &"routine_phase_ticks_phase"
## Ticks of waiting left in a routine wait phase.
const ROUTINE_WAIT_LEFT := &"routine_wait_left"
## Resolved patrol-circuit tiles (Array[Vector2i]), the circuit id they
## belong to, and the next point index. Laps completed and the door entry
## side live on [BrainComponent] members instead: both are written inside
## subtrees and read at root scope, and subtree blackboard writes are not
## visible to the parent scope.
const CIRCUIT_POINTS := &"circuit_points"
const CIRCUIT_ID := &"circuit_id"
const CIRCUIT_INDEX := &"circuit_index"
## Ticks left in the step-toward-target task's failed-plan cooldown: while
## positive near the failed goal tile, the task waits instead of rerunning
## a full-board A* search that just proved unreachable (surrounded or
## walled-off chasers otherwise repaid the search limit every turn).
const TARGET_PATH_FAIL_TICKS := &"target_path_fail_ticks"
