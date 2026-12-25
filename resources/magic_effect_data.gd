class_name MagicEffectData
extends Resource

enum Kind { NONE, HEALING, TELEPORT, DAMAGE, TRANSIENT }

## What this effect does, authored explicitly. Only the fields for the
## chosen kind are shown in the inspector (see [_validate_property]), and
## [method validate] reports combinations that cannot work.
@export var kind: Kind = Kind.NONE:
	set(value):
		kind = value
		notify_property_list_changed()
@export var target_kind: Helper.SpellTarget = Helper.SpellTarget.SELF:
	set(value):
		target_kind = value
		notify_property_list_changed()
## Range in tiles for this effect.
## If [member target_kind] is SELF, then it doesn't matter.
## If [member target_kind] is AREA, then [member max_range] is the casting
## range to the blast centre ([member min_range] is ignored) and the blast
## covers [member area_radius] tiles around that centre (see
## [method Board.area_cells]).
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
## Flat amount added once after the dice are rolled, for damage and
## healing alike. A bonus without dice rolls as just the bonus.
@export var bonus: int = 0
## Duration of this effect in turns.
@export var duration: int = 0
@export_category("Damage")
@export var damage_type: DamageData = null
@export var damage_element: ResistanceData = null
@export_category("Utility")
## Only applies when [member kind] is TELEPORT.
@export var teleport_item: bool = false
## Only applies when [member kind] is TELEPORT.
@export var teleport_entity: bool = false
## Whether a projectile flying this effect is reflected back along its
## incoming line when it stops at a reflective element or terrain, or hits
## an entity with the reflection property, instead of applying its damage
## there. Only DAMAGE effects reaching a target by projectile flight can
## reflect; any other kind or target is a config error (see [method validate]).
@export var reflectable: bool = false
@export_category("Transient")
## Volatiles this effect may leave on cells its path crosses, rolled
## per traversed cell after that cell's interaction triggers. Only
## DAMAGE effects have a path; set on other kinds is a config error
## (see [method validate]).
@export var path_volatiles: Array[VolatileSpawn] = []
@export var transients: Array[TransientEffectData] = []
## Saving-throw ability the target rolls when a TRANSIENT effect lands,
## before its transients apply. Empty (the default) means the effect
## auto-hits, as before. Area DAMAGE uses [member save_ability] instead.
@export var transient_save_ability: StringName = &""
@export_category("Area")
## Only applies when [member target_kind] is AREA: blast radius in tiles
## around the centre and its shape (see [member Helper.AreaShape]).
@export_range(0, 20) var area_radius: int = 0
@export var area_shape: Helper.AreaShape = Helper.AreaShape.SQUARE
## Ability targeted entities save with against area damage (see
## [method Combat.roll_saving_throw]); success takes half damage.
@export var save_ability: StringName = &"DEX"
## Authored DC base for wand effects: the wand DC is this plus the
## wielder's proficiency bonus (see [method Combat.wand_save_dc]). 0 lets
## the DC derive from the caster like a spell's.
@export var save_dc_base: int = 0


func get_kind() -> Kind:
	return kind


func get_target_kind() -> Helper.SpellTarget:
	if kind == Kind.HEALING:
		return Helper.SpellTarget.SELF
	return target_kind


