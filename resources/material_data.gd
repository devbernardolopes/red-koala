class_name MaterialData
extends BaseData

@export var flammable: bool = false
## Per-damage-kind modifiers against this material, keyed by
## [DamageData] or [ResistanceData] id, with the sign convention of
## [ResistanceEntry] (positive resists, negative is weakness, 100 is
## immune). Scales terrain damage like [method Entity.take_typed_damage].
@export var damage_modifiers: Dictionary[StringName, int] = {}
## ResistanceData here is being used as a synonym for elemental damage.
@export var weakness: Array[ResistanceData] = []
