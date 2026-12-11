class_name Spells
extends RefCounted

## Picks the authored effect of [param spell] that fits [param caster]:
## the one with the highest skill level value at or below the caster's raw
## skill value in the spell's school. A caster who knows no school counts
## as the minimum (Unskilled) value, as does a spell with no school.
## A caster below every authored level still gets the lowest authored
## effect, with a warning. Returns `null` when no usable effect exists.
static func get_effect(spell: SpellData, caster: Entity) -> SpellSkillLevel:
	if not spell:
		return null
	var caster_value: int = SkillProgression.min_value()
	if is_instance_valid(caster):
		caster_value = caster.get_skill_level(spell.school)
	var best: SpellSkillLevel = null
	var best_value: int = 0
	var lowest: SpellSkillLevel = null
	var lowest_value: int = 0
	for effect: SpellSkillLevel in spell.effects:
		if not effect or not effect.skill_level:
			continue
		var required_value: int = effect.skill_level.value
		if lowest == null or required_value < lowest_value:
			lowest = effect
			lowest_value = required_value
		if (required_value <= caster_value
				and (best == null or required_value > best_value)):
			best = effect
			best_value = required_value
	if best:
		return best
	if lowest:
		var spell_name: String = spell.name
		if spell_name.is_empty():
			spell_name = String(spell.id).replace("_", " ")
		if spell_name.is_empty():
			spell_name = "an unnamed spell"
		push_warning(
				"Spells.get_effect: caster is below every authored skill level"
				+ " for %s; using the lowest authored effect" % spell_name)
		return lowest
	return null


static func get_kind(spell: SpellData,
		effect: SpellSkillLevel) -> MagicEffectData.Kind:
	if not effect:
		return MagicEffectData.Kind.NONE
	var fallback_damage_type: DamageData = spell.damage_type if spell else null
	return effect.get_kind(fallback_damage_type)


static func can_afford(spell: SpellData, caster: Entity) -> bool:
	if not spell or not is_instance_valid(caster):
		return false
	return caster.mana_points >= spell.mana_cost


static func knows(spell: SpellData, caster: Entity) -> bool:
	if not spell or not is_instance_valid(caster):
		return false
	return caster.known_spells.has(spell)
