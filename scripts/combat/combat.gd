class_name Combat
extends RefCounted

## Stateless D&D-style combat rules.
##
## Nothing here mutates the world: [method resolve_attack] only returns an
## [AttackResult]. [EntityActions] is the single place that applies the result
## to hit points and the board.


## Rounds between natural regeneration ticks at a +0 ability modifier. Higher
## modifiers shorten the interval, lower ones lengthen it.
const REGEN_BASE_INTERVAL: int = 20
const REGEN_MIN_INTERVAL: int = 5
const REGEN_MAX_INTERVAL: int = 30


static func ability_modifier(score: int) -> int:
	return floori((score - 10) / 2.0)


## Rounds between natural regeneration ticks for [param modifier], clamped so
## regeneration can neither become instant nor effectively stop.
static func regen_interval(modifier: int) -> int:
	return clampi(REGEN_BASE_INTERVAL - modifier,
			REGEN_MIN_INTERVAL, REGEN_MAX_INTERVAL)


## Points restored by one natural regeneration tick at [param level].
static func regen_amount(level: int) -> int:
	@warning_ignore("integer_division")
	return 1 + level / 5


static func proficiency_bonus(level: int) -> int:
	@warning_ignore("integer_division")
	return 2 + (maxi(level, 1) - 1) / 4


## The saving-throw bonus of [param entity] for ability [param code]: its
## ability modifier, plus the proficiency bonus when it is proficient in
## that save (see [method Entity.is_save_proficient]). 0 for an invalid
## entity. Never applies results — see [method roll_saving_throw].
static func save_bonus(entity: Entity, code: StringName) -> int:
	if not is_instance_valid(entity):
		return 0
	var bonus: int = entity.get_ability_modifier(code)
	if entity.is_save_proficient(code):
		bonus += entity.get_proficiency_bonus()
	return bonus


## The saving-throw DC of a spell cast by [param caster] whose casting
## ability is [param casting_ability]: 8 + proficiency bonus + that
## ability's modifier. School-skill competency is not added (dice already
## scale with school tier). An invalid caster reads as DC 8.
static func spell_save_dc(caster: Entity,
		casting_ability: StringName = &"INT") -> int:
	if not is_instance_valid(caster):
		return 8
	return (8 + caster.get_proficiency_bonus()
			+ caster.get_ability_modifier(casting_ability))


## The saving-throw DC of a wand [param effect] wielded by [param caster]:
## its authored [member MagicEffectData.save_dc_base] plus the wielder's
## proficiency bonus. A base of 0 (unauthored) falls back to the spell
## formula with Intelligence. An invalid caster adds no proficiency.
static func wand_save_dc(caster: Entity, effect: MagicEffectData) -> int:
	var proficiency: int = (
			caster.get_proficiency_bonus() if is_instance_valid(caster) else 0)
	if effect and effect.save_dc_base > 0:
		return effect.save_dc_base + proficiency
	return spell_save_dc(caster, &"INT")


## Rolls a saving throw of [param entity] for ability [param code] against
## [param dc]: a d20 plus [method save_bonus], succeeding on a total of
## [param dc] or more. Paralyzed or stunned entities auto-fail STR and DEX
## saves (reported as "auto_failed", with the would-be bonus as the total
## and no roll consumed). Returns a dictionary with "natural", "total",
## "dc", "success" and "auto_failed", for journalling by the caller.
static func roll_saving_throw(entity: Entity, code: StringName, dc: int,
		advantage: Helper.DiceAdvantage = Helper.DiceAdvantage.NONE) -> Dictionary:
	var result: Dictionary = {
		"natural": 0, "total": 0, "dc": dc,
		"success": false, "auto_failed": false,
	}
	if not is_instance_valid(entity):
		return result
	result["total"] = save_bonus(entity, code)
	if ((code == &"STR" or code == &"DEX")
			and (entity.has_property_id(&"paralysis")
			or entity.has_property_id(&"stunned"))):
		result["auto_failed"] = true
		return result
	var roll: Dictionary = Dice.roll_d20(
			int(result["total"]), advantage)
	result["natural"] = roll.get("natural", 0)
	result["total"] = roll.get("total", 0)
	result["success"] = int(result["total"]) >= dc
	return result


