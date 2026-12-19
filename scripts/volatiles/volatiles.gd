class_name Volatiles
extends RefCounted

## Shared path behaviour for effects that traverse cells (magic rays,
## natural ranged attacks): per traversed cell, the effect element's
## volatile trigger fires first, then each authored
## [VolatileSpawn] of the effect rolls independently. The caster's
## cell is the caller's responsibility to exclude; the impact cell is
## included and the path stops where the trace stopped.


## Fires [VolatileTriggers.for_element] with [param effect_element]
## over every cell of [param cells] on [param level], then rolls
## [param effect]'s path spawns per cell. Elementless effects trigger
## nothing but may still spawn. Spawn failures (barrier, stack cap)
## are silent.
static func apply_path_triggers(level: Level, cells: Array,
		effect_element: ResistanceData,
		effect: MagicEffectData = null) -> void:
	if not level or not level.board or cells.is_empty():
		return
	var universe: Universe = Universe.of(level)
	if not universe or not universe.volatile_system:
		return
	var system: VolatileSystem = universe.volatile_system
	var trigger: StringName = VolatileTriggers.for_element(effect_element)
	# No effect (natural ranged attacks): triggers only, no spawns. An
	# untyped [] from a ternary cannot assign to the typed array.
	var spawns: Array[VolatileSpawn] = []
	if effect:
		spawns = effect.path_volatiles
	for cell: Variant in cells:
		if not cell is Vector2i:
			continue
		var typed_cell: Vector2i = cell as Vector2i
		if not String(trigger).is_empty():
			system.trigger(level, [typed_cell], trigger)
		for spawn_entry: VolatileSpawn in spawns:
			if not spawn_entry or not spawn_entry.volatile:
				continue
			if Dice.rng.randf() < spawn_entry.chance:
				system.spawn(level, typed_cell, spawn_entry.volatile,
						spawn_entry.duration_min, spawn_entry.duration_max)
