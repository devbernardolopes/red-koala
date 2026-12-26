class_name PropertyData
extends BaseData

## How much this property raises the holder's challenge rating power as a
## fraction (0.1 = +10 percent). Negative values make the holder weaker.
## Properties already priced elsewhere (e.g. quickness is in speed) stay 0.
@export_range(-0.5, 1.0, 0.01) var power_bonus: float = 0.0
@export var visual: Texture2D = null
## World-space icon shown above the entity while a transient effect grants
## this property, with its turns remaining in the icon's corner. Null (the
## default) shows no overlay. Distinct from [member visual], which the HUD
## and panels use.
@export var overlay_visual: Texture2D = null
## Other properties that this property grants immunity.
@export var immunities: Array[PropertyData] = []
## Anatomy flag (an AnatomyData bool such as &"can_be_confused") at least one
## body part must have for this property to take effect. Empty = no requirement.
@export var required_anatomy_flag: StringName = &""
## Label shown when [member required_anatomy_flag] is unmet. Empty falls back
## to "NO EFFECT".
@export var missing_anatomy_label: String = ""