## 10 plus natural armor, the defense of every equipped armor piece and the
## Dexterity modifier, plus the armor skill bonus, minus the encumbrance
## penalty. Natural armor always applies in full. Light or no armor uses the
## full Dexterity modifier, medium armor caps it at +2 and heavy armor
## ignores it. The strictest category wins.
static func armor_class(entity: Entity) -> int:
	if not is_instance_valid(entity):
		return 10
	var natural_armor: int = entity.get_natural_armor()
	var defense: int = 0
	var has_medium_armor: bool = false
	var has_heavy_armor: bool = false
	var armor_skill_total: int = 0
	var armor_skill_count: int = 0
	for item: Item in entity.get_equipped_items():
		if not (item.data is ArmorData):
			continue
		var armor: ArmorData = item.data as ArmorData
		defense += armor_defense(item)
		if armor.category:
			armor_skill_total += entity.get_skill_level(armor.category)
			armor_skill_count += 1
		if armor.category and armor.category.id == &"heavy_armor":
			has_heavy_armor = true
		elif armor.category and armor.category.id == &"medium_armor":
			has_medium_armor = true
	var dexterity: int = ability_modifier(entity.get_ability_score(&"DEX"))
	if has_heavy_armor:
		dexterity = 0
	elif has_medium_armor:
		dexterity = mini(dexterity, 2)
	var skill_bonus: int = 0
	if armor_skill_count > 0:
		var average_skill_level: int = floori(
				float(armor_skill_total) / armor_skill_count)
		skill_bonus = SkillProgression.competency_bonus(average_skill_level)
	return (10 + natural_armor + defense + dexterity + skill_bonus
			- Encumbrance.defense_penalty(entity.encumbrance_level))


## The defense [param item] contributes when worn: its authored defense
## plus its enchantment level. Non-armor returns 0.
static func armor_defense(item: Item) -> int:
	if not is_instance_valid(item):
		return 0
	var armor_data: ArmorData = item.get_item_data() as ArmorData
	if not armor_data:
		return 0
	return armor_data.defense + item.enchantment_level


## The attack profile of one specific [param weapon] item, standalone:
## the same bonuses [method attack_profile] builds for the equipped
## weapon, with enchantment folded into the damage bonus (attack bonus is
## not modified by enchantment). [param entity] only picks a finesse
## weapon's ability; without one it defaults to Strength. Callers that
## describe an arbitrary item (the info panel) reuse this instead of
## recalculating weapon stats.
static func weapon_profile(weapon: Item,
		entity: Entity = null) -> AttackProfile:
	var profile: AttackProfile = AttackProfile.new()
	profile.damage_sides = 1
	if not is_instance_valid(weapon):
		return profile
	var weapon_data: WeaponData = weapon.data as WeaponData
	if not weapon_data:
		return profile
	profile.weapon = weapon
	profile.attack_bonus = weapon_data.attack_bonus
	profile.damage_dice = weapon_data.damage_dice
	profile.damage_sides = weapon_data.damage_sides
	profile.damage_bonus = (
			weapon_data.damage_bonus + weapon.enchantment_level)
	profile.skill = weapon_data.category
	profile.is_ranged = weapon_data.ranged
	profile.grants_skill = (
			not weapon_data.ranged and weapon_data.projectiles.is_empty())
	if weapon_data.damage_type:
		profile.damage_type = weapon_data.damage_type.id
	profile.damage_element = weapon_data.damage_element
	if weapon_data.ranged:
		profile.ability = &"DEX"
	elif weapon_data.finesse and is_instance_valid(entity):
		if ability_modifier(entity.get_ability_score(&"DEX")) > ability_modifier(entity.get_ability_score(&"STR")):
			profile.ability = &"DEX"
		else:
			profile.ability = &"STR"
	else:
		profile.ability = &"STR"
	return profile


## The natural attacks of [param entity] in one pool: those whose
## [member NaturalAttackData.ranged] equals [param ranged]. The entity's
## own list replaces its race's list (see [method Entity.get_natural_attacks]),
## and that replacement applies to both pools alike.
static func natural_attacks_for(entity: Entity,
		ranged: bool) -> Array[NaturalAttackData]:
	var pool: Array[NaturalAttackData] = []
	if not is_instance_valid(entity):
		return pool
	for natural_attack: NaturalAttackData in entity.get_natural_attacks():
		if natural_attack and natural_attack.ranged == ranged:
			pool.append(natural_attack)
	return pool


## One weighted random pick from [param entity]'s melee ([param ranged]
## false) or ranged (true) natural attack pool, by
## [member NaturalAttackData.weight]. Returns null when the pool is empty
## (or every weight is zero); no roll is consumed in that case.
static func pick_natural_attack(entity: Entity, ranged: bool,
		rng: RandomNumberGenerator) -> NaturalAttackData:
	if not rng:
		return null
	var pool: Array[NaturalAttackData] = natural_attacks_for(entity, ranged)
	var total_weight: int = 0
	for natural_attack: NaturalAttackData in pool:
		total_weight += maxi(natural_attack.weight, 0)
	if total_weight <= 0:
		return null
	var roll: int = rng.randi_range(1, total_weight)
	for natural_attack: NaturalAttackData in pool:
		roll -= maxi(natural_attack.weight, 0)
		if roll <= 0:
			return natural_attack
	return pool[pool.size() - 1]


