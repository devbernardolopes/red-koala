## One class feat: a property and/or a resistance an entity of the class
## holds while its level is at least [member level]. Both fields may be set
## on the same feat; each is granted independently. Grants are derived
## from the current level (see [method Entity.get_unlocked_feats]), so they
## apply at once when an entity starts past the threshold and revoke when
## a level loss drops it back below. A confused Enchantment reading can
## strip either side at runtime (the property by id, the resistance by
## feat); item, added and transient grants of the same property or
## resistance are never touched by that loss.
class_name FeatData
extends Resource

@export var level: int = 1
@export var resistance: ResistanceData = null
## Percent added to [member resistance] while unlocked; sums with every
## other source and may be negative (a vulnerability).
@export_range(-200, 100) var resistance_percent: int = 100
@export var property: PropertyData = null
