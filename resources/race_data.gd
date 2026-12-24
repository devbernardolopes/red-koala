class_name RaceData
extends BaseData

## Body shared by every entity of this race. An entity kind with its own
## body replaces this one.
@export var body: BodyData = null
@export var corpse_visual: PackedScene = null
## Natural talents (properties) for all entities of this race.
@export var talents: Array[PropertyData] = []
## Abilities this race is proficient in saving throws with (see
## [method Entity.get_save_bonus]).
@export var save_proficiencies: Array[AbilityData] = []
## Common shared resistances of this race. Entities can have their own set of
## resistances as well.
@export var resistances: Array[ResistanceEntry] = []
## TODO: Not implemented yet. Materials this race is vulnerable.
@export var vulnerabilities: Array[MaterialData] = []
## The maximum values of the abilities for this race. A value of 0 (or a
## missing resource) means no cap beyond [member AbilityScores.HARD_MAX].
@export var ability_caps: AbilityScores = null
@export var base_weight: float = 60.0
@export var base_speed: float = 5.0
## Flat natural armor of this race, added to armor class on top of any worn
## armor. Entity kinds can add [member EntityData.natural_armor_bonus].
@export var natural_armor: int = 0
## Innate attacks shared by this race, in order. An entity kind with its own
## non-empty list replaces this list. The first entry is the one used.
@export var natural_attacks: Array[NaturalAttackData] = []
