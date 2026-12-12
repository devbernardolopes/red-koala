## Not implemented yet. Feats are authored on classes but never granted or
## applied to entities.
class_name FeatData
extends BaseData

@export var level: int = 1
@export var resistance: ResistanceData = null
@export_range(-200, 100) var resistance_percent: int = 100
@export var property: PropertyData = null
