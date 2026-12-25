class_name SpellInfoBuilder
extends RefCounted

## Builds the info-panel data for one [SpellData]: a title, the spell's
## icon tinted with its school accent, and sections of label/value rows.
## The panel itself stays
## content-agnostic (see [HudInfoPanel]); items use [ItemInfoBuilder]
## with the same shape.
##
## Rows describe what casting actually uses: the spell's school, mana
## cost and casting ability, then the effect the viewer would cast
## ([method Spells.get_effect] for [param viewer], or the lowest
## authored effect when no viewer is given) — its kind, target, range,
## rolled amount, damage type/element, area and save, on-hit transients
## and whether its projectiles can be reflected.


## The info data for [param spell].
static func build(spell: SpellData, viewer: Entity = null) -> Dictionary:
	if not spell:
		return {"title": "", "visual": null, "sections": []}
	var general_rows: Array[Dictionary] = []
	if not spell.description.is_empty():
		general_rows.append(_row("Description", spell.description, true))
	if spell.school:
		general_rows.append(_row("School", _data_name(spell.school)))
	general_rows.append(_row("Level", str(spell.level)))
	general_rows.append(_row("Mana cost", "%d MP" % spell.mana_cost))
	general_rows.append(_row(
			"Casting ability", String(spell.casting_ability)))
	var sections: Array = []
	if not general_rows.is_empty():
		sections.append({"title": "", "rows": general_rows})
	var effect: MagicEffectData = _effect_for(spell, viewer)
	if effect:
		var effect_rows: Array[Dictionary] = _effect_rows(
				spell, effect, viewer)
		if not effect_rows.is_empty():
			sections.append({"title": "Effect", "rows": effect_rows})
	return {
		"title": _display_name(spell), "visual": null,
		"visual_texture": spell.visual,
		"visual_accent": (
				spell.school.accent_color if spell.school else Color.WHITE),
		"sections": sections,
	}


static func _effect_for(spell: SpellData,
		viewer: Entity) -> MagicEffectData:
	if is_instance_valid(viewer):
		return Spells.get_effect(spell, viewer)
	var lowest: SpellSkillLevel = null
	for candidate: SpellSkillLevel in spell.effects:
		if not candidate or not candidate.skill_level:
			continue
		if (lowest == null
				or candidate.skill_level.value < lowest.skill_level.value):
			lowest = candidate
	return lowest


static func _effect_rows(spell: SpellData, effect: MagicEffectData,
		viewer: Entity) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	rows.append(_row("Kind", _kind_name(effect.get_kind())))
	var target_kind: Helper.SpellTarget = effect.get_target_kind()
	rows.append(_row("Target", _target_name(target_kind)))
	if (effect.get_kind() == MagicEffectData.Kind.DAMAGE
			or effect.get_kind() == MagicEffectData.Kind.HEALING):
		var amount_text: String = _amount_text(effect)
		if not amount_text.is_empty():
			rows.append(_row("Amount", amount_text))
	if target_kind != Helper.SpellTarget.SELF:
		rows.append(_row("Range", _range_text(effect)))
	if effect.get_kind() == MagicEffectData.Kind.DAMAGE:
		var damage_type: DamageData = effect.damage_type
		if not damage_type:
			damage_type = spell.damage_type
		if damage_type:
			rows.append(_row("Damage type", _data_name(damage_type)))
		if effect.damage_element:
			rows.append(_row("Element", _data_name(effect.damage_element)))
		if effect.reflectable:
			rows.append(_row("Reflectable", "Yes"))
	if target_kind == Helper.SpellTarget.AREA:
		rows.append(_row(
				"Area radius", "%d tiles" % effect.area_radius))
		rows.append(_row("Area shape", _shape_name(effect.area_shape)))
		var save_text: String = String(effect.save_ability)
		if is_instance_valid(viewer):
			save_text += " (DC %d)" % Combat.spell_save_dc(
					viewer, spell.casting_ability)
		rows.append(_row("Saving throw", save_text))
	if (effect.get_kind() == MagicEffectData.Kind.TRANSIENT
			and effect.transient_save_ability != &""):
		var save_text: String = String(effect.transient_save_ability)
		if is_instance_valid(viewer):
			save_text += " (DC %d)" % Combat.spell_save_dc(
					viewer, spell.casting_ability)
		rows.append(_row("Saving throw", save_text))
	if effect.duration > 0:
		rows.append(_row("Duration", "%d turns" % effect.duration))
	var applied_names: Array[String] = []
	for transient: TransientEffectData in effect.transients:
		if not transient:
			continue
		for property: PropertyData in transient.properties:
			if property:
				applied_names.append(_data_name(property))
	if not applied_names.is_empty():
		rows.append(_row("Applies on hit", ", ".join(applied_names)))
	return rows


static func _amount_text(effect: MagicEffectData) -> String:
	if effect.dice > 0 and effect.sides > 0:
		var text: String = "%dd%d" % [effect.dice, effect.sides]
		if effect.bonus > 0:
			text += "+%d" % effect.bonus
		elif effect.bonus < 0:
			text += "%d" % effect.bonus
		return text
	if effect.bonus != 0:
		return str(effect.bonus)
	return ""


static func _range_text(effect: MagicEffectData) -> String:
	var low: int = mini(effect.min_range, effect.max_range)
	var high: int = maxi(effect.min_range, effect.max_range)
	if low == high:
		return "%d tiles" % low
	return "%d-%d tiles" % [low, high]


static func _kind_name(kind: MagicEffectData.Kind) -> String:
	match kind:
		MagicEffectData.Kind.HEALING:
			return "Healing"
		MagicEffectData.Kind.TELEPORT:
			return "Teleport"
		MagicEffectData.Kind.DAMAGE:
			return "Damage"
		MagicEffectData.Kind.TRANSIENT:
			return "Transient"
	return "None"


static func _target_name(target_kind: Helper.SpellTarget) -> String:
	match target_kind:
		Helper.SpellTarget.DIRECTION:
			return "Direction"
		Helper.SpellTarget.AREA:
			return "Area"
	return "Self"


static func _shape_name(shape: Helper.AreaShape) -> String:
	return "Circle" if shape == Helper.AreaShape.CIRCLE else "Square"


static func _display_name(spell: SpellData) -> String:
	if not spell.name.is_empty():
		return spell.name
	if not String(spell.id).is_empty():
		return String(spell.id).replace("_", " ").capitalize()
	return "Spell"


static func _row(label_text: String, value_text: String,
		span_row: bool = false) -> Dictionary:
	return {"label": label_text, "value": value_text, "span": span_row}


## Data resources fall back to their id when they have no display name.
static func _data_name(data: BaseData) -> String:
	if not data:
		return ""
	if not data.name.is_empty():
		return data.name
	if not String(data.id).is_empty():
		return String(data.id).replace("_", " ").capitalize()
	return ""
