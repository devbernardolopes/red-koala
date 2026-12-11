class_name MagicSource
extends RefCounted

## The origin of a magic effect: an equipped wand or a cast spell. The
## shared resolver in [code]EntityActions[/code] works from this alone, so
## wands and spells resolve through the same code.

enum Kind { WAND, SPELL }

var kind: Kind = Kind.WAND
var wand: Wand = null
var spell: SpellData = null
var effect: MagicEffectData = null
var projectile_scene: PackedScene = null
var damage_type_fallback: DamageData = null


static func from_wand(_wand: Wand, _effect: WandEffectData) -> MagicSource:
	var source: MagicSource = MagicSource.new()
	source.kind = Kind.WAND
	source.wand = _wand
	source.effect = _effect
	if is_instance_valid(_wand):
		var wand_data: WandData = _wand.data as WandData
		if wand_data:
			source.projectile_scene = wand_data.projectile_scene
	return source


static func from_spell(_spell: SpellData,
		_effect: SpellSkillLevel) -> MagicSource:
	var source: MagicSource = MagicSource.new()
	source.kind = Kind.SPELL
	source.spell = _spell
	source.effect = _effect
	if _spell:
		source.projectile_scene = _spell.projectile_scene
		source.damage_type_fallback = _spell.damage_type
	return source


func get_kind() -> MagicEffectData.Kind:
	if not effect:
		return MagicEffectData.Kind.NONE
	return effect.get_kind(damage_type_fallback)


## The plain name of the wand or spell, without article or colouring.
func get_display_name() -> String:
	if kind == Kind.SPELL:
		if spell:
			if not spell.name.is_empty():
				return spell.name
			return String(spell.id).replace("_", " ").capitalize()
		return "spell"
	if is_instance_valid(wand):
		return wand.get_display_name()
	return "wand"
