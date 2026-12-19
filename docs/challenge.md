# Challenge Rating and XP

Challenge Rating (CR) and the XP reward for killing an entity are
**computed from the entity's stats** by `Challenge`
(`scripts/combat/challenge.gd`). Nothing per-kind is stored except the
optional override below: there is no authored `challenge`, `difficulty`
or `xp_reward` any more.

## What CR means

CR N means "about as strong as the benchmark hero at hero level N". The
benchmark hero is defined only by constants — expected HP 14 plus 7.5 per
level (a d10 and a +2 Constitution), AC 13, a +2 attack ability modifier,
a 1d8 weapon, speed 5.0, and the normal proficiency bonus. The benchmark
hero also gains gear with level: weapon damage grows by 0.5 per hit per
level above 1 (`BENCH_DAMAGE_PER_LEVEL`, modeling weapons and
enchantments; the attack bonus itself does not grow beyond proficiency)
and AC grows by 0.25 per level above 1 (`BENCH_AC_PER_LEVEL`, modeling
armor and magic). The same formula is run on the benchmark hero and on
the entity; CR is found by interpolating the entity's power between
consecutive benchmark levels (power 0 is CR 0, level 1's power is CR 1,
clamped at 40). Retuning the formula therefore recalibrates every CR at
once. Note that `REFERENCE_AC` — the AC monster attacks are judged
against — stays 13 regardless of the benchmark's own AC growth.

The public CR is snapped 5e-style: below 1 to the nearest of
0, 0.125, 0.25, 0.5 or 1; from 1 up to a whole number. XP uses the
snapped CR, so equal CR pays equal XP.

## Gear budget

Because the benchmark hero is what CR is measured against, its numbers
double as a loot budget: weapons, enchantments and armor should let a
hero reach about these numbers by these levels.

| Level | HP | AC | Avg damage per hit | Attack bonus |
| --- | --- | --- | --- | --- |
| 1 | 14 | 13 | 6.5 | +4 |
| 5 | 44 | 14 | 8.5 | +5 |
| 10 | 82 | 15 | 11 | +6 |
| 20 | 156 | 18 | 16 | +8 |
| 40 | 306 | 23 | 26 | +13 |

## The formula, in prose

- **Expected HP** (`Entity.get_expected_max_hit_points()`): the HP
  progression base plus the average gain (dice average plus fixed bonus,
  plus the Constitution modifier, at least 1) per level above 1, rounded
  once. Two identical monsters always agree, even though their rolled HP
  differs.
- **Effective HP** multiplies expected HP by a defense factor that grows
  5% per AC point above 10 (and shrinks below it, floored at 0.5).
- **Damage per round** comes from `Combat.attack_profile` — the equipped
  weapon if any, otherwise the entity's **first natural attack** (the
  only one counted until multiattack exists). Average dice damage plus
  ability, skill and damage bonuses, times the chance of hitting AC 13
  with the entity's real attack bonus (clamped to 5–95%, crits adding
  their extra dice on average), times strikes per action, scaled by
  speed relative to 5.0. That speed is `Entity.get_challenge_speed()`:
  innate, equipment and enchanted-item speed counts, but transient
  quickness, slowness or petrifying is backed out, so a temporary
  condition on the victim never changes its rating or XP reward.
- **Power** is the geometric mean `sqrt(effective HP × damage per round)`
  — doubling both doubles power — scaled by `(1 + power bonus)`.
- **Power bonuses** are small authored fractions on `PropertyData` and
  on `AfflictionData` (`power_bonus`, 0.1 = +10%). Properties count in
  full; an attack affliction counts weighted by the chance of landing at
  least once per attack action, `(1 − (1 − chance)^strikes)`. Afflictions
  an entity currently carries are temporary and never count. The summed
  bonus is clamped to −0.5…+1.0. Things already priced elsewhere (e.g.
  quickness, which is in speed) stay 0.

## XP reward

XP comes from the hero level chart (`Helper.LEVEL_CHART`, where
`chart[L] = 50 * L * (L − 1)`), so retuning the chart retunes rewards.
A kill pays one tenth (`KILLS_PER_LEVEL`) of the chart segment its CR
belongs to. With this chart the numbers stay readable: a kill of
integer CR N (up to 39) pays `(chart[N+1] − chart[N]) / 10 = 10 * N` XP
(CR 10 pays 100 XP, while levelling from 10 to 11 takes 1,000), and
levelling from L to L+1 needs
`100 * L` XP — ten kills of an equal-CR monster. Sub-1 CR scales the
first segment proportionally (also `10 * CR` XP before rounding). Every
non-playable entity pays at least 1 XP; playable entities pay 0.
Changing the chart's leading 50 rescales the whole reward economy.

## Constants and what they tune

All in `challenge.gd`:

