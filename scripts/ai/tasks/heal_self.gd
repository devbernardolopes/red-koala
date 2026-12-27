@tool
extends EntityActionTask

## Heals the agent through the first usable source, in authored order:
## a known HEALING spell it can afford and speak, a full healing flask in
## inventory or underfoot, a MAGIC healing scroll it may read, then an
## equipped healing wand with charges. “Usable” is dry-run checked (effect
## kind, mystic pick, mana, literacy via [method Entity.check_read]) so a
## refusal costs nothing and the next source is tried in the same tick.
## Every attempt goes through [EntityActions]; this task never mutates the
## world itself. Fails when no enabled source can heal, so the caller can
## fall through to fleeing or fighting. A confused agent skips spells and
## scrolls (their confused resolutions are unpredictable) but may still
## drink or zap.

@export var use_spells: bool = true
@export var use_potions: bool = true
@export var use_scrolls: bool = true
@export var use_wands: bool = true


func _generate_name() -> String:
	return "Heal self"


func _tick(_delta: float) -> Status:
	var entity: Entity = _entity()
	var actions: EntityActions = _actions()
	if not entity or not actions or entity.is_dead:
		return FAILURE
	if use_spells and _try_spells(entity, actions):
		return SUCCESS
	if use_potions and _try_potions(entity, actions):
		return SUCCESS
	if use_scrolls and _try_scrolls(entity, actions):
		return SUCCESS
	if use_wands and _try_wands(entity, actions):
		return SUCCESS
	return FAILURE


func _facing_direction(entity: Entity) -> Vector2i:
	return Helper.direction_from_facing(entity.facing)


## The first known healing spell the agent could actually cast now.
func _try_spells(entity: Entity, actions: EntityActions) -> bool:
	if (entity.has_property_id(&"confusion")
			or not entity.can_speak_with_body()):
		return false
	for spell: SpellData in entity.get_effective_known_spells():
		if not spell or not Spells.can_afford(spell, entity):
			continue
		var effect: SpellSkillLevel = Spells.get_effect(spell, entity)
		if not effect or effect.get_kind() != MagicEffectData.Kind.HEALING:
			continue
		if actions.cast_spell(entity, spell, _facing_direction(entity)):
			return true
	return false


## A full healing flask, carried first, then one underfoot.
func _try_potions(entity: Entity, actions: EntityActions) -> bool:
	for item: Item in entity.inventory:
		if _is_healing_flask(item) and actions.drink(entity, item):
			return true
	var board: Board = _board()
	if board and entity.can_reach_ground():
		for element: Base in board.get_elements_at(board.get_origin(entity)):
			if (element is Item and _is_healing_flask(element as Item)
					and actions.drink(entity, element as Item)):
				return true
	return false


## A MAGIC healing scroll the agent may read, carried first, then one
## underfoot. [method Entity.check_read] gates literacy/eyes/blindness.
func _try_scrolls(entity: Entity, actions: EntityActions) -> bool:
	if entity.has_property_id(&"confusion"):
		return false
	for item: Item in _scroll_candidates(entity):
		if not _is_healing_scroll(item):
			continue
		if entity.check_read(item) != Entity.ReadBlock.NONE:
			continue
		if actions.read(entity, item):
			return true
	return false


func _scroll_candidates(entity: Entity) -> Array[Item]:
	var result: Array[Item] = []
	result.append_array(entity.inventory)
	var board: Board = _board()
	if board and entity.can_reach_ground():
		for element: Base in board.get_elements_at(board.get_origin(entity)):
			if element is Item and not result.has(element as Item):
				result.append(element as Item)
	return result


## An equipped healing wand with a charge left.
func _try_wands(entity: Entity, actions: EntityActions) -> bool:
	for wand: Wand in Wands.get_equipped_wands(entity):
		if not wand.has_charges():
			continue
		var effect: MysticEffectData = Wands.get_effect(wand)
		if not effect or effect.get_kind() != MagicEffectData.Kind.HEALING:
			continue
		if actions.zap_wand(entity, wand, _facing_direction(entity)):
			return true
	return false


## Whether [param item] is a full flask whose picked consumable effect
## (by its mystic modifier) heals hit points.
func _is_healing_flask(item: Item) -> bool:
	if not is_instance_valid(item) or not item is GlassFlask:
		return false
	if (item as GlassFlask).liquid_amount != 100:
		return false
	if not item.data is ConsumableData:
		return false
	var consumable: ConsumableData = item.data as ConsumableData
	for wanted_modifier: Helper.MysticModifier in [
			item.mystic_modifier, Helper.MysticModifier.NONE]:
		for effect: ConsumableEffectData in consumable.effects:
			if (not effect or effect.mystic_modifier != wanted_modifier
					or effect.kind != ConsumableEffectData.Kind.HEAL_HIT_POINTS):
				continue
			return ((effect.dice_count > 0 and effect.dice_sides > 0)
					or effect.dice_bonus != 0)
	return false


## Whether [param item] is a MAGIC scroll whose picked effect heals.
func _is_healing_scroll(item: Item) -> bool:
	if not is_instance_valid(item) or not item.data is ScrollData:
		return false
	var scroll: ScrollData = item.data as ScrollData
	if scroll.behavior != ScrollData.Behavior.MAGIC:
		return false
	var effect: MysticEffectData = MysticEffectData.pick(
			scroll.effects, item.mystic_modifier)
	return effect != null and effect.get_kind() == MagicEffectData.Kind.HEALING
