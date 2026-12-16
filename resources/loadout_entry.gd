class_name LoadoutEntry
extends Resource

## One editor-authored starting item for an entity's [member Entity.loadout]:
## a scene to instantiate (once per copy in the rolled quantity range, or
## once with that quantity on the item when it is stackable) with
## per-instance overrides applied by [method Entity.materialize_loadout].
## The overrides are only written onto the fresh instance; the entry
## resource itself is never mutated at runtime, so entries shared through
## a [ClassData] roll independently for each entity.
##
## An entry with [member alternatives] is a choice group instead: exactly
## one alternative is picked at random when the loadout materializes and
## is materialized in this entry's place, with its own scene, quantity
## range and overrides. Alternatives may themselves hold alternatives.

## Scene whose root is an [Item] to instantiate for each copy. Ignored
## (with a warning) while [member alternatives] is non-empty.
@export var scene: PackedScene = null
## Optional data override applied to each instance after instantiation,
## before it enters the tree. This is how a generic container scene such
## as the glass flask receives its liquid: the flask's data is its content.
@export var item_data: ItemData = null
## Choice group: when non-empty, one alternative is picked uniformly at
## random at materialize time and materialized instead of this entry, so
## only one of the authored items is granted. Alternatives with no scene
## (directly or through their own alternatives) are skipped.
@export var alternatives: Array[LoadoutEntry] = []
## Lowest number of copies to grant, rolled uniformly against
## [member max_quantity] per materialized entity: one node per copy, or a
## single stack node with this quantity when the item is stackable.
## Setting either bound keeps [member min_quantity] at or below
## [member max_quantity].
@export_range(1, 1000, 1) var min_quantity: int = 1:
	set(value):
		min_quantity = clampi(value, 1, 1000)
		if min_quantity > max_quantity:
			max_quantity = min_quantity
## Highest number of copies to grant. Equal to [member min_quantity] for a
## fixed quantity.
@export_range(1, 1000, 1) var max_quantity: int = 1:
	set(value):
		max_quantity = clampi(value, 1, 1000)
		if max_quantity < min_quantity:
			min_quantity = max_quantity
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
