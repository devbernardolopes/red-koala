# Afflictions

Afflictions are conditions an entity carries and can pass on with its
natural attacks. This document describes the data model, the application
pipeline, symptoms and the spawner API, for future content such as spawner
decals and procedural generation.

## Data model

- **`AfflictionData`** (`resources/affliction_data.gd`): `visual` texture,
  `accent_color`, `requires` (anatomy that must be present), `immunities`
  (resistances that block the affliction) and `symptoms`.
- **`AttackAffliction`**: one on-hit entry of a natural attack —
  an `affliction` plus a per-strike `chance` (0.01–1.0).
- **`NaturalAttackData`** (since Phase 2): `strikes` (hits per attack
  action, one energy cost) and `afflictions` (`Array[AttackAffliction]`).
  Only the first natural attack of an entity is still used.
- **`AfflictionSymptom`**: `probability`, `effects` and an optional
  `journal_message` (a single `%s` is replaced by the afflicted entity's
  display name; empty falls back to a generic line).
- **Effect types** (`SymptomEffect` subclasses): `SpawnCreaturesEffect`
  (`SpawnSpec`), `DamageSymptomEffect` (typed dice damage, no killer) and
  `TransientSymptomEffect` (`Array[TransientEffectData]`).
- **`SpawnSpec` / `SpawnEntry`**: weighted scenes, rolled between
  `min_count` and `max_count` (sanitized to ≥1 and max ≥ min), landing
  within the Chebyshev `max_distance` of the origin. `override_team`/
  `team` and `behavior_tree` optionally override the scene's team and
  brain.

## Application pipeline

On each landed strike of a natural attack, while the target is still
alive, `EntityActions` rolls every `AttackAffliction.chance` and calls
`Entity.add_affliction()`, which checks in order:

1. **Already afflicted** (by `id`) — silent no-op.
2. **Missing anatomy** — first `requires` entry absent from the body;
   the target shows `NO <ANATOMY NAME>` over itself.
3. **Immunity** — any `immunities` resistance at ≥100%; the target shows
   `IMMUNE` over itself.
4. **Added** — state changes, `afflictions_changed` fires, and the
   journal records it for playable entities only.

`MISSED`/`CRITICAL` labels stay over the attacker. Strikes stop early
when the target dies or leaves reach; cost, kill credit and XP are
handled once per attack action.

Entity API: `has_affliction`, `get_missing_anatomy`,
`is_immune_to_affliction`, `add_affliction` (returns `AfflictResult`),
`remove_affliction`, `clear_afflictions`, `get_afflictions` (a copy).
Removal is API-only for now; no cure content is wired yet.

## Symptoms

After every action of the afflicted entity (playable or not),
`TurnManager._resolve_action` calls `EntityActions.tick_afflictions()`
once the turn has fully resolved (`current_actor = null`, state IDLE,
energy spent) — a symptom that kills its actor unregisters it safely
without re-entering the turn loop. Each symptom rolls its probability,
applies all of its effects, and journals
(`Journal.affliction_symptom`) only for playable entities when something
actually happened. Ticking stops as soon as the entity dies or is
removed.

## Spawner

`EntitySpawner` (static helpers, no journaling):

- `find_spawn_tiles(board, origin, max_distance, count)` — BFS nearest
  first (random within a layer), 8-way without corner cutting, Chebyshev
  radius cap. Entities are passed through but block candidacy; walls,
  closed doors, crates, other non-walkable elements and floorless tiles
  block expansion. Hazards and teleport pads are valid candidates.
- `spawn_entity(level, scene, tile, spec)` — instantiate (one-tile
  entities only), apply team/brain overrides before the entity enters
  the tree, place under `Level.entities_node` at zero energy, then
  register with the board (death hook and fog react) and the turn
  manager (joins next round).
- `spawn_group(origin_entity, spec)` — resolve level/board/universe
  from the origin (skips non-live levels), roll the count, pick scenes
  by weight and spawn as many as fit. Entries reference scenes directly,
  or by `scene_path` loaded at spawn time — use the path form when the
  spawned scene's resources reference back (e.g. nits spawns the louse
  whose bite carries nits), which would otherwise close a load cycle.

Future spawner decals and procedural generation should reuse
`find_spawn_tiles` for placement and `spawn_group`/`spawn_entity` for
registration instead of adding their own board or turn wiring.

## HUD

`Hud.set_afflictions()` rebuilds the bottom-center `%AfflictionBar`
with one 48×48 tinted icon per affliction that has a visual (tooltip =
name + description). `Universe` mirrors the transient-effects wiring:
connect/disconnect `afflictions_changed` with the stats entity on
`set_active_player`, refresh immediately on switch, and clear when no
player remains.

## Authored content

- **Nits** — requires blood. The giant louse bite strikes twice and
  rolls 25% per landed strike. Its symptom (1%) spawns 1–3 lice around
  the afflicted entity: *"Lice crawl out of %s's hair!"*
- **Poisoning** — requires blood, blocked by poison immunity. Its
  symptom numbers are **placeholders** (50% for 1d3 poison damage);
  tune when poisoning gets final pacing.
