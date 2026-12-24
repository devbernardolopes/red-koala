class_name WeaponData
extends ItemData

## Category here indicates which skill is needed to wield this weapon without 
## penalty.
@export var category: SkillData = null
@export var damage_type: DamageData = null
@export var damage_element: ResistanceData = null
@export var damage_dice: int = 1
@export var damage_sides: int = 4
@export var attack_bonus: int = 0
@export var damage_bonus: int = 0
## Finesse weapons use the higher of Strength and Dexterity.
@export var finesse: bool = false
## How many tiles away this weapon can strike along the 8 straight
## lines. 1 is a normal melee weapon; 2 lets the wielder deliberately
## strike a target one tile beyond reach (see EntityActions.strike_tile).
@export var reach: int = 1
@export_category("Ranged")
## Projectiles that this weapon can accept to fire them. If this item is a 
## projectile itself then this should be empty.
@export var projectiles: Array[WeaponData] = []
## If this is true then this item is a projectile and can be thrown, shot, or 
## fired. Ranged items use Dexterity.
@export var ranged: bool = false
## Only meaningful if [param ranged] is true. Meaning that this item can only be
## fired if a weapon that accepts this projectile item is equipped. If 
## [param ranged] is true but [param requires_weapon] is false, it means that
## this item is a projectile that can be thrown, shot, or fired without the 
## need of a weapon to do so.
@export var requires_weapon: bool = false
## If this is true it means this item will get destroyed after being thrown,
## shot, or fired. It only matters if [param ranged] is true. If this is false 
## then after being thrown, shot, or fired, this item will be on the ground at 
## its landing location.
@export var gets_destroyed: bool = false
## Maximum distance this projectile can travel in tiles.
@export var max_distance: int = 25
@export var passes_through: int = 0
@export var bounces: bool = false
## Explosion on impact: blast radius in tiles (0 = the projectile never
## explodes) and shape, around the impact cell. See
## [method Board.area_cells] and the blast resolver in [EntityActions].
@export_range(0, 20) var explosion_radius: int = 0
@export var explosion_shape: Helper.AreaShape = Helper.AreaShape.SQUARE
## Explosion damage, rolled once for every victim in the blast. Kind is
## [member explosion_damage_element] when set, else
## [member explosion_damage_type].
@export var explosion_damage_dice: int = 0
@export var explosion_damage_sides: int = 6
@export var explosion_damage_bonus: int = 0
@export var explosion_damage_type: DamageData = null
@export var explosion_damage_element: ResistanceData = null
## Ability victims save with against the explosion (success: half damage);
## the DC derives from the shooter (see [method Combat.spell_save_dc]).
@export var explosion_save_ability: StringName = &"DEX"
