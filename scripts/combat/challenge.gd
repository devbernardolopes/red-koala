class_name Challenge
extends RefCounted

## Challenge Rating (CR) and power derived from an entity's real combat
## stats: expected hit points, armor class, attack profile and speed.
## CR N means "about as strong as the benchmark hero at level N" (see
## [method benchmark_power]). All functions are pure and tolerate entities
## with missing data, race, abilities, progressions or attacks.

## Speed (energy per round) an average entity is assumed to act at; the
## default race base speed.
const REFERENCE_SPEED: float = 5.0
## Armor class an average hero is assumed to have when judging how often
## this entity's attacks land.
const REFERENCE_AC: int = 13
## Change in the defense factor per AC point above or below 10.
const AC_STEP: float = 0.05
## Lower clamp of the defense factor.
const DEFENSE_MIN: float = 0.5
const HIT_MIN: float = 0.05
const HIT_MAX: float = 0.95
## Damage per round floor: an entity that cannot hurt anything is not
## zero power.
const DPR_FLOOR: float = 0.05
## Clamp for the summed power bonuses of properties and afflictions.
const BONUS_MIN: float = -0.5
const BONUS_MAX: float = 1.0
## Kills of an equal-CR monster needed to gain one hero level.
const KILLS_PER_LEVEL: float = 10.0

## Benchmark hero hit points at level 1.
const BENCH_HP_BASE: float = 14.0
## Expected hit points gained per level (a d10 plus a +2 Constitution).
const BENCH_HP_PER_LEVEL: float = 7.5
## Benchmark hero armor class.
const BENCH_AC: int = 13
## Benchmark hero ability modifier for attacks and damage.
const BENCH_ATTACK_ABILITY_MOD: int = 2
## Benchmark hero weapon dice.
const BENCH_DICE: int = 1
const BENCH_SIDES: int = 8
## Benchmark hero speed.
const BENCH_SPEED: float = 5.0
## Extra benchmark damage per hit per level above 1: weapons and
## enchantments a hero is expected to have.
const BENCH_DAMAGE_PER_LEVEL: float = 0.5
## Benchmark armor class gained per level above 1 (one point every four
## levels): armor and magic a hero is expected to have.
const BENCH_AC_PER_LEVEL: float = 0.25

## How scary a foe is for a particular viewer; derived, never stored.
enum Danger { TRIVIAL, EASY, FAIR, HARD, DEADLY }

## CR minus viewer level at or below these bounds picks the label:
## TRIVIAL at or below TRIVIAL_MAX, then EASY, FAIR and HARD in order;
## anything above HARD_MAX is DEADLY.
const DANGER_TRIVIAL_MAX: float = -3.0
const DANGER_EASY_MAX: float = -1.0
const DANGER_FAIR_MAX: float = 1.0
const DANGER_HARD_MAX: float = 4.0


## Combat power of [param entity]: the geometric mean of its effective
## hit points and damage per round, scaled by its power bonuses.
static func power(entity: Entity) -> float:
	if not is_instance_valid(entity):
		return 0.0
	var stats: Dictionary = _entity_stats(entity)
	var result: float = _combine(
			float(stats["ehp"]), float(stats["dpr"]), _power_bonus(entity))
	return result if is_finite(result) else 0.0


## Power of the benchmark hero at [param level] (clamped to 1..40), built
## from the BENCH_* constants through the same helpers as [method power].
static func benchmark_power(level: int) -> float:
	var stats: Dictionary = _benchmark_stats(level)
	return _combine(float(stats["ehp"]), float(stats["dpr"]), 0.0)


