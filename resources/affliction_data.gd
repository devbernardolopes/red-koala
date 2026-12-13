class_name AfflictionData
extends BaseData

@export var visual: Texture2D = null
@export var accent_color: Color = Color.WHITE
## Only a condition if not empty/null.
@export var requires: Array[AnatomyData] = []
## If the entity has any of these immunities then it can't be afflicted.
@export var immunities: Array[ResistanceData] = []
## Consequences rolled after every action of an afflicted entity.
## See [class AfflictionSymptom].
@export var symptoms: Array[AfflictionSymptom] = []