## The first equipped weapon in the entity's body order, skipping
## launcher-required projectiles; else a natural attack; else an unarmed
## strike (1d1, Strength).
##
## An explicitly given [param natural_attack] is used as picked. Without
## one, a weighted pick is made from the melee pool with [param rng] (the
## shared [member Dice.rng] when none is given), so gameplay callers that
## need a seeded or per-action pick pass their own generator — see
## [method EntityActions.attack]. Deterministic previews instead pass an
## explicit attack (see the character panel and [class Challenge], which
## averages over the whole pool).
static func attack_profile(entity: Entity,
		natural_attack: NaturalAttackData = null,
		rng: RandomNumberGenerator = null) -> AttackProfile:
	var profile: AttackProfile = AttackProfile.new()
	profile.damage_sides = 1
	if not is_instance_valid(entity):
		return profile
	var weapon: Item = first_equipped_weapon(entity)
	if weapon:
		return weapon_profile(weapon, entity)
	var chosen_attack: NaturalAttackData = natural_attack
	if not chosen_attack:
		chosen_attack = pick_natural_attack(
				entity, false, rng if rng else Dice.rng)
	if chosen_attack:
		profile = _natural_profile(chosen_attack)
	return profile


## The profile of one natural ranged shot by [param entity] with
## [param natural_attack]: a single strike (one shot per action) with the
## attack's ability, dice, bonuses, damage type and element, afflictions
## and transient effects, granting no weapon skill.
static func natural_ranged_profile(entity: Entity,
		natural_attack: NaturalAttackData) -> AttackProfile:
	var profile: AttackProfile = AttackProfile.new()
	profile.damage_sides = 1
	if not is_instance_valid(entity) or not natural_attack:
		return profile
	profile = _natural_profile(natural_attack)
	profile.is_ranged = true
	profile.strikes = 1
	return profile


## A profile built purely from [param natural_attack]'s authored fields.
static func _natural_profile(
		natural_attack: NaturalAttackData) -> AttackProfile:
	var profile: AttackProfile = AttackProfile.new()
	profile.damage_sides = 1
	profile.natural_attack = natural_attack
	profile.attack_bonus = natural_attack.attack_bonus
	profile.damage_dice = natural_attack.damage_dice
	profile.damage_sides = natural_attack.damage_sides
	profile.damage_bonus = natural_attack.damage_bonus
	profile.ability = StringName(natural_attack.ability)
	profile.is_ranged = natural_attack.ranged
	profile.grants_skill = false
	profile.strikes = natural_attack.strikes
	profile.afflictions = natural_attack.afflictions.duplicate()
	profile.transient_effects = natural_attack.transient_effects.duplicate()
	if natural_attack.damage_type:
		profile.damage_type = natural_attack.damage_type.id
	profile.damage_element = natural_attack.damage_element
	return profile


## The unarmed strike profile: one 1-sided die driven by Strength, as
## [method attack_profile] falls back to when nothing else applies.
static func _unarmed_profile() -> AttackProfile:
	var profile: AttackProfile = AttackProfile.new()
	profile.damage_sides = 1
	return profile


## Final damage bounds of one strike of [param profile] for [param entity]:
## the dice bounds plus the same modifiers [method resolve_attack] adds
## (ability, skill competency and the profile's damage bonus, enchantment
## included), with the minimum-zero rule applied to each bound. Critical
## hits (double dice) and multiple strikes are not folded in: this is the
## range of a single landed strike.
static func damage_range(entity: Entity,
		profile: AttackProfile) -> Vector2i:
	if not is_instance_valid(entity) or not profile:
		return Vector2i.ZERO
	var modifier: int = (entity.get_ability_modifier(profile.ability)
			+ entity.get_skill_bonus(profile.skill) + profile.damage_bonus)
	return Vector2i(
			maxi(0, profile.damage_dice + modifier),
			maxi(0, profile.damage_dice * profile.damage_sides + modifier))


## [method damage_range] as "low-high" text.
static func format_damage_range(entity: Entity,
		profile: AttackProfile) -> String:
	var bounds: Vector2i = damage_range(entity, profile)
	return "%d-%d" % [bounds.x, bounds.y]


