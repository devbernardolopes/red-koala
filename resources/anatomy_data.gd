class_name AnatomyData
extends BaseData

@export var side: Helper.AnatomySide = Helper.AnatomySide.CENTER
@export var position: Helper.AnatomyPosition = Helper.AnatomyPosition.CENTER
@export var material: MaterialData = null
@export var equipped_offset: Vector2 = Vector2.ZERO
## Local render priority for an item occupying this body part. Negative values
## render behind the entity; non-negative values render over it.
@export var draw_order: int = 0
## Whether equipped items in this slot render on the entity.
@export var draw_equipped_item_visual: bool = true
## Allows a slot to hold multiple equipped item nodes. Equipping a matching
## inventory stack replaces the slot contents with that stack.
@export var allow_multiple_of_the_same: bool = false
## This slot can supply compatible projectiles to equipped launchers.
@export var holds_projectiles: bool = false
@export var auto_take_and_equip_last_equipped: bool = false
@export var can_take_items: bool = false
@export var can_throw_items: bool = false
@export var can_see: bool = false
@export var can_hear: bool = false
@export var can_speak: bool = false
@export var can_drink: bool = false
@export var can_eat: bool = false
@export var can_be_confused: bool = false
@export var can_be_charmed: bool = false
