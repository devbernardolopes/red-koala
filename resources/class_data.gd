class_name ClassData
extends BaseData

@export var distribution: Array[AbilityData] = []
## Abilities this class is proficient in saving throws with (see
## [method Entity.get_save_bonus]).
@export var save_proficiencies: Array[AbilityData] = []
## Hit points over levels: DiceProgression.base at level 1, then one dice
## roll per level-up plus the Constitution modifier.
@export var hp_progression: DiceProgression = null
## Mana over levels, like hp_progression but with the Wisdom modifier.
## Null (or no dice and no fixed bonus) means no mana gain on level-up.
@export var mana_progression: DiceProgression = null
## Resistances and properties that an entity of this class holds while its
## level is at least each feat's [member FeatData.level] (see
## [method Entity.get_unlocked_feats]). Classless entities are unaffected.
@export var feats: Array[FeatData] = []
## Skills an entity of this class starts with.
@export var skills: Array[ClassSkillData] = []
## Starting items every entity of this class is granted, materialized by
## [method Entity.materialize_loadout] before the entity's own
## [member Entity.loadout] entries, so the entity's entries win contested
## equip slots. The entries are shared by every entity of the class and
## are never mutated at runtime: quantity rolls and choice picks are made
## per entity.
@export var loadout: Array[LoadoutEntry] = []
## Spells every entity of this class starts knowing, merged without
## duplicates into the entity's effective spell list (see
## [method Entity.get_effective_known_spells]). Classless entities are
## unaffected.
@export var known_spells: Array[SpellData] = []
#@export var base_abilities: Array[]
