class_name RaceData
extends BaseData

@export var body_old: Array[AnatomyData] = []
@export var body: BodyData = null
@export var corpse_visual: PackedScene = null
## Natural talents (properties) for all entities of this race.
@export var talents: Array[PropertyData] = []
## Common shared resistances of this race. Entities can have their own set of
## resistances as well.
@export var resistances: Array[ResistanceEntry] = []
## TODO: Not implemented yet! Don't forget!!!
## Materials this race is vulnerable.
@export var vulnerabilities: Array[MaterialData] = []
## The maximum values of the abilities for this race. A value of 0 (or a
## missing resource) means no cap beyond [member AbilityScores.HARD_MAX].
@export var ability_caps: AbilityScores = null
@export var base_weight: float = 60.0
@export var base_speed: float = 5.0
@export var base_defense: int = 10
