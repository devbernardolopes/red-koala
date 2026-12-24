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


## Scales [param amount] damage of kind [param kind_id] (a [DamageData] or
## [ResistanceData] id) by this material's modifier for that kind: 100 or
## more is immune (0 dealt), otherwise at least 1 damage lands. This is the
## one formula terrain structures and breakable objects share (see
## [method Board.damage_terrain_typed] and [method Base.damage_object_typed]).
func scale_damage(amount: int, kind_id: StringName) -> int:
	if amount <= 0 or kind_id == &"":
		return amount if amount > 0 else 0
	var modifier: int = clampi(damage_modifiers.get(kind_id, 0), -200, 100)
	if modifier >= 100:
		return 0
	return maxi(1, roundi(float(amount) * float(100 - modifier) / 100.0))
