class_name WandEffectData
extends BaseData

@export var mystic_modifier: Helper.MysticModifier = Helper.MysticModifier.NONE
@export var target_kind: Helper.SpellTarget = Helper.SpellTarget.SELF
## Minimum range in tiles.
@export var min_range: int = 0
## Maximum range in tiles.
@export var max_range: int = 0
@export var dice: int = 0
@export var sides: int = 0
## Duration of this effect in turns.
@export var duration: int = 0
@export_category("Damage")
@export var damage_type: DamageData = null
@export var damage_element: ResistanceData = null
@export_category("Utility")
@export var healing_effect: bool = false
@export var teleport_item: bool = false
@export var teleport_entity: bool = false
@export_category("Transient")
@export var transients: Array[TransientEffectData] = []
