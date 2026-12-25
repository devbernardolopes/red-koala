class_name TransientEffectData
extends Resource

@export var mystic_modifier: Helper.MysticModifier = Helper.MysticModifier.NONE
## Probability that this effect will trigger from 0.01 (1%) to 1.00 (100%).
@export_range(0.01, 1.00, 0.01) var probability = 1.00
@export var min_turns: int = 1
@export var max_turns: int = 1
@export var properties: Array[PropertyData] = []
@export var resistances: Array[ResistanceData] = []
## When set, applying this effect makes the target's effective team
## (see [method Entity.get_effective_team]) the team of the source entity
## that applied it, for as long as the effect lasts. Reapplication resets
## the duration (never stacks) and may steal the target from another
## team's override; expiry simply removes the override. Only meaningful
## when a source entity is supplied to
## [method Entity.apply_transient_effects]; without one the properties
## apply normally and no team override is stored.
@export var team_override_to_source: bool = false
