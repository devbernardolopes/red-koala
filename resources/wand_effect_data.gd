class_name WandEffectData
extends BaseData

@export var mystic_modifier: Helper.MysticModifier = Helper.MysticModifier.NONE
@export var damage_type: DamageData = null
@export var damage_element: ResistanceData = null
@export var target_kind: Helper.SpellTarget = Helper.SpellTarget.SELF
## Range in tiles.
@export var min_range: int = 1
## Range in tiles.
@export var max_range: int = 1
@export var dice: int = 1
@export var sides: int = 2
## Duration in turns.
@export var duration: int = 0
