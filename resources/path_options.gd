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
## Treat terrain that is harmful to the mover as impassable.
var avoid_harmful: bool = false
## Return the closest reachable tile when the destination cannot be reached.
var allow_partial: bool = false
