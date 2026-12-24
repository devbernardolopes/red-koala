class_name SpellData
extends BaseData

@export var school: SkillData = null
## Ability whose modifier sets this spell's saving-throw DC for area
## damage (see [method Combat.spell_save_dc]).
@export var casting_ability: StringName = &"INT"
@export var damage_type: DamageData = null
@export var effects: Array[SpellSkillLevel] = []
@export var visual: Texture2D = null
## Projectile scene spawned by damaging or transient DIRECTION effects of
## this spell. The selected effect's [member MagicEffectData.damage_element]
## tints it when set.
@export var projectile_scene: PackedScene = null
@export var mana_cost: int = 1
@export var level: int = 1
