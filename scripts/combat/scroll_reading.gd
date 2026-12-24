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
## and class resources are never edited, and item-granted, added and transient
## grants are never touched). Innate here includes the properties and
## resistances of the entity's unlocked class feats: a stripped property
## id or feat resistance is lost only from the innate/feat sources, so a
## property or resistance an equipped item or a potion also grants stays
## effective through that source. One Journal entry per category that actually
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
	var resistance_loss: Dictionary = _pick_innate_resistance(entity, roller)
	if not resistance_loss.is_empty():
		var lost_entry: ResistanceEntry = resistance_loss.get("entry") as ResistanceEntry
		var lost_feat: FeatData = resistance_loss.get("feat") as FeatData
		if lost_entry:
			entity.lost_innate_resistances.append(lost_entry)
		elif lost_feat:
			entity.lost_feat_resistances.append(lost_feat)
		entity._update_properties()
		entity.stats_changed.emit()
		Journal.resistance_lost(entity, resistance_loss.get("type") as ResistanceData)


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


## Whether [param item] may carry a mystic modifier at all.
static func can_have_mystic_modifier(item: Item) -> bool:
	if not is_instance_valid(item):
		return false
	var item_data: ItemData = item.get_item_data()
	return item_data != null and item_data.can_have_mystic_modifier


## Remove Curse candidate for a CURSED [param result_modifier]: may carry a
## modifier and is not already cursed. The scroll being read never targets
## itself.
static func is_curse_candidate(item: Item, scroll_item: Item) -> bool:
	return (is_instance_valid(item) and item != scroll_item
			and can_have_mystic_modifier(item)
			and item.mystic_modifier != Helper.MysticModifier.CURSED)


## Remove Curse candidate for a BLESSED [param result_modifier]: may carry a
## modifier and is not already blessed.
static func is_bless_candidate(item: Item, scroll_item: Item) -> bool:
	return (is_instance_valid(item) and item != scroll_item
			and can_have_mystic_modifier(item)
			and item.mystic_modifier != Helper.MysticModifier.BLESSED)


## Remove Curse candidate for a NONE [param result_modifier]: only cursed
## items the party already knows about are offered. Unknown cursed items
## stay hidden by design.
static func is_uncurse_candidate(item: Item, scroll_item: Item) -> bool:
	return (is_instance_valid(item) and item != scroll_item
			and can_have_mystic_modifier(item)
			and item.mystic_known
			and item.mystic_modifier == Helper.MysticModifier.CURSED)


## The [ItemCandidates.collect] filter for a Remove Curse outcome with
## [param result_modifier], always excluding [param scroll_item] itself.
static func modifier_candidate_filter(
		result_modifier: Helper.MysticModifier,
		scroll_item: Item) -> Callable:
	match result_modifier:
		Helper.MysticModifier.CURSED:
			return Callable(ScrollReading, &"is_curse_candidate").bind(
					scroll_item)
		Helper.MysticModifier.BLESSED:
			return Callable(ScrollReading, &"is_bless_candidate").bind(
					scroll_item)
	return Callable(ScrollReading, &"is_uncurse_candidate").bind(scroll_item)


## Applies [param modifier] to every item in [param items]. When
## [param reveal_known] is set, [param entity] first learns each item's
## modifier by use (playable readers only, with no sense line); confused
## reads leave knowledge untouched, so a surprise curse stays unknown.
static func set_items_mystic_modifier(entity: Entity, items: Array[Item],
		modifier: Helper.MysticModifier, reveal_known: bool) -> void:
	for item: Item in items:
		if not is_instance_valid(item):
			continue
		if reveal_known and is_instance_valid(entity):
			entity.reveal_mystic_on_use(item)
		item.set_mystic_modifier(modifier)


## Refusal for a scroll behaviour with no reading logic yet: one Journal
## line, no turn spent and the scroll kept (the caller returns false
## without committing).
static func stub_refusal(entity: Entity, item: Item) -> void:
	# TODO(scrolls): DESTRUCTION behaviours end here until their reading
	# paths land.
	if (is_instance_valid(entity) and entity.is_playable
			and is_instance_valid(item)):
		Journal.add("%s does nothing yet" % item.get_display_name())


## One random innate property of [param entity] that it has not already
## lost, deduped by id across its entity data, race talents and unlocked
## class feats, or null. Feats the entity's level has not reached are never
## candidates, so a future feat grant cannot be stripped early.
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
	for feat: FeatData in entity.get_unlocked_feats():
		if feat.property:
			var feat_properties: Array[PropertyData] = [feat.property]
			_collect_talent_candidates(feat_properties, entity, candidates, seen)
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


## One random innate resistance loss of [param entity] it has not already
## lost, or an empty Dictionary. Entries (entity data and race, by entry
## identity) and unlocked class feats granting a resistance (by feat
## identity) form one uniform pool; the result carries exactly one of
## "entry"/"feat" plus the lost "type". Feats the entity's level has not
## reached are never candidates.
static func _pick_innate_resistance(entity: Entity,
		roller: RandomNumberGenerator) -> Dictionary:
	var entry_candidates: Array[ResistanceEntry] = []
	if entity.data is EntityData:
		var entity_data: EntityData = entity.data as EntityData
		_collect_resistance_candidates(
				entity_data.resistances, entity, entry_candidates)
		if entity_data.race:
			_collect_resistance_candidates(
					entity_data.race.resistances, entity, entry_candidates)
	var feat_candidates: Array[FeatData] = []
	for feat: FeatData in entity.get_unlocked_feats():
		if (not feat.resistance or feat.resistance.id == &""
				or entity.lost_feat_resistances.has(feat)
				or feat_candidates.has(feat)):
			continue
		feat_candidates.append(feat)
	var total: int = entry_candidates.size() + feat_candidates.size()
	if total == 0:
		return {}
	var pick: int = roller.randi_range(0, total - 1)
	if pick < entry_candidates.size():
		var entry: ResistanceEntry = entry_candidates[pick]
		return {"entry": entry, "feat": null, "type": entry.type}
	var feat: FeatData = feat_candidates[pick - entry_candidates.size()]
	return {"entry": null, "feat": feat, "type": feat.resistance}


static func _collect_resistance_candidates(
		source: Array[ResistanceEntry], entity: Entity,
		candidates: Array[ResistanceEntry]) -> void:
	for entry: ResistanceEntry in source:
		if (not entry or not entry.type
				or entity.lost_innate_resistances.has(entry)
				or candidates.has(entry)):
			continue
		candidates.append(entry)
