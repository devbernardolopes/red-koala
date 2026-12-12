class_name ClassData
extends BaseData

@export var distribution: Array[AbilityData] = []
## Hit points over levels: DiceProgression.base at level 1, then one dice
## roll per level-up plus the Constitution modifier.
@export var hp_progression: DiceProgression = null
## Mana over levels, like hp_progression but with the Wisdom modifier.
## Null (or no dice and no fixed bonus) means no mana gain on level-up.
@export var mana_progression: DiceProgression = null
## Not implemented yet. Resistances and properties that an entity of this
## class acquires at certain levels.
@export var feats: Array[FeatData] = []
## Skills an entity of this class starts with.
@export var skills: Array[ClassSkillData] = []
#@export var base_abilities: Array[]
