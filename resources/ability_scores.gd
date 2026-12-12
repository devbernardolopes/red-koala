@tool
class_name AbilityScores
extends Resource

## The six ability scores as plain values. Used for race caps, entity base
## scores and per-instance adjustments. All values default to 0 so a
## forgotten value is loud instead of silently looking like a real score:
## a race cap of 0 means "no cap" (see Entity._update_abilities).

const CODES: Array[StringName] = [&"STR", &"DEX", &"CON", &"INT", &"WIS", &"CHA"]
const HARD_MAX: int = 30

@export var strength: int = 0
@export var dexterity: int = 0
@export var constitution: int = 0
@export var intelligence: int = 0
@export var wisdom: int = 0
@export var charisma: int = 0


func get_score(code: StringName) -> int:
	match code:
		&"STR":
			return strength
		&"DEX":
			return dexterity
		&"CON":
			return constitution
		&"INT":
			return intelligence
		&"WIS":
			return wisdom
		&"CHA":
			return charisma
	push_warning("Unknown ability code: %s" % code)
	return 0


func set_score(code: StringName, value: int) -> void:
	match code:
		&"STR":
			strength = value
		&"DEX":
			dexterity = value
		&"CON":
			constitution = value
		&"INT":
			intelligence = value
		&"WIS":
			wisdom = value
		&"CHA":
			charisma = value
		_:
			push_warning("Unknown ability code: %s" % code)
