class_name BrainBlackboard
extends RefCounted

## Blackboard keys shared between [BrainComponent] and the behavior tree tasks.
##
## [BrainComponent] fills the dependency keys before every tick; tasks own the
## target keys. Keeping the names in one place avoids typos across resources.

const ACTIONS := &"actions"
const PERCEPTION := &"perception"
const BOARD := &"board"

## Array[Entity], refreshed before every tick.
const VISIBLE_HOSTILES := &"visible_hostiles"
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
## Ticks left in the step-toward-target task's failed-plan cooldown: while
## positive near the failed goal tile, the task waits instead of rerunning
## a full-board A* search that just proved unreachable (surrounded or
## walled-off chasers otherwise repaid the search limit every turn).
const TARGET_PATH_FAIL_TICKS := &"target_path_fail_ticks"