## The attack profiles a preview should show, split by category: one
## entry per profile under "melee" and "ranged". Melee is the first
## equipped melee weapon when there is one, otherwise every melee natural
## attack, otherwise the unarmed strike. Ranged is the item loadout from
## [method Ranged.get_loadout] when usable (launcher plus ammo, or a
## standalone thrown weapon), otherwise every natural ranged attack.
## Natural attacks therefore appear only in a category no weapon covers,
## matching how combat itself picks profiles. Wand and spell damage are
## not attack profiles and never appear here.
static func preview_profiles(entity: Entity) -> Dictionary:
	var melee_profiles: Array[AttackProfile] = []
	var ranged_profiles: Array[AttackProfile] = []
	if is_instance_valid(entity):
		var first_weapon: Item = first_equipped_weapon(entity)
		var first_weapon_data: WeaponData = (
				first_weapon.data as WeaponData if first_weapon else null)
		# Launchers (projectiles non-empty) count only through the ranged
		# loadout below, never as a melee weapon.
		if (first_weapon_data and not first_weapon_data.ranged
				and first_weapon_data.projectiles.is_empty()):
			melee_profiles.append(attack_profile(entity))
		if melee_profiles.is_empty():
			var melee_naturals: Array[NaturalAttackData] = (
					natural_attacks_for(entity, false))
			if not melee_naturals.is_empty():
				for natural_attack: NaturalAttackData in melee_naturals:
					melee_profiles.append(_natural_profile(natural_attack))
			else:
				melee_profiles.append(_unarmed_profile())
		if Ranged.can_use(entity):
			ranged_profiles.append(Ranged.build_profile(
					entity, Ranged.get_loadout(entity)))
		else:
			for natural_attack: NaturalAttackData in natural_attacks_for(
					entity, true):
				ranged_profiles.append(natural_ranged_profile(
						entity, natural_attack))
	return {"melee": melee_profiles, "ranged": ranged_profiles}


## [method preview_profiles] formatted for display: melee entries joined
## with "/", then " | ", then ranged entries. Empty categories are
## omitted entirely. Empty string for an invalid entity.
static func format_attack_preview(entity: Entity) -> String:
	if not is_instance_valid(entity):
		return ""
	var profiles: Dictionary = preview_profiles(entity)
	var categories: Array[String] = []
	for category: String in ["melee", "ranged"]:
		var entries: Array[String] = []
		for profile_value: Variant in profiles.get(category, []):
			entries.append(format_damage_range(
					entity, profile_value as AttackProfile))
		if not entries.is_empty():
			categories.append("/".join(entries))
	return " | ".join(categories)


## Total attack modifier: ability modifier, level proficiency, skill
## competency and the weapon's own bonus, reduced by encumbrance.
static func attack_bonus(entity: Entity, profile: AttackProfile) -> int:
	if not is_instance_valid(entity) or not profile:
		return 0
	return (entity.get_ability_modifier(profile.ability)
			+ entity.get_proficiency_bonus()
			+ entity.get_skill_bonus(profile.skill)
			+ profile.attack_bonus
			- Encumbrance.attack_penalty(entity.encumbrance_level))


## Rolls the attack and, on a hit, the damage. Never applies the result.
static func resolve_attack(attacker: Entity, target: Entity, profile: AttackProfile,
		advantage: Helper.DiceAdvantage = Helper.DiceAdvantage.NONE) -> AttackResult:
	var result: AttackResult = AttackResult.new()
	result.attacker = attacker
	result.target = target
	if not is_instance_valid(attacker) or not is_instance_valid(target) or not profile:
		return result
	var roll: Dictionary = Dice.roll_d20(attack_bonus(attacker, profile), advantage)
	result.natural = roll.get("natural", 0)
	result.total = roll.get("total", 0)
	result.target_ac = armor_class(target)
	result.natural_one = result.natural == 1
	result.critical = result.natural == 20
	result.hit = (result.critical
			or (not result.natural_one and result.total >= result.target_ac))
	if result.hit:
		var dice_count: int = profile.damage_dice * (2 if result.critical else 1)
		var damage: int = Dice.roll(dice_count, profile.damage_sides)
		damage += (attacker.get_ability_modifier(profile.ability)
				+ attacker.get_skill_bonus(profile.skill) + profile.damage_bonus)
		result.damage = maxi(damage, 0)
	return result


static func first_equipped_weapon(entity: Entity) -> Item:
	if not (entity.data is EntityData):
		return null
	var race: RaceData = (entity.data as EntityData).race
	if not race:
		return null
	var body: BodyData = entity.get_body()
	if not body:
		return null
	for part: AnatomyData in body.anatomy:
		var item: Item = entity.get_equipped_item(part)
		if not item or not (item.data is WeaponData):
			continue
		var weapon_data: WeaponData = item.data as WeaponData
		if weapon_data.ranged and weapon_data.requires_weapon:
			continue
		return item
	return null