| Constant | Value | Tunes |
| --- | --- | --- |
| `REFERENCE_SPEED` | 5.0 | Speed damage-per-round is scaled against (the default race speed) |
| `REFERENCE_AC` | 13 | Hero AC that attacks are judged against; intentionally independent of the benchmark's AC growth |
| `AC_STEP` / `DEFENSE_MIN` | 0.05 / 0.5 | Defense factor per AC point from 10, and its floor |
| `HIT_MIN` / `HIT_MAX` | 0.05 / 0.95 | Hit-chance clamps (natural 1/20 always apply in real play) |
| `DPR_FLOOR` | 0.05 | Damage floor: a harmless entity is not 0 power |
| `BONUS_MIN` / `BONUS_MAX` | −0.5 / 1.0 | Clamp on summed power bonuses |
| `KILLS_PER_LEVEL` | 10.0 | Kills of an equal-CR foe per hero level; raise it to slow XP |
| `BENCH_HP_BASE` / `BENCH_HP_PER_LEVEL` | 14 / 7.5 | Benchmark hero hit points at level 1 and gained per level |
| `BENCH_AC` / `BENCH_AC_PER_LEVEL` | 13 / 0.25 | Benchmark hero AC at level 1 and gained per level (armor and magic) |
| `BENCH_ATTACK_ABILITY_MOD` | 2 | Benchmark hero ability modifier for attacks and damage |
| `BENCH_DAMAGE_PER_LEVEL` | 0.5 | Benchmark damage per hit gained per level (weapons and enchantments) |
| `BENCH_DICE` / `BENCH_SIDES` / `BENCH_SPEED` | 1 / 8 / 5.0 | Benchmark hero weapon dice and speed |

## The override

`EntityData.challenge_override` (float, default −1.0 = automatic) forces
a kind's CR for things the formula cannot see (e.g. a passive mold).
Values are 5e-style (0.125, 0.25, 0.5, 1, 2, …) and still snapped for the
public CR and XP. The report marks overridden kinds with `*`.

## Danger label

`Challenge.danger(target, viewer)` derives a "Trivial … Deadly" label
from the target's snapped CR minus the viewer's level. It is a pure
function and is never stored; a future inspect panel should call it.

## Non-goals

Resistances and vulnerabilities, multiattack beyond the first natural
attack, spells and wands carried by monsters, diminishing XP for
high-level killers, and a monster inspect UI. CR follows automatically
if `Combat.attack_profile` changes.

## Authored bestiary

Authored kinds are tuned so each one's snapped CR at its default scene
level matches its target (the `level` in its `.tscn`, or 1 when unset):

| Kind | Scene level | Target CR | Achieved CR | Stats used |
| --- | --- | --- | --- | --- |
| giant_louse | 1 | 1 | 1 (raw 1.103) | HP base 12 (1d5 per level), STR 12 / DEX 16 / CON 15, speed 5.0, bite 2d2 with 2 strikes carrying nits; expected HP 12, AC 13, DPR 4.70 |
| giant_spider | 1 | 3 | 3 (raw 3.474) | Unchanged: HP base 16 (1d8), STR 14 / DEX 18, speed 8.0, bite 1d6+1 on DEX; expected HP 16, AC 14, DPR 9.80 |
| basic_demon | 5 | 5 | 5 (raw 5.131 at level 5) | HP base 30 (2d8), abilities 10 (WIS 9, CHA 6), claw 2d6+1; expected HP 66 at level 5, AC 10, DPR 4.75 |
| ghost | 1 | 2 | 2 (raw 2.220) | HP base 22 (1d8), STR 12 with other abilities 8, touch 1d6 on STR; expected HP 22, AC 17 (race natural armor 8, DEX −1), DPR 2.65 |
| yellow_mold | 1 | 3 | 3 (override) | `challenge_override = 3.0`; stats unchanged (expected HP 5, AC 5) — the formula cannot see passive hazards |
| baby_red_dragon | 1 | 10 | 11 (raw 11.065) | Unchanged, within tolerance: HP base 178 (2d8), STR 17 / CON 16, claw 1d6 first attack; expected HP 178, AC 10, DPR 4.40 |
| beholder | 1 | 13 | 13 (raw 13.012) | HP base 220 (3d8), STR 14 / DEX 13 / CON 15, speed 3.7, bite 2d6; expected HP 220, AC 11, DPR 4.25 |
| adult_red_dragon | 1 | 17 | 17 (raw 16.977) | HP base 260 (4d10), abilities 10, inherited dragon claw 3d6+2 first attack; expected HP 260, AC 10, DPR 6.78 |

The human kind is not part of the target table and is unchanged.

## Seeing the numbers

```sh
godot --headless tools/challenge_report.tscn
```

prints expected HP, AC, damage per round, power, raw and snapped CR and
XP for every entity kind at levels 1, 5, 10 and 20, with the benchmark
hero as reference and the constants in use at the end.
