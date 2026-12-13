class_name PropertyData
extends BaseData

## How much this property raises the holder's challenge rating power as a
## fraction (0.1 = +10 percent). Negative values make the holder weaker.
## Properties already priced elsewhere (e.g. quickness is in speed) stay 0.
@export_range(-0.5, 1.0, 0.01) var power_bonus: float = 0.0
@export var visual: Texture2D = null
## Other properties that this property grants immunity.
@export var immunities: Array[PropertyData] = []
