class_name AfflictionData
extends BaseData

## How much this affliction raises the attacker's challenge rating power
## as a fraction (0.1 = +10 percent), applied on top of the chance that
## the attacker lands it per attack action. Negative values make it weaker.
@export_range(-0.5, 1.0, 0.01) var power_bonus: float = 0.0
@export var visual: Texture2D = null
@export var accent_color: Color = Color.WHITE
## Only a condition if not empty/null.
@export var requires: Array[AnatomyData] = []
## If the entity has any of these immunities then it can't be afflicted.
@export var immunities: Array[ResistanceData] = []
## Consequences rolled after every action of an afflicted entity.
## See [class AfflictionSymptom].
@export var symptoms: Array[AfflictionSymptom] = []
