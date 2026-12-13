class_name AfflictionSymptom
extends Resource

## One probabilistically triggered consequence of an affliction, checked
## after every action of the afflicted entity. When the roll succeeds every
## effect in [member effects] applies; if any of them did something, the
## journal shows [member journal_message] (playable entities only).

@export_range(0.01, 1.0, 0.01) var probability: float = 1.0
@export var effects: Array[SymptomEffect] = []
## Optional journal line. A single [code]%s[/code] is replaced with the
## afflicted entity's display name; empty falls back to a generic line.
@export var journal_message: String = ""
