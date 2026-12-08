class_name RaceData
extends BaseData

@export var body: Array[AnatomyData] = []
@export var corpse_visual: PackedScene = null
@export var resistances: Array[ResistanceEntry] = []
## Starting scores for abilities of an entity of this race at level 1.
@export var base_abilities: Array[AbilityScoreData] = []
@export var base_weight: float = 60.0
@export var base_speed: float = 5.0
