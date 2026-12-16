class_name LoadoutEntry
extends Resource

## One editor-authored starting item for an entity's [member Entity.loadout]:
## a scene to instantiate (once per [member quantity]) with per-instance
## overrides applied by [method Entity.materialize_loadout]. The overrides
## are only written onto the fresh instance; the entry resource itself is
## never mutated at runtime.

## Scene whose root is an [Item] to instantiate for each copy.
@export var scene: PackedScene = null
## Optional data override applied to each instance after instantiation,
## before it enters the tree. This is how a generic container scene such
## as the glass flask receives its liquid: the flask's data is its content.
@export var item_data: ItemData = null
## How many individual (stackable) items to instantiate.
@export_range(1, 1000, 1) var quantity: int = 1
@export var mystic_modifier: Helper.MysticModifier = Helper.MysticModifier.NONE
## Enchantment level written onto each instance, clamped to 0 or more as
## on [member Item.enchantment_level].
@export var enchantment_level: int = 0:
	set(value):
		enchantment_level = maxi(0, value)
@export var damage_element_override: ResistanceData = null
## Whether the item's mystic modifier starts revealed to the party.
@export var identified: bool = false
## Whether the item starts equipped. Equipped items remain revealed
## regardless of [member identified].
@export var equipped: bool = false
## Explicit equipment slot(s) to equip into. Empty means the first
## compatible slot chosen by [method Entity.equip]; items that require
## all of their slots occupy every candidate slot as usual.
@export var slots: Array[AnatomyData] = []
