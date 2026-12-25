class_name Helper
extends Node

enum DiceAdvantage {
	DISADVANTAGE = -1,
	NONE = 0,
	ADVANTAGE = 1,
}

enum AnatomySide {
	LEFT = -1, 
	CENTER = 0,
	RIGHT = 1, 
}

enum AnatomyPosition {
	BACK = -1, 
	CENTER = 0,
	FRONT = 1, 
}

enum MysticModifier {
	CURSED = -1,
	NONE = 0,
	BLESSED = 1,
}

enum SkillCategory {
	DEFENSIVE = 1,
	OFFENSIVE = 2,
	MYSTICAL = 3,
	UTILITY = 4,
}

enum ElementType {
	GOAL = 1,
	CRATE = 2,
	WALL = 3,
	ENTITY = 4,
}

enum EntityTeam {
	NEUTRAL = 1,
	FRIEND = 2,
	FOE = 3,
}

## Eight logical directions. Visuals only distinguish their horizontal side.
enum Facing {
	NORTH,
	NORTH_EAST,
	EAST,
	SOUTH_EAST,
	SOUTH,
	SOUTH_WEST,
	WEST,
	NORTH_WEST,
}

enum StairsDirection {
	UP = 0,
	DOWN = 1,
}

## Only DIRECTION will overlay the available 8 adjacent tiles around the entity.
enum SpellTarget {
	SELF = 0,
	AREA = 1,
	DIRECTION = 2,
}

## Shape of an area effect around its centre cell (see
## [method Board.area_cells]). SQUARE measures by Chebyshev distance (the
## same square metric as field of view); CIRCLE by centre-to-centre
## Euclidean distance.
enum AreaShape {
	SQUARE = 0,
	CIRCLE = 1,
}

enum MoveMode {
	WALK = 1,
	FLY = 2,
	PHASE = 3,
}

const LENGTH: int = 64
@warning_ignore("integer_division")
const HALF_LENGTH: int = LENGTH / 2
@warning_ignore("integer_division")
const QUARTER_LENGTH: int = HALF_LENGTH / 2
const MARGIN_1: int = 2
@warning_ignore("integer_division")
const MARGIN_2: int = LENGTH / 4
const RADIAL_LIGHT = preload("res://resources/lights/radial_light.tres")

const EQUIPPED_OFFSET_RIGHT: Vector2 = Vector2(QUARTER_LENGTH, 0.0)
const EQUIPPED_OFFSET_LEFT: Vector2 = Vector2(-QUARTER_LENGTH, 0.0)

#region SOUNDS
## Crate on goal.
const FORCE_FIELD_001 = preload("uid://bjav7rlibej4q")
## Door revealed.
const IMPACT_BELL_HEAVY_001 = preload("uid://233in7fel5ws")
## Teleport.
const LASER_LARGE_004 = preload("uid://bojat5bcaoa58")
## Study book.
const BOOK_FLIP_1 = preload("uid://bw0oje7mcxbyx")
## Non-explosive projectile fired/shot.
const CHOP = preload("uid://cvttwo26slgy5")
## Close door.
const DOOR_CLOSE_4 = preload("uid://bbufbm0gk5vlq")
## Open door.
const DOOR_OPEN_1 = preload("uid://bd7623yoxlgcn")
## Lock door.
const DOOR_CLOSE_2 = preload("uid://u6tmwmaiqtyu")
## Unlock door.
const BELT_HANDLE_2 = preload("uid://c7fyw0fnfmiej")
## Take gold coins.
#const CLOTH_BELT_2 = preload("uid://dcvk02bcrj6pc")
const HANDLE_COINS = preload("uid://byasitloqqko")
## Take in general.
const DRAW_KNIFE_3 = preload("uid://drbh2cih0b6xm")
## Equip in general.
const CLOTH_3 = preload("uid://iffcj53egh1h")
## Unequip in general.
const HANDLE_SMALL_LEATHER_2 = preload("uid://baccq1nhkhq66")
## UNUSED
const FORCE_FIELD_004 = preload("uid://8m1bpnplk48q")
## Drink.
const SLIME_000 = preload("uid://xfnp6003n0n6")

#endregion

#region MUSICS
const FOREBODING_THEME = preload("uid://bvidkrp2c22ub")

#endregion

#region ITEMS
#const TORCH = preload("uid://tcihe7kj34wp")
#const SWORD = preload("uid://fgb6up4u4dbg")
#const GOLD = preload("uid://ciij5gesrk4xp")

#endregion

#region CORPSES
const HUMANOID_CORPSE = preload("uid://bslwnv8q4raki")

#endregion

