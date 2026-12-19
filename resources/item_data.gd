class_name ItemData
extends BaseData

## Weight always in kilograms (Kg).
@export var weight: float = 1.0
## The base reference value in gold pieces of this item.
@export var base_monetary_value: float = 1.0
## The raw matter amount of this item (used in crafting).
@export var essence: float = 1.0
## Whether identical copies can be represented by one [Item] node carrying a
## [member Item.quantity] greater than 1. All items stack by default, with
## or without authored quantity-tier visuals; an item whose script carries
## per-copy state that identity cannot capture (wands and their charges)
## overrides [method Item.is_stackable] instead. Set false on the data only
## for a genuinely unstackable kind.
@export var stackable: bool = true
@export var material: MaterialData = null
## Exactly where (bodypart) this item can be equipped.
@export var equipped_on: Array[AnatomyData] = []
## If true then this item occupies every bodypart in [param equipped_on] at
## once, and it can only be equipped when the entity has all of them. Anything
## already equipped there is displaced.
@export var requires_all_slots: bool = false
## Properties this item can grant to the entity when equipped.
@export var properties: Array[PropertyData] = []
## Resistances this item can grant to the entity when equipped.
@export var resistances: Array[ResistanceEntry] = []
## Not implemented yet. Weaknesses that can destroy this item.
@export var weaknesses: Array[ResistanceEntry] = []
## Abilities this item augments when enchanted.
## Only matters if [param can_be_enchanted] is true, [param max_enchantment] is 
## greater than 0, and [param enchantment_level] (from item.gd) is greater than 
## 0.
@export var abilities: Array[AbilityData] = []
## Not implemented yet. The value must be between 0.01 (rarest) and 1.00
## (commonest).
@export_range(0.01, 1.0, 0.01) var rarity: float = 1.0
## Not implemented yet. The value must be between 0.00 (destroyed) and 1.00
## (pristine, mint condition).
@export_range(0.0, 1.0, 0.01) var durability: float = 1.0
## Whether this item can be enchanted (see [Enchanting]).
@export var can_be_enchanted: bool = false
## Whether this item may carry a mystic modifier (cursed or blessed) at all.
## Currency and similar items set this false so scrolls never target them.
@export var can_have_mystic_modifier: bool = true
## Enchantment level above which each further level risks destroying the
## item (see [Enchanting.failure_chance]).
@export var max_enchantment: int = 5
## Speed gained per enchantment level while equipped.
@export var speed_per_enchantment: float = 0.0
