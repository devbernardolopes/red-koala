class_name PathOptions
extends Resource

## Options for [method Board.find_path] and [method Board.find_path_to_adjacent].
## A null options argument means "all defaults".

## A non-empty set limits route tiles to that knowledge.
var known_tiles: Dictionary[Vector2i, bool] = {}
## Last-seen blockers per tile, as a bitmask of [enum Helper.MoveMode].
var known_blocked_modes: Dictionary[Vector2i, int] = {}
## Tiles whose current board occupancy is known (they bypass known_blocked_modes).
var visible_tiles: Dictionary[Vector2i, bool] = {}
## When true, tiles outside [member visible_tiles] are planned from
## [member known_blocked_modes] alone, even when that dictionary is empty: a
## tile with no remembered blocker is assumed open instead of consulting the
## real board. Used for blind movers, so planning cannot leak unseen tiles.
var memory_only: bool = false
## Instance IDs of invisible entities the mover cannot perceive. They do not
## block pathfinding, so planning a route cannot reveal their positions.
var unseen_invisible_blockers: Dictionary[int, bool] = {}
## Treat terrain that is harmful to the mover as impassable.
var avoid_harmful: bool = false
## Treat elements that ask to be avoided (see [method Base.is_avoided_by_pathing])
## as impassable, e.g. teleport pads. Only meaningful for an Entity mover.
var avoid_path_elements: bool = false
## When true, an avoided element may still be entered if its tile is the
## destination of [method Board.find_path]. Ignored by find_path_to_adjacent,
## whose stop tile is not the target.
var exempt_destination: bool = true
## Return the closest reachable tile when the destination cannot be reached.
var allow_partial: bool = false