## Experience thresholds by level (key = level, value = XP):
## LEVEL_CHART[L] = 50 * L * (L - 1), so a level needs 100 * L XP —
## ten kills of an equal-CR monster. Retune by changing the leading 50
## (and regenerating the literals below).
const LEVEL_CHART: Dictionary = {
	1: 0,
	2: 100,
	3: 300,
	4: 600,
	5: 1000,
	6: 1500,
	7: 2100,
	8: 2800,
	9: 3600,
	10: 4500,
	11: 5500,
	12: 6600,
	13: 7800,
	14: 9100,
	15: 10500,
	16: 12000,
	17: 13600,
	18: 15300,
	19: 17100,
	20: 19000,
	21: 21000,
	22: 23100,
	23: 25300,
	24: 27600,
	25: 30000,
	26: 32500,
	27: 35100,
	28: 37800,
	29: 40600,
	30: 43500,
	31: 46500,
	32: 49600,
	33: 52800,
	34: 56100,
	35: 59500,
	36: 63000,
	37: 66600,
	38: 70300,
	39: 74100,
	40: 78000,
}

const LIQUID_COLOR: Dictionary = {
	"Indigo" : Color.INDIGO,
	"Green" : Color.GREEN_YELLOW,
	"Golden" : Color.GOLD,
}


## Highest level whose threshold in [constant LEVEL_CHART] is at most
## [param xp]. Never exceeds the chart's maximum level.
static func level_for_xp(xp: int) -> int:
	var best: int = 1
	for level: int in LEVEL_CHART:
		if LEVEL_CHART[level] <= xp and level > best:
			best = level
	return best


## Whether [param a] considers [param b] an enemy, by effective team
## (see [method Entity.get_effective_team]). Neutral entities never
## initiate hostilities, but they can still be attacked by a foe.
static func are_hostile(a: Entity, b: Entity) -> bool:
	if not a or not b or a == b:
		return false
	var a_team: EntityTeam = a.get_effective_team()
	var b_team: EntityTeam = b.get_effective_team()
	return ((a_team == EntityTeam.FOE and b_team == EntityTeam.FRIEND)
			or (a_team == EntityTeam.FRIEND and b_team == EntityTeam.FOE))


static func facing_from_direction(direction: Vector2i) -> Facing:
	var dir: Vector2i = Vector2i(signi(direction.x), signi(direction.y))
	match dir:
		Vector2i.UP:
			return Facing.NORTH
		Vector2i(1, -1):
			return Facing.NORTH_EAST
		Vector2i.RIGHT:
			return Facing.EAST
		Vector2i(1, 1):
			return Facing.SOUTH_EAST
		Vector2i.DOWN:
			return Facing.SOUTH
		Vector2i(-1, 1):
			return Facing.SOUTH_WEST
		Vector2i.LEFT:
			return Facing.WEST
		_:
			return Facing.NORTH_WEST


## The step direction for a [enum Facing], inverse of
## [method facing_from_direction].
static func direction_from_facing(facing: Facing) -> Vector2i:
	match facing:
		Facing.NORTH:
			return Vector2i.UP
		Facing.NORTH_EAST:
			return Vector2i(1, -1)
		Facing.EAST:
			return Vector2i.RIGHT
		Facing.SOUTH_EAST:
			return Vector2i(1, 1)
		Facing.SOUTH:
			return Vector2i.DOWN
		Facing.SOUTH_WEST:
			return Vector2i(-1, 1)
		Facing.WEST:
			return Vector2i.LEFT
		_:
			return Vector2i(-1, -1)


static func has_property(target: Node, property: String) -> bool:
	if not target:
		return false
	var _properties: Array[Dictionary] = target.get_property_list()
	if not _properties or _properties.is_empty():
		return false
	for i in _properties.size():
		var _p = _properties[i].get("name")
		if _p and _p is String:
			if _p == property:
				return true
	return false


static func find_control(_parent: Node, _class_name: String, _name: StringName = &"") -> Node:
	if not _parent:
		print("not _parent")
		return null
	if not _class_name:
		print("not _class_name")
		return null
	for child: Node in _parent.find_children("*"):
		# Try to match by the built-in class name first, then by the 
		# user-authored class_name.
		# TODO: I don't know if this is bug-prone! Must review in the future.
		if child.get_class() == _class_name:
			if _name:
				if child.name == _name:
					return child
			else:
				return child
		var _script = child.get_script()
		if _script:
			var _global_name = _script.get_global_name()
			if _global_name:
				if _global_name == _class_name:
					if _name:
						if child.name == _name:
							return child
					else:
						return child
	return null