## Unsapped challenge rating: the entity's challenge override when set,
## otherwise its power inverted against the benchmark
## curve (power 0 is CR 0, level 1's power is CR 1, clamped at 40).
static func raw_challenge(entity: Entity) -> float:
	if not is_instance_valid(entity):
		return 0.0
	if entity.data is EntityData:
		var override_value: float = (entity.data as EntityData).challenge_override
		if override_value >= 0.0:
			return override_value
	var entity_power: float = power(entity)
	if not is_finite(entity_power) or entity_power <= 0.0:
		return 0.0
	var first_power: float = benchmark_power(1)
	if first_power <= 0.0:
		return 0.0
	if entity_power <= first_power:
		return entity_power / first_power
	for bench_level: int in range(1, 40):
		var low_power: float = benchmark_power(bench_level)
		var high_power: float = benchmark_power(bench_level + 1)
		if entity_power <= high_power:
			if high_power <= low_power:
				return float(bench_level)
			var fraction: float = (
					(entity_power - low_power)
					/ (high_power - low_power))
			return float(bench_level) + fraction
	return 40.0


## Public challenge rating: [method raw_challenge] snapped 5e-style.
static func challenge_rating(entity: Entity) -> float:
	return snap_challenge(raw_challenge(entity))


## Experience awarded for defeating a foe of challenge rating [param cr],
## derived from [constant Helper.LEVEL_CHART]: a kill of an equal-CR foe
## pays one [constant KILLS_PER_LEVEL]th of the hero level-up segment the
## rating belongs to. Always at least 1.
static func xp_for_challenge(cr: float) -> int:
	var clamped_cr: float = clampf(cr, 0.0, 40.0) if is_finite(cr) else 40.0
	var xp_value: float = 0.0
	if clamped_cr < 1.0:
		var first_segment: int = int(Helper.LEVEL_CHART.get(2, 0))
		xp_value = float(first_segment) * clamped_cr / KILLS_PER_LEVEL
	else:
		var low_level: int = mini(int(clamped_cr), 39)
		var low_xp: int = int(Helper.LEVEL_CHART.get(low_level, 0))
		var high_xp: int = int(Helper.LEVEL_CHART.get(low_level + 1, 0))
		xp_value = float(high_xp - low_xp) / KILLS_PER_LEVEL
	return maxi(1, roundi(xp_value))


## Experience [param entity] pays its killer: nothing for playable
## entities, otherwise the reward for its snapped challenge rating.
static func xp_reward(entity: Entity) -> int:
	if not is_instance_valid(entity) or entity.is_playable:
		return 0
	return xp_for_challenge(challenge_rating(entity))


## The numbers behind [param entity]'s rating, for inspection tools such
## as the CR report: effective hit points, armor class, damage per round,
## power, raw and snapped challenge rating, and XP reward.
static func breakdown(entity: Entity) -> Dictionary:
	if not is_instance_valid(entity):
		return {
			"ehp": 0.0, "ac": 0, "dpr": 0.0, "power": 0.0,
			"raw_cr": 0.0, "cr": 0.0, "xp": 0,
		}
	var stats: Dictionary = _entity_stats(entity)
	return {
		"ehp": float(stats["ehp"]),
		"ac": int(stats["ac"]),
		"dpr": float(stats["dpr"]),
		"power": power(entity),
		"raw_cr": raw_challenge(entity),
		"cr": challenge_rating(entity),
		"xp": xp_reward(entity),
	}


## [method breakdown] for the benchmark hero at [param level] (clamped to
## 1..40): its raw and snapped CR are the level itself.
static func benchmark_breakdown(level: int) -> Dictionary:
	var clamped_level: int = clampi(level, 1, 40)
	var stats: Dictionary = _benchmark_stats(level)
	return {
		"ehp": float(stats["ehp"]),
		"ac": roundi(float(stats["ac"])),
		"dpr": float(stats["dpr"]),
		"power": benchmark_power(level),
		"raw_cr": float(clamped_level),
		"cr": snap_challenge(float(clamped_level)),
		"xp": xp_for_challenge(float(clamped_level)),
	}


