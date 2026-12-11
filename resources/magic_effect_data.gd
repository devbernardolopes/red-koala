class_name MagicEffectData
extends BaseData

enum Kind { NONE, HEALING, TELEPORT, DAMAGE }

@export var target_kind: Helper.SpellTarget = Helper.SpellTarget.SELF
## Range in tiles for this effect.
## If [member target_kind] is SELF, then it doesn't matter.
## If [member target_kind] is AREA, then it will be a square of length between
## [member min_range] and [member max_range] in tiles with the
## caster as its center.
## If [member target_kind] is DIRECTION, then it will be a line of length
## between [member min_range] and [member max_range] in tiles with
## the caster as its origin.
@export var min_range: int = 0
## Maximum range in tiles. See [member min_range] for what range means
## per [member target_kind].
@export var max_range: int = 0
## Both [member dice] and [member sides] can be used to represent damage
## taken or hit points recovered.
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


func get_kind(fallback_damage_type: DamageData = null) -> Kind:
	var is_healing: bool = healing_effect
	var is_teleport: bool = teleport_item or teleport_entity
	var is_damage: bool = (
			(damage_type != null or fallback_damage_type != null)
			and dice > 0 and sides > 0)
	var condition_count: int = 0
	if is_healing:
		condition_count += 1
	if is_teleport:
		condition_count += 1
	if is_damage:
		condition_count += 1
	if condition_count > 1:
		push_warning(
				"Magic effect %s (%s) matches multiple kinds; using precedence."
				% [String(id), resource_path])
	if is_healing:
		return Kind.HEALING
	if is_teleport:
		return Kind.TELEPORT
	if is_damage:
		return Kind.DAMAGE
	return Kind.NONE


func get_target_kind() -> Helper.SpellTarget:
	if healing_effect:
		return Helper.SpellTarget.SELF
	return target_kind


func roll() -> int:
	if dice <= 0 or sides <= 0:
		return 0
	var total: int = 0
	for _die: int in dice:
		total += randi_range(1, sides)
	return total


func roll_range() -> int:
	var rolled: int = randi_range(
			mini(min_range, max_range), maxi(min_range, max_range))
	return maxi(0, rolled)