## Authoring errors for this effect, as readable strings; empty means the
## effect can work. For DAMAGE, the damage type may come from
## [member damage_type] or from [param fallback_damage_type] (the owning
## spell's type). A damage type on a HEALING or TELEPORT effect is reported
## but does not stop the effect from being used. A TRANSIENT effect needs
## at least one entry in [member transients] and a SELF or DIRECTION
## target; [member path_volatiles] on any non-DAMAGE kind is reported
## below.
func validate(fallback_damage_type: DamageData = null) -> PackedStringArray:
	var errors: PackedStringArray = []
	match kind:
		Kind.DAMAGE:
			if not _has_rollable_amount():
				errors.append("DAMAGE effect needs dice and sides greater than 0.")
			if not damage_type and not fallback_damage_type:
				errors.append(
						"DAMAGE effect needs a damage type or a fallback damage type.")
		Kind.HEALING:
			if not _has_rollable_amount():
				errors.append("HEALING effect needs dice and sides greater than 0.")
			if damage_type:
				errors.append("HEALING effect should not have a damage type set.")
		Kind.TELEPORT:
			if not teleport_item and not teleport_entity:
				errors.append(
						"TELEPORT effect needs teleport_item and/or teleport_entity.")
			if damage_type:
				errors.append("TELEPORT effect should not have a damage type set.")
		Kind.TRANSIENT:
			if transients.is_empty():
				errors.append(
						"TRANSIENT effect needs at least one transient effect.")
			var transient_target: Helper.SpellTarget = get_target_kind()
			if (transient_target != Helper.SpellTarget.SELF
					and transient_target != Helper.SpellTarget.DIRECTION):
				errors.append(
						"TRANSIENT effect must target SELF or DIRECTION.")
			if (transient_save_ability != &""
					and not AbilityScores.CODES.has(transient_save_ability)):
				errors.append(
						"TRANSIENT save ability '%s' is not an ability code."
						% transient_save_ability)
	if target_kind == Helper.SpellTarget.AREA:
		if kind != Kind.DAMAGE:
			errors.append("AREA effects must be DAMAGE effects.")
		if not AbilityScores.CODES.has(save_ability):
			errors.append(
					"AREA save ability '%s' is not an ability code." % save_ability)
		if area_radius < 0:
			errors.append("AREA radius cannot be negative.")
	if reflectable and (kind != Kind.DAMAGE
			or get_target_kind() != Helper.SpellTarget.DIRECTION):
		errors.append(
				"reflectable needs a DAMAGE effect with DIRECTION target.")
	if not path_volatiles.is_empty() and kind != Kind.DAMAGE:
		errors.append(
				"path_volatiles needs a DAMAGE effect (only damage has a path).")
	for spawn_entry: VolatileSpawn in path_volatiles:
		if spawn_entry:
			for spawn_error: String in spawn_entry.validate():
				errors.append(spawn_error)
	return errors


## Hides inspector fields that cannot apply to the current kind or target:
## damage fields only for DAMAGE, teleport flags only for TELEPORT,
## dice/sides/bonus for DAMAGE and HEALING, and ranges unless the effective
## target is not SELF. Runtime rules are [method validate]'s job.
func _validate_property(property: Dictionary) -> void:
	var property_name: StringName = StringName(property["name"])
	var usage: int = int(property["usage"])
	var hide_in_editor: bool = false
	if property_name == &"damage_type" or property_name == &"damage_element":
		hide_in_editor = kind != Kind.DAMAGE
	elif property_name == &"teleport_item" or property_name == &"teleport_entity":
		hide_in_editor = kind != Kind.TELEPORT
	elif (property_name == &"dice" or property_name == &"sides"
			or property_name == &"bonus"):
		hide_in_editor = kind != Kind.DAMAGE and kind != Kind.HEALING
	elif property_name == &"reflectable":
		hide_in_editor = (kind != Kind.DAMAGE
				or get_target_kind() != Helper.SpellTarget.DIRECTION)
	elif property_name == &"path_volatiles":
		hide_in_editor = kind != Kind.DAMAGE
	elif property_name == &"transient_save_ability":
		hide_in_editor = kind != Kind.TRANSIENT
	elif property_name == &"min_range" or property_name == &"max_range":
		hide_in_editor = get_target_kind() == Helper.SpellTarget.SELF
	elif (property_name == &"area_radius" or property_name == &"area_shape"
			or property_name == &"save_ability"
			or property_name == &"save_dc_base"):
		hide_in_editor = target_kind != Helper.SpellTarget.AREA
	if hide_in_editor:
		property["usage"] = usage & ~PROPERTY_USAGE_EDITOR


## Whether [method roll] can produce an amount: usable dice, or a flat
## bonus on its own.
func _has_rollable_amount() -> bool:
	return (dice > 0 and sides > 0) or bonus != 0


## The lowest amount [method roll] can produce.
func min_roll() -> int:
	if dice > 0 and sides > 0:
		return dice + bonus
	return bonus


## The highest amount [method roll] can produce.
func max_roll() -> int:
	if dice > 0 and sides > 0:
		return dice * sides + bonus
	return bonus


func roll() -> int:
	if dice <= 0 or sides <= 0:
		return bonus
	return Dice.roll(dice, sides, bonus)


func roll_range() -> int:
	var rolled: int = randi_range(
			mini(min_range, max_range), maxi(min_range, max_range))
	return maxi(0, rolled)