## How dangerous [param target] is for [param viewer]: its snapped
## challenge rating compared against the viewer's level. Invalid
## entities are TRIVIAL.
static func danger(target: Entity, viewer: Entity) -> Danger:
	if not is_instance_valid(target) or not is_instance_valid(viewer):
		return Danger.TRIVIAL
	var relation: float = challenge_rating(target) - float(viewer.level)
	if relation <= DANGER_TRIVIAL_MAX:
		return Danger.TRIVIAL
	if relation <= DANGER_EASY_MAX:
		return Danger.EASY
	if relation <= DANGER_FAIR_MAX:
		return Danger.FAIR
	if relation <= DANGER_HARD_MAX:
		return Danger.HARD
	return Danger.DEADLY


## Display name of a [enum Danger] label ("Trivial", "Easy", ...).
static func danger_name(value: Danger) -> String:
	match value:
		Danger.EASY:
			return "Easy"
		Danger.FAIR:
			return "Fair"
		Danger.HARD:
			return "Hard"
		Danger.DEADLY:
			return "Deadly"
		_:
			return "Trivial"


## Snaps [param value] to the public CR ladder: below 1 to the nearest of
## 0, 0.125, 0.25, 0.5 or 1; from 1 up to a whole number, at most 40.
static func snap_challenge(value: float) -> float:
	if not is_finite(value):
		return 0.0
	if value < 1.0:
		var candidates: Array[float] = [0.0, 0.125, 0.25, 0.5, 1.0]
		var best: float = 0.0
		var best_distance: float = INF
		for candidate: float in candidates:
			var distance: float = absf(value - candidate)
			if distance < best_distance:
				best = candidate
				best_distance = distance
		return best
	return clampf(roundf(value), 1.0, 40.0)


## Effective hit points, armor class and damage per round of a valid
## [param entity], shared by [method power] and [method breakdown].
static func _entity_stats(entity: Entity) -> Dictionary:
	var entity_ac: int = Combat.armor_class(entity)
	var ehp: float = (
			float(entity.get_expected_max_hit_points())
			* _defense_factor(float(entity_ac)))
	return {
		"ehp": ehp,
		"ac": entity_ac,
		"dpr": _entity_damage_per_round(entity),
	}


## The same stats for the benchmark hero at [param level] (clamped to
## 1..40), shared by [method benchmark_power] and the benchmark breakdown.
static func _benchmark_stats(level: int) -> Dictionary:
	var clamped_level: int = clampi(level, 1, 40)
	var expected_hp: float = roundf(
			BENCH_HP_BASE + BENCH_HP_PER_LEVEL * float(clamped_level - 1))
	var bench_ac: float = (
			float(BENCH_AC)
			+ BENCH_AC_PER_LEVEL * float(clamped_level - 1))
	var bench_damage_modifier: float = (
			float(BENCH_ATTACK_ABILITY_MOD)
			+ BENCH_DAMAGE_PER_LEVEL * float(clamped_level - 1))
	var total_attack_bonus: int = (
			BENCH_ATTACK_ABILITY_MOD
			+ Combat.proficiency_bonus(clamped_level))
	return {
		"ehp": expected_hp * _defense_factor(bench_ac),
		"ac": bench_ac,
		"dpr": _damage_per_round(
				BENCH_DICE, BENCH_SIDES, bench_damage_modifier,
				total_attack_bonus, 1, BENCH_SPEED),
	}


## Summed power bonuses: every property the entity has, plus the
## afflictions its attack may inflict, each weighted by the chance of
## landing at least once per attack action. Afflictions the entity
## currently carries are temporary and ignored on purpose. Natural attacks
## contribute their weight-averaged expectation over the melee pool (an
## equipped weapon still wins, and ranged pools are not part of CR yet),
## so the rating never depends on a single random pick.
static func _power_bonus(entity: Entity) -> float:
	if not is_instance_valid(entity):
		return 0.0
	var total: float = 0.0
	for property: PropertyData in entity.get_properties():
		if property:
			total += property.power_bonus
	if Combat.first_equipped_weapon(entity):
		return total
	var melee_attacks: Array[NaturalAttackData] = Combat.natural_attacks_for(
			entity, false)
	var total_weight: int = 0
	for natural_attack: NaturalAttackData in melee_attacks:
		total_weight += maxi(natural_attack.weight, 0)
	if total_weight <= 0:
		return total
	for natural_attack: NaturalAttackData in melee_attacks:
		var share: float = float(maxi(natural_attack.weight, 0)) / float(total_weight)
		if share <= 0.0:
			continue
		var profile: AttackProfile = Combat.attack_profile(
				entity, natural_attack)
		for attack_affliction: AttackAffliction in profile.afflictions:
			if not attack_affliction or not attack_affliction.affliction:
				continue
			var chance: float = clampf(attack_affliction.chance, 0.0, 1.0)
			var land_chance: float = 1.0 - pow(
					1.0 - chance, float(profile.strikes))
			total += share * land_chance * attack_affliction.affliction.power_bonus
	return total


