class_name ScrollReading
extends RefCounted

## Reading paths that are not plain MAGIC effect resolution: the confused
## Enchantment scroll's clearing and stripping, and the stub refusals for
## scroll behaviours that have no reading logic yet. [EntityActions]
## keeps the shared magic resolution and the consume/spend-tail itself.


## The confused Enchantment read, as one action's consequences: clear
## every affliction (silently, as one batch), clear every active transient
## effect, strip one random innate talent and one random innate resistance
## (runtime losses recorded on the entity; the shared EntityData/RaceData
## resources are never edited, and item-granted, added and transient
## grants are never touched). One Journal entry per category that actually
## removed something; a category with nothing to remove stays silent.
static func confused_enchantment(entity: Entity,
		rng: RandomNumberGenerator = null) -> void:
	if not is_instance_valid(entity):
		return
	var roller: RandomNumberGenerator = rng if rng else RandomNumberGenerator.new()
	if not entity.get_afflictions().is_empty():
		entity.clear_afflictions(true)
		Journal.afflictions_cleared(entity)
	if not entity.active_transient_effects.is_empty():
		entity.active_transient_effects.clear()
		entity._update_properties()
		entity.stats_changed.emit()
		entity.transient_effects_changed.emit()
		Journal.transients_cleared(entity)
	var talent: PropertyData = _pick_innate_talent(entity, roller)
	if talent:
		entity.lost_innate_property_ids.append(talent.id)
		entity._update_properties()
		entity.stats_changed.emit()
	var resistance_entry: ResistanceEntry = _pick_innate_resistance(
			entity, roller)
	if resistance_entry:
		entity.lost_innate_resistances.append(resistance_entry)
		entity._update_properties()
		entity.stats_changed.emit()
		Journal.resistance_lost(entity, resistance_entry.type)


## Title of the selection panel for a targeted scroll behaviour.
static func panel_title(scroll_data: ScrollData) -> String:
	if not scroll_data:
		return "Which item?"
	match scroll_data.behavior:
		ScrollData.Behavior.ENCHANTMENT:
			return "Enchant which item?"
		ScrollData.Behavior.CHARGING:
			return "Charge which item?"
		ScrollData.Behavior.REMOVE_CURSE:
			return "Which item?"
	return "Which item?"


## Whether [param item] is a Charging candidate right now: chargeable and
## below its maximum.
static func is_charge_candidate(item: Item) -> bool:
	return (is_instance_valid(item) and item.is_chargeable()
			and item.get_charges() < item.get_max_charges())


## The amount one read rolls from [param outcome]: a single roll over its
## range, or the fixed minimum when the range is a single value.
static func roll_outcome_amount(outcome: ScrollOutcomeData,
		rng: RandomNumberGenerator = null) -> int:
	if not outcome:
		return 0
	if outcome.max_amount <= outcome.min_amount:
		return outcome.min_amount
	var roller: RandomNumberGenerator = (
			rng if rng else RandomNumberGenerator.new())
	return roller.randi_range(outcome.min_amount, outcome.max_amount)


## Refusal for a scroll behaviour with no reading logic yet: one Journal
## line, no turn spent and the scroll kept (the caller returns false
## without committing).
static func stub_refusal(entity: Entity, item: Item) -> void:
	# TODO(scrolls): REMOVE_CURSE and DESTRUCTION behaviours end here
	# until their reading paths land.
	if (is_instance_valid(entity) and entity.is_playable
			and is_instance_valid(item)):
		Journal.add("%s does nothing yet" % item.get_display_name())


## One random innate property of [param entity] that it has not already
## lost, deduped by id across its entity data and race talents, or null.
static func _pick_innate_talent(entity: Entity,
		roller: RandomNumberGenerator) -> PropertyData:
	var candidates: Array[PropertyData] = []
	var seen: Dictionary[StringName, bool] = {}
	if entity.data is EntityData:
		var entity_data: EntityData = entity.data as EntityData
		_collect_talent_candidates(
				entity_data.properties, entity, candidates, seen)
		if entity_data.race:
			_collect_talent_candidates(
					entity_data.race.talents, entity, candidates, seen)
	if candidates.is_empty():
		return null
	return candidates[roller.randi_range(0, candidates.size() - 1)]


static func _collect_talent_candidates(
		source: Array[PropertyData], entity: Entity,
		candidates: Array[PropertyData],
		seen: Dictionary[StringName, bool]) -> void:
	for property: PropertyData in source:
		if (not property or seen.has(property.id)
				or entity.lost_innate_property_ids.has(property.id)):
			continue
		seen[property.id] = true
		candidates.append(property)


## One random innate resistance entry of [param entity] it has not
## already lost (entity data and race entries, by identity), or null.
static func _pick_innate_resistance(entity: Entity,
		roller: RandomNumberGenerator) -> ResistanceEntry:
	var candidates: Array[ResistanceEntry] = []
	if entity.data is EntityData:
		var entity_data: EntityData = entity.data as EntityData
		_collect_resistance_candidates(
				entity_data.resistances, entity, candidates)
		if entity_data.race:
			_collect_resistance_candidates(
					entity_data.race.resistances, entity, candidates)
	if candidates.is_empty():
		return null
	return candidates[roller.randi_range(0, candidates.size() - 1)]


static func _collect_resistance_candidates(
		source: Array[ResistanceEntry], entity: Entity,
		candidates: Array[ResistanceEntry]) -> void:
	for entry: ResistanceEntry in source:
		if (not entry or not entry.type
				or entity.lost_innate_resistances.has(entry)
				or candidates.has(entry)):
			continue
		candidates.append(entry)