static func _defense_factor(entity_ac: float) -> float:
	return clampf(1.0 + AC_STEP * (entity_ac - 10.0), DEFENSE_MIN, INF)


static func _hit_chance(total_attack_bonus: int) -> float:
	var needed_roll: float = float(REFERENCE_AC - total_attack_bonus)
	return clampf((21.0 - needed_roll) / 20.0, HIT_MIN, HIT_MAX)


static func _damage_per_round(
		dice_count: int, dice_sides: int, damage_modifier: float,
		total_attack_bonus: int, strikes: int, speed: float) -> float:
	var average_dice: float = float(dice_count) * (float(dice_sides) + 1.0) / 2.0
	var average_hit: float = maxf(0.0, average_dice + damage_modifier)
	var per_strike: float = (
			_hit_chance(total_attack_bonus) * average_hit
			+ 0.05 * average_dice)
	var speed_factor: float = maxf(speed, 0.0) / REFERENCE_SPEED
	return float(maxi(strikes, 0)) * per_strike * speed_factor


## Damage per round of [param entity] from one concrete [param profile].
## Speed enters through [method Entity.get_challenge_speed], so transient
## quickness or slowness on the victim never moves its rating or XP reward.
static func _profile_damage_per_round(entity: Entity,
		profile: AttackProfile) -> float:
	var damage_modifier: int = (
			entity.get_ability_modifier(profile.ability)
			+ entity.get_skill_bonus(profile.skill) + profile.damage_bonus)
	return _damage_per_round(
			profile.damage_dice, profile.damage_sides, float(damage_modifier),
			Combat.attack_bonus(entity, profile), profile.strikes,
			entity.get_challenge_speed())


## Damage per round of [param entity]: its weapon profile when armed,
## otherwise the weight-averaged expectation over its melee natural attack
## pool (one attack is picked per action in play, so the expectation is
## the pool's weighted mean), otherwise the unarmed profile. Ranged
## natural attack pools are not part of CR yet.
static func _entity_damage_per_round(entity: Entity) -> float:
	var melee_attacks: Array[NaturalAttackData] = Combat.natural_attacks_for(
			entity, false)
	if Combat.first_equipped_weapon(entity) or melee_attacks.is_empty():
		return _profile_damage_per_round(
				entity, Combat.attack_profile(entity))
	var total_weight: int = 0
	for natural_attack: NaturalAttackData in melee_attacks:
		total_weight += maxi(natural_attack.weight, 0)
	if total_weight <= 0:
		return _profile_damage_per_round(
				entity, Combat.attack_profile(entity))
	var weighted_dpr: float = 0.0
	for natural_attack: NaturalAttackData in melee_attacks:
		var share: float = float(maxi(natural_attack.weight, 0)) / float(total_weight)
		if share <= 0.0:
			continue
		var profile: AttackProfile = Combat.attack_profile(
				entity, natural_attack)
		weighted_dpr += share * _profile_damage_per_round(entity, profile)
	return weighted_dpr


## Geometric mean of staying power and damage output, scaled by the
## clamped power bonuses.
static func _combine(ehp: float, dpr: float, bonus: float) -> float:
	var clamped_bonus: float = clampf(bonus, BONUS_MIN, BONUS_MAX)
	return sqrt(maxf(ehp, 0.0) * maxf(dpr, DPR_FLOOR)) * (1.0 + clamped_bonus)
