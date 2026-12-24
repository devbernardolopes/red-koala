extends Node

## Session log shown in the Journal panel.
##
## Gameplay code calls the typed helpers (or [method add] for arbitrary text)
## from anywhere. The HUD is a pure view: it listens to [signal entry_added]
## and seeds itself from [member entries].
##
## Nothing is written while editing, so [code]@tool[/code] classes can call the
## journal without polluting it from the editor.

signal entry_added(text: String)
signal cleared

const MAX_ENTRIES: int = 200

## Entity whose point of view the entries are written from. The universe keeps
## this in sync whenever the playable entity changes.
var speaker: Entity = null
## Oldest entry first.
var entries: Array[String] = []
## Rich-text versions of [member entries], used to color item names in the HUD.
var rich_entries: Array[String] = []


## Appends [param text] as a sentence. Callers can pass a bare phrase; the
## leading letter is capitalised and a period is added when missing.
func add(text: String, rich_text: String = "") -> void:
	if Engine.is_editor_hint():
		return
	var line: String = _sentence(text)
	if line.is_empty():
		return
	var rich_line: String = _sentence(rich_text) if not rich_text.is_empty() else line
	entries.append(line)
	rich_entries.append(rich_line)
	while entries.size() > MAX_ENTRIES:
		entries.pop_front()
		rich_entries.pop_front()
	entry_added.emit(line)


func took(item: Item, actor: Entity = null, quantity: int = 1) -> void:
	var item_text: String = _item_name(item)
	var rich_item_text: String = _item_name(item, true, true, true)
	if quantity > 1:
		item_text += " x %d" % quantity
		rich_item_text += " x %d" % quantity
	_add_for(actor, "%s took %s" % [_actor_name(actor), item_text],
			"%s took %s" % [_rich_actor_name(actor), rich_item_text])


func dropped(item: Item, actor: Entity = null, quantity: int = 1) -> void:
	var item_text: String = _item_name(item)
	var rich_item_text: String = _item_name(item, true, true, true)
	if quantity > 1:
		item_text += " x %d" % quantity
		rich_item_text += " x %d" % quantity
	_add_for(actor, "%s dropped %s" % [_actor_name(actor), item_text],
			"%s dropped %s" % [_actor_name(actor), rich_item_text])


func drank(actor: Entity, item: Item) -> void:
	_add_for(actor, "%s drank %s" % [_actor_name(actor), _item_name(item)],
			"%s drank %s" % [
				_rich_actor_name(actor), _item_name(item, true, true, true)])


## [param added] charges were added to [param item] by [param actor].
func charged(actor: Entity, item: Item, added: int) -> void:
	_add_for(actor,
			"%s charged %s by %d" % [_actor_name(actor), _item_name(item), added],
			"%s charged %s by %d" % [
				_rich_actor_name(actor),
				_item_name(item, true, true, true), added])


func ranged_shot(actor: Entity, projectile: Item, launcher: Item = null) -> void:
	var projectile_name: String = _item_name(projectile)
	var rich_projectile_name: String = _item_name(projectile, true, true, true)
	var message: String = "%s fired %s" % [
			_actor_name(actor), projectile_name]
	var rich_message: String = "%s fired %s" % [
			_rich_actor_name(actor), rich_projectile_name]
	if is_instance_valid(launcher):
		message += " with %s" % _item_name(launcher)
		rich_message += " with %s" % _item_name(launcher, true, true, true)
	_add_for(actor, message, rich_message)


func wand_empty(actor: Entity, wand: Wand) -> void:
	var item_name: String = _item_name(wand)
	var rich_item_name: String = _item_name(wand, true, true, true)
	_add_for(actor, "%s zapped %s, but it has no charges left"
			% [_actor_name(actor), item_name],
			"%s zapped %s, but it has no charges left"
			% [_rich_actor_name(actor), rich_item_name])


func magic_used(actor: Entity, source: MagicSource) -> void:
	_add_for(actor,
			"%s %s %s" % [_actor_name(actor), _source_verb(source),
					_source_name(source)],
			"%s %s %s" % [_rich_actor_name(actor), _source_verb(source),
					_source_name(source, true)])


func magic_healed(actor: Entity, source: MagicSource, amount: int) -> void:
	if amount == 0:
		_add_for(actor, "%s already felt fine" % _actor_name(actor),
				"%s already felt fine" % _rich_actor_name(actor))
	else:
		_add_for(actor,
				"%s healed %d hit points with %s"
				% [_actor_name(actor), amount, _source_name(source)],
				"%s healed %d hit points with %s"
				% [_rich_actor_name(actor), amount, _source_name(source, true)])


func magic_hit(actor: Entity, source: MagicSource, target: Entity,
		damage: int) -> void:
	if target == actor:
		_add_for(actor,
				"%s hit themselves with %s for %d damage"
				% [_actor_name(actor), _source_name(source), damage],
				"%s hit themselves with %s for %d damage"
				% [_rich_actor_name(actor), _source_name(source, true),
						damage])
		return
	_add_for(actor,
			"%s hit %s with %s for %d damage"
			% [_actor_name(actor), _actor_name(target), _source_name(source),
					damage],
			"%s hit %s with %s for %d damage"
			% [_rich_actor_name(actor), _rich_actor_name(target),
					_source_name(source, true), damage])


func magic_reflected(actor: Entity, source: MagicSource,
		reflector_name: String) -> void:
	_add_for(actor,
			"%s %s %s, but it is reflected by %s" % [_actor_name(actor),
					_source_verb(source), _source_name(source), reflector_name],
			"%s %s %s, but it is reflected by %s" % [_rich_actor_name(actor),
					_source_verb(source), _source_name(source, true),
					_escape_bbcode(reflector_name)])


func magic_saved(actor: Entity, source: MagicSource, target: Entity,
		damage: int, save_total: int, dc: int) -> void:
	_add_for(actor,
			"%s saved against %s (rolled %d vs DC %d) and takes %d damage"
			% [_actor_name(target), _source_name(source), save_total,
					dc, damage],
			"%s saved against %s (rolled %d vs DC %d) and takes %d damage"
			% [_rich_actor_name(target), _source_name(source, true),
					save_total, dc, damage])


func blast_hit(actor: Entity, source_text: String, target: Entity,
		damage: int) -> void:
	if target == actor:
		_add_for(actor,
				"%s hit themselves with %s for %d damage"
				% [_actor_name(actor), source_text, damage])
		return
	_add_for(actor,
			"%s hit %s with %s for %d damage"
			% [_actor_name(actor), _actor_name(target), source_text, damage])


func blast_saved(actor: Entity, source_text: String, target: Entity,
		damage: int, save_total: int, dc: int) -> void:
	_add_for(actor,
			"%s saved against %s (rolled %d vs DC %d) and takes %d damage"
			% [_actor_name(target), source_text, save_total, dc, damage])


func blast_no_effect(actor: Entity, source_text: String, target: Entity) -> void:
	var target_text: String = (
			"themselves" if target == actor else _actor_name(target))
	_add_for(actor,
			"%s hit %s with %s, but it had no effect on %s"
			% [_actor_name(actor), target_text, source_text, target_text])


func magic_affected(actor: Entity, source: MagicSource,
		target: Entity) -> void:
	if target == actor:
		_add_for(actor,
				"%s affected themselves with %s"
				% [_actor_name(actor), _source_name(source)],
				"%s affected themselves with %s"
				% [_rich_actor_name(actor), _source_name(source, true)])
		return
	_add_for(actor,
			"%s affected %s with %s"
			% [_actor_name(actor), _actor_name(target), _source_name(source)],
			"%s affected %s with %s"
			% [_rich_actor_name(actor), _rich_actor_name(target),
					_source_name(source, true)])


func magic_no_effect(actor: Entity, source: MagicSource, target: Base) -> void:
	var target_text: String = (
			"themselves" if target == actor else _object_name(target))
	_add_for(actor,
			"%s %s %s, but it had no effect on %s"
			% [_actor_name(actor), _source_verb(source), _source_name(source),
					target_text],
			"%s %s %s, but it had no effect on %s"
			% [_rich_actor_name(actor), _source_verb(source),
					_source_name(source, true),
					_escape_bbcode(target_text)])


func magic_teleported(actor: Entity, _source: MagicSource, target: Base) -> void:
	if target is Entity and target == speaker:
		_add_for(actor, "You vanish")
		return
	var target_name: String = ""
	var rich_target_name: String = ""
	if target is Item:
		target_name = _item_name(target as Item)
		rich_target_name = _item_name(target as Item, true, true, true)
	elif target is Entity:
		target_name = _actor_name(target as Entity)
		rich_target_name = _rich_actor_name(target as Entity)
	else:
		target_name = _object_name(target)
		rich_target_name = _escape_bbcode(target_name)
	_add_for(actor, "%s vanished" % target_name,
			"%s vanished" % rich_target_name)


func spell_no_mana(actor: Entity, spell: SpellData) -> void:
	if not spell:
		return
	_add_for(actor,
			"%s does not have enough mana to cast %s"
			% [_actor_name(actor), _spell_name(spell)],
			"%s does not have enough mana to cast %s"
			% [_rich_actor_name(actor), _rich_spell_name(spell)])


func wand_zapped(actor: Entity, wand: Wand) -> void:
	magic_used(actor, MagicSource.from_wand(wand, null))


func wand_healed(actor: Entity, wand: Wand, amount: int) -> void:
	magic_healed(actor, MagicSource.from_wand(wand, null), amount)


func wand_hit(actor: Entity, wand: Wand, target: Entity, damage: int) -> void:
	magic_hit(actor, MagicSource.from_wand(wand, null), target, damage)


func wand_no_effect(actor: Entity, wand: Wand, target: Base) -> void:
	magic_no_effect(actor, MagicSource.from_wand(wand, null), target)


func wand_teleported(actor: Entity, _wand: Wand, target: Base) -> void:
	magic_teleported(actor, MagicSource.from_wand(_wand, null), target)


func equipped(item: Item, actor: Entity = null, quantity: int = 1) -> void:
	var item_text: String = _item_name(item)
	var rich_item_text: String = _item_name(item, true, true, true)
	if quantity > 1:
		item_text += " x %d" % quantity
		rich_item_text += " x %d" % quantity
	_add_for(actor, "%s equipped %s" % [_actor_name(actor), item_text],
			"%s equipped %s" % [_rich_actor_name(actor), rich_item_text])


func unequipped(item: Item, actor: Entity = null) -> void:
	_add_for(actor, "%s unequipped %s" % [_actor_name(actor), _item_name(item)],
			"%s unequipped %s" % [
				_rich_actor_name(actor), _item_name(item, true, true, true)])


func refused_removal(item: Item, actor: Entity = null) -> void:
	_add_for(actor, "%s could not remove %s" % [
			_actor_name(actor), _item_name(item)],
			"%s could not remove %s" % [
				_rich_actor_name(actor), _item_name(item, true, true, true)])


func refused_equip(item: Item, actor: Entity = null) -> void:
	_add_for(actor, "%s could not equip %s because cursed equipment prevents it"
			% [_actor_name(actor), _item_name(item)],
			"%s could not equip %s because cursed equipment prevents it"
			% [_rich_actor_name(actor), _item_name(item, true, true, true)])


## Reveals a newly learned mystic modifier. The entity is named when it is not
## the speaker. The item is named without the modifier, which is announced by
## the sentence itself.
func sensed_mystic_modifier(item: Item, actor: Entity = null) -> void:
	if not is_instance_valid(item):
		return
	var modifier: String = _mystic_modifier_word(item.mystic_modifier)
	if modifier.is_empty():
		return
	var item_name: String = _item_name(item, true, false)
	var rich_item_name: String = _item_name(item, true, false, true)
	if not actor or actor == speaker:
		_add_for(actor, "You sense %s is %s" % [item_name, modifier],
				"You sense %s is %s" % [rich_item_name, modifier])
	else:
		_add_for(actor,
				"%s senses %s is %s" % [_actor_name(actor), item_name, modifier],
				"%s senses %s is %s"
				% [_rich_actor_name(actor), rich_item_name, modifier])


## One line for the attack roll and, on a hit, its damage.
func attack_result(result: AttackResult, profile: AttackProfile = null) -> void:
	if not result:
		return
	var attacker_name: String = _actor_name(result.attacker)
	var target_name: String = _actor_name(result.target)
	var rich_attacker_name: String = _rich_actor_name(result.attacker)
	var rich_target_name: String = _rich_actor_name(result.target)
	var roll: String = _roll_text(result)
	if not result.hit:
		_add_for(result.attacker,
				"%s misses %s (%s)" % [attacker_name, target_name, roll])
		return
	var weapon: String = _weapon_phrase(profile)
	var rich_weapon: String = _weapon_phrase(profile, true)
	if result.critical:
		_add_for(result.attacker,
				"%s scores a critical hit on %s%s for %d damage (%s)"
				% [attacker_name, target_name, weapon, result.damage, roll],
				"%s scores a critical hit on %s%s for %d damage (%s)"
				% [rich_attacker_name, rich_target_name, rich_weapon,
					result.damage, roll])
	else:
		_add_for(result.attacker,
				"%s hits %s%s for %d damage (%s)"
				% [attacker_name, target_name, weapon, result.damage, roll],
				"%s hits %s%s for %d damage (%s)"
				% [rich_attacker_name, rich_target_name, rich_weapon,
					result.damage, roll])


func slain(attacker: Entity, target: Entity) -> void:
	_add_for(attacker, "%s slays %s" % [_actor_name(attacker), _actor_name(target)])


func gained_xp(actor: Entity, amount: int) -> void:
	_add_for(actor, "%s gains %d XP" % [_actor_name(actor), amount])


func gained_mana_points(actor: Entity, amount: int) -> void:
	if amount <= 0:
		return
	_add_for(actor, "%s gained +%d mana points" % [_actor_name(actor), amount])


## Hit points actually restored by a potion effect.
func potion_healed(actor: Entity, amount: int) -> void:
	if amount <= 0 or not is_instance_valid(actor) or not actor.is_playable:
		return
	_add_for(actor, "%s healed %d hit points"
			% [_actor_name(actor), amount])


## Damage actually taken from a potion effect.
func took_damage(actor: Entity, amount: int) -> void:
	if amount <= 0 or not is_instance_valid(actor) or not actor.is_playable:
		return
	_add_for(actor, "%s took %d damage" % [_actor_name(actor), amount])


func gained_max_hit_points(actor: Entity, amount: int) -> void:
	if amount <= 0 or not is_instance_valid(actor) or not actor.is_playable:
		return
	_add_for(actor, "%s gained +%d maximum hit points"
			% [_actor_name(actor), amount])


func lost_max_hit_points(actor: Entity, amount: int) -> void:
	if amount <= 0 or not is_instance_valid(actor) or not actor.is_playable:
		return
	_add_for(actor, "%s lost %d maximum hit points"
			% [_actor_name(actor), amount])


func lost_mana_points(actor: Entity, amount: int) -> void:
	if amount <= 0 or not is_instance_valid(actor) or not actor.is_playable:
		return
	_add_for(actor, "%s lost %d mana points" % [_actor_name(actor), amount])


func lost_max_mana_points(actor: Entity, amount: int) -> void:
	if amount <= 0 or not is_instance_valid(actor) or not actor.is_playable:
		return
	_add_for(actor, "%s lost %d maximum mana points"
			% [_actor_name(actor), amount])


## One ability score changed by a potion effect, by signed delta.
func ability_changed(actor: Entity, code: StringName, delta: int) -> void:
	if delta == 0 or not is_instance_valid(actor) or not actor.is_playable:
		return
	var ability_name: String = _ability_name(code)
	if delta > 0:
		_add_for(actor, "%s gained +%d %s"
				% [_actor_name(actor), delta, ability_name])
	else:
		_add_for(actor, "%s lost %d %s"
				% [_actor_name(actor), absi(delta), ability_name])


func leveled_down(actor: Entity, level: int) -> void:
	if not is_instance_valid(actor) or not actor.is_playable:
		return
	_add_for(actor, "%s lost a level (now Level %d)"
			% [_actor_name(actor), level])


## Mana actually restored by an effect, zero when the pool was already full.
func restored_mana(actor: Entity, amount: int) -> void:
	if amount <= 0:
		_add_for(actor, "%s restored no mana" % _actor_name(actor))
	else:
		_add_for(actor,
				"%s restored %d mana points" % [_actor_name(actor), amount])


func leveled_up(actor: Entity, level: int) -> void:
	if not is_instance_valid(actor) or not actor.is_playable:
		return
	_add_for(actor, "%s advanced to Level %d" % [_actor_name(actor), level])


func property_enabled(actor: Entity, property: PropertyData) -> void:
	if not is_instance_valid(actor) or not actor.is_playable or not property:
		return
	_add_for(actor, "%s acquired the talent of %s"
			% [_actor_name(actor), _property_name(property)])


func property_disabled(actor: Entity, property: PropertyData) -> void:
	if not is_instance_valid(actor) or not actor.is_playable or not property:
		return
	_add_for(actor, "%s lost the talent of %s"
			% [_actor_name(actor), _property_name(property)])


func afflictions_cleared(actor: Entity = null) -> void:
	if not is_instance_valid(actor) or not actor.is_playable:
		return
	_add_for(actor, "%s's afflictions are cleared" % _actor_name(actor))


func transients_cleared(actor: Entity = null) -> void:
	if not is_instance_valid(actor) or not actor.is_playable:
		return
	_add_for(actor, "%s's transient effects fade" % _actor_name(actor))


func resistance_lost(actor: Entity, resistance: ResistanceData) -> void:
	if not is_instance_valid(actor) or not actor.is_playable or not resistance:
		return
	_add_for(actor, "%s lost resistance to %s"
			% [_actor_name(actor), resistance.name])


func affliction_added(actor: Entity, affliction: AfflictionData) -> void:
	if not is_instance_valid(actor) or not actor.is_playable or not affliction:
		return
	_add_for(actor,
			"%s is afflicted with %s"
			% [_actor_name(actor), _affliction_name(affliction)],
			"%s is afflicted with %s"
			% [_rich_actor_name(actor), _rich_affliction_name(affliction)])


func affliction_removed(actor: Entity, affliction: AfflictionData) -> void:
	if not is_instance_valid(actor) or not actor.is_playable or not affliction:
		return
	_add_for(actor,
			"%s is no longer afflicted with %s"
			% [_actor_name(actor), _affliction_name(affliction)],
			"%s is no longer afflicted with %s"
			% [_rich_actor_name(actor), _rich_affliction_name(affliction)])


## One symptom of [param affliction] manifesting on [param actor]. [param message]
## may carry a single [code]%s[/code] for the entity's name; an empty message
## falls back to a generic line naming the affliction.
func affliction_symptom(actor: Entity, affliction: AfflictionData,
		message: String = "") -> void:
	if not is_instance_valid(actor) or not actor.is_playable or not affliction:
		return
	var plain_text: String
	var rich_text: String
	if message.is_empty():
		plain_text = "%s suffers from %s" % [
				_actor_name(actor), _affliction_name(affliction)]
		rich_text = "%s suffers from %s" % [
				_rich_actor_name(actor), _rich_affliction_name(affliction)]
	else:
		plain_text = message % _actor_name(actor) if message.contains("%s") else message
		rich_text = _escape_bbcode(plain_text)
	_add_for(actor, plain_text, rich_text)


func nothing_happened(actor: Entity = null) -> void:
	_add_for(actor, "Nothing happened")


func skill_learned(actor: Entity, skill: SkillData) -> void:
	if not is_instance_valid(actor) or not actor.is_playable or not skill:
		return
	_add_for(actor, "%s begins to learn %s" % [_actor_name(actor), _skill_name(skill)])


func cannot_read(actor: Entity = null) -> void:
	_add_for(actor, "%s can't read" % _actor_name(actor))


func read_item(actor: Entity, item: Item) -> void:
	_add_for(actor, "%s read %s" % [_actor_name(actor), _item_name(item)],
			"%s read %s" % [
				_rich_actor_name(actor), _item_name(item, true, true, true)])


func nothing_written(actor: Entity = null) -> void:
	if not is_instance_valid(actor) or not actor.is_playable:
		return
	_add_for(actor, "%s finds nothing written" % _actor_name(actor))


func cannot_see(actor: Entity = null) -> void:
	_add_for(actor, "%s can't see" % _actor_name(actor))


func no_eyes(actor: Entity = null) -> void:
	if not is_instance_valid(actor) or not actor.is_playable:
		return
	_add_for(actor, "%s can't read without eyes" % _actor_name(actor))


func confused(actor: Entity = null) -> void:
	if not is_instance_valid(actor) or not actor.is_playable:
		return
	_add_for(actor, "%s is too confused to concentrate" % _actor_name(actor))


func stunned(actor: Entity = null) -> void:
	if not is_instance_valid(actor) or not actor.is_playable:
		return
	_add_for(actor, "%s is stunned" % _actor_name(actor))


func paralyzed(actor: Entity = null) -> void:
	if not is_instance_valid(actor) or not actor.is_playable:
		return
	_add_for(actor, "%s is paralyzed" % _actor_name(actor))


func fumbled(actor: Entity = null, weapon: Item = null) -> void:
	if not is_instance_valid(actor) or not actor.is_playable:
		return
	if not is_instance_valid(weapon):
		return
	_add_for(actor, "%s fumbles and drops %s" % [
			_actor_name(actor), _item_name(weapon)],
			"%s fumbles and drops %s" % [
			_rich_actor_name(actor), _item_name(weapon, true, true, true)])


func fumbled_stuck(actor: Entity = null, weapon: Item = null) -> void:
	if not is_instance_valid(actor) or not actor.is_playable:
		return
	if not is_instance_valid(weapon):
		return
	var actor_name: String = _actor_name(actor)
	_add_for(actor, "%s fumbles, but %s is stuck to %s's hand" % [
			actor_name, _item_name(weapon), actor_name],
			"%s fumbles, but %s is stuck to %s's hand" % [
			_rich_actor_name(actor),
			_item_name(weapon, true, true, true),
			_rich_actor_name(actor)])


## One summary line for an [Enchanting.apply] call: what was enchanted or
## disenchanted (with its final level), what was destroyed, and the
## explosion damage taken, if any. A no-change disenchant reads as such.
func enchanted(actor: Entity = null,
		result: Enchanting.EnchantResult = null) -> void:
	if not is_instance_valid(actor) or not actor.is_playable or not result:
		return
	var representative: Item = null
	if not result.enchanted.is_empty():
		representative = result.enchanted[0]
	elif not result.destroyed.is_empty():
		representative = result.destroyed[0]
	if not is_instance_valid(representative):
		return
	var item_text: String = _item_name(representative)
	var total_copies: int = result.enchanted_copies + result.destroyed_copies
	var total: int = (
			total_copies if total_copies > 0
			else result.enchanted.size() + result.destroyed.size())
	if total > 1:
		item_text += " x %d" % total
	var actor_name: String = _actor_name(actor)
	var final_level: int = int(result.final_levels.get(
			representative, representative.enchantment_level))
	var line: String = ""
	if not result.changed:
		line = "Nothing happens to %s" % item_text
	elif result.delta < 0:
		line = "%s disenchants %s to +%d" % [actor_name, item_text, final_level]
	elif result.enchanted.is_empty():
		line = "%s destroys %s" % [actor_name, item_text]
	elif result.destroyed.is_empty():
		line = "%s enchants %s to +%d" % [actor_name, item_text, final_level]
	else:
		var destroyed_count: int = (
				result.destroyed_copies if result.destroyed_copies > 0
				else result.destroyed.size())
		line = "%s enchants %s to +%d, but %d destroyed" % [
			actor_name, item_text, final_level, destroyed_count]
	if result.damage > 0:
		line += " and %s takes %d damage" % [actor_name, result.damage]
	_add_for(actor, line)


func spell_learned(actor: Entity, spell: SpellData) -> void:
	if not is_instance_valid(actor) or not spell:
		return
	_add_for(actor, "%s learned %s"
			% [_actor_name(actor), _spell_name(spell)])


func skill_tier_changed(actor: Entity, skill: SkillData,
		tier: SkillLevelData) -> void:
	if not is_instance_valid(actor) or not actor.is_playable or not skill or not tier:
		return
	_add_for(actor, "%s is now %s in %s"
			% [_actor_name(actor), tier.name, _skill_name(skill)])


func encumbrance_changed(actor: Entity, level: Encumbrance.EncumbranceLevel) -> void:
	if level == Encumbrance.EncumbranceLevel.NONE:
		_add_for(actor, "%s is no longer encumbered" % _actor_name(actor))
		return
	_add_for(actor,
			"%s is %s" % [_actor_name(actor), Encumbrance.display_name(level).to_lower()])


func died(actor: Entity = null) -> void:
	_add_for(actor, "%s dies" % _actor_name(actor))


func terrain_damage(actor: Entity, terrain_name: String, amount: int) -> void:
	_add_for(actor, "%s took %d damage from %s" % [
			_actor_name(actor),
			amount,
			terrain_name])


func terrain_hit(actor: Entity, terrain_name: String, amount: int) -> void:
	_add_for(actor, "%s hits %s for %d damage" % [
			_actor_name(actor),
			terrain_name,
			amount])


func terrain_no_effect(actor: Entity, terrain_name: String) -> void:
	_add_for(actor, "%s hits %s, but it had no effect" % [
			_actor_name(actor),
			terrain_name])


func terrain_broken(actor: Entity, terrain_name: String) -> void:
	_add_for(actor, "%s broke %s" % [
			_actor_name(actor),
			terrain_name])


func lock_unlocked(source: Node, actor: Entity = null) -> void:
	_add_for(actor, "%s unlocked %s" % [
			_actor_name(actor),
			_object_name(source)])


func lock_locked(source: Node, actor: Entity = null) -> void:
	_add_for(actor, "%s locked %s" % [
			_actor_name(actor),
			_object_name(source)])


func locked(source: Node, actor: Entity = null) -> void:
	_add_for(actor, "%s is locked" % _object_name(source))


func lock_failed(source: Node, actor: Entity = null, natural: int = 0,
		dc: int = 0) -> void:
	_add_for(actor, "%s failed to unlock %s (rolled %d vs DC %d)" % [
			_actor_name(actor),
			_object_name(source),
			natural,
			dc])


func trap_triggered(source: Node) -> void:
	_add_for(null, "%s triggered a trap" % _object_name(source))


func object_broken(source: Node, actor: Entity = null) -> void:
	_add_for(actor, "%s broke %s" % [
			_actor_name(actor),
			_object_name(source)])


func object_hit(actor: Entity, object_name: String, amount: int) -> void:
	_add_for(actor, "%s hits %s for %d damage" % [
			_actor_name(actor),
			object_name,
			amount])


func object_no_effect(actor: Entity, object_name: String) -> void:
	_add_for(actor, "%s hits %s, but it had no effect" % [
			_actor_name(actor),
			object_name])


func _object_name(source: Node) -> String:
	if source is Base:
		return (source as Base).get_display_name()
	if is_instance_valid(source):
		return source.name
	return "the object"


func waited(actor: Entity = null) -> void:
	_add_for(actor, "%s waits" % _actor_name(actor))


## A successful jump; [param fell_short] marks landing on the middle
## tile because the target could not be taken.
func jumped(actor: Entity = null, fell_short: bool = false) -> void:
	if fell_short:
		_add_for(actor, "%s leaps but falls short" % _actor_name(actor))
	else:
		_add_for(actor, "%s leaps" % _actor_name(actor))


## A reach strike that found nobody on its tile.
func strike_empty(actor: Entity = null) -> void:
	_add_for(actor, "%s strikes at empty air" % _actor_name(actor))


## A refused jump, with the short [param reason] from
## [method Entity.get_jump_refusal].
func jump_refused(actor: Entity = null, reason: String = "") -> void:
	_add_for(actor, "%s can't jump (%s)."
			% [_actor_name(actor), reason.to_lower()])


func door_revealed(source: Node = null) -> void:
	_add_for(source, "A door was revealed")


func teleported(actor: Entity = null) -> void:
	_add_for(actor, "%s stepped through a portal" % _actor_name(actor))


func teleport_blocked(actor: Entity = null) -> void:
	_add_for(actor, "%s is blocked by the portal" % _actor_name(actor))


func cant_reach(actor: Entity = null) -> void:
	_add_for(actor, "%s can't reach the ground" % _actor_name(actor))


func cant_take(actor: Entity = null) -> void:
	_add_for(actor, "%s can't take items" % _actor_name(actor))


func cant_throw(actor: Entity = null) -> void:
	_add_for(actor, "%s can't throw items" % _actor_name(actor))


func cant_speak(actor: Entity = null) -> void:
	if not is_instance_valid(actor) or not actor.is_playable:
		return
	_add_for(actor, "%s can't speak" % _actor_name(actor))


func nothing_to_enchant(actor: Entity = null) -> void:
	if not is_instance_valid(actor) or not actor.is_playable:
		return
	_add_for(actor, "%s has nothing to enchant" % _actor_name(actor))


func nothing_to_charge(actor: Entity = null) -> void:
	if not is_instance_valid(actor) or not actor.is_playable:
		return
	_add_for(actor, "%s has nothing to charge" % _actor_name(actor))


func nothing_to_target(actor: Entity = null) -> void:
	if not is_instance_valid(actor) or not actor.is_playable:
		return
	_add_for(actor, "%s has nothing to target" % _actor_name(actor))


## A malevolent aura from a confused Remove Curse read: deliberately generic,
## naming neither the affected item nor its new modifier.
func malevolent_aura(actor: Entity = null) -> void:
	_add_for(actor, "A malevolent aura washes over the area")


## [param actor] applied [param modifier] to [param item] by reading a scroll.
## The item is named without its modifier word, which the verb already says.
func modifier_applied(actor: Entity, item: Item,
		modifier: Helper.MysticModifier) -> void:
	var verb: String = "uncursed"
	if modifier == Helper.MysticModifier.CURSED:
		verb = "cursed"
	elif modifier == Helper.MysticModifier.BLESSED:
		verb = "blessed"
	_add_for(actor,
			"%s %s %s" % [_actor_name(actor), verb, _item_name(item, true, false)],
			"%s %s %s" % [
				_rich_actor_name(actor), verb,
				_item_name(item, true, false, true)])


func stumbled(actor: Entity = null) -> void:
	if not is_instance_valid(actor) or not actor.is_playable:
		return
	_add_for(actor, "%s stumbles" % _actor_name(actor))


func threw(actor: Entity, item: Item) -> void:
	_add_for(actor, "%s threw %s" % [_actor_name(actor), _item_name(item)],
			"%s threw %s" % [
				_rich_actor_name(actor), _item_name(item, true, true, true)])


## A thrown glass flask broke. [param target] is the entity it broke on,
## when one was hit.
func flask_broke(actor: Entity, flask: GlassFlask, target: Entity = null) -> void:
	if is_instance_valid(target):
		_add_for(actor, "%s threw %s, and the glass flask broke on %s" % [
				_actor_name(actor), _item_name(flask), _actor_name(target)],
				"%s threw %s, and the glass flask broke on %s" % [
					_rich_actor_name(actor),
					_item_name(flask, true, true, true),
					_rich_actor_name(target)])
	else:
		_add_for(actor, "%s threw %s, and the glass flask broke" % [
				_actor_name(actor), _item_name(flask)],
				"%s threw %s, and the glass flask broke" % [
					_rich_actor_name(actor),
					_item_name(flask, true, true, true)])


## The contents of a broken thrown flask affected [param target].
func flask_affected(actor: Entity, flask: Item, target: Entity) -> void:
	_add_for(actor, "%s was affected by %s" % [
			_actor_name(target), _item_name(flask)],
			"%s was affected by %s" % [
				_rich_actor_name(target), _item_name(flask, true, true, true)])


## Refusal for a single item that is too heavy to handle. Without [param item]
## this keeps the older overloaded-movement line, so existing callers that
## only report that the entity cannot move keep their wording.
func too_heavy(actor: Entity = null, item: Item = null) -> void:
	if not is_instance_valid(item):
		_add_for(actor, "%s is too heavily laden to move" % _actor_name(actor))
		return
	_add_for(actor, "%s can't lift %s because it is too heavy" % [
			_actor_name(actor), _item_name(item)],
			"%s can't lift %s because it is too heavy" % [
				_rich_actor_name(actor), _item_name(item, true, true, true)])


func blinked(actor: Entity, source: Node) -> void:
	_add_for(actor, "%s blinked through %s" % [
			_actor_name(actor),
			_object_name(source)])


func blink_blocked(actor: Entity, source: Node) -> void:
	_add_for(actor, "%s was blocked blinking through %s" % [
			_actor_name(actor),
			_object_name(source)])


func fell_in_hole(actor: Entity, _source: Node) -> void:
	_add_for(actor, "%s fell into a hole" % _actor_name(actor))


func trapped_loses_action(actor: Entity, _source: Node) -> void:
	_add_for(actor, "%s is trapped in a hole and loses the action" % _actor_name(actor))


func hole_escape_failed(actor: Entity, _source: Node) -> void:
	_add_for(actor, "%s is trapped and cannot climb out of the hole" % _actor_name(actor))


func hole_filled(source: Node) -> void:
	_add_for(source, "%s fills the hole" % _object_name(source))


func entered_dungeon(actor: Entity = null) -> void:
	_add_for(actor, "%s entered the dungeon" % _actor_name(actor))


func took_the_lead(actor: Entity = null) -> void:
	_add_for(actor, "%s took the lead" % _actor_name(actor))


func clear() -> void:
	if entries.is_empty():
		return
	entries.clear()
	rich_entries.clear()
	cleared.emit()


func _actor_name(actor: Entity) -> String:
	var who: Entity = actor if actor else speaker
	if not is_instance_valid(who):
		return "Someone"
	var who_name: String = who.get_display_name()
	return who_name if not who_name.is_empty() else "Someone"


func _rich_actor_name(actor: Entity) -> String:
	return _escape_bbcode(_actor_name(actor))


func _add_for(actor: Node, text: String, rich_text: String = "") -> void:
	if is_instance_valid(actor) and is_instance_valid(speaker):
		var actor_level: Level = Level.of(actor)
		var speaker_level: Level = Level.of(speaker)
		if actor_level and speaker_level and actor_level != speaker_level:
			return
	add(text, rich_text)


func _item_name(item: Item, with_article: bool = true,
		with_modifier: bool = true, rich_text: bool = false) -> String:
	if not is_instance_valid(item):
		return "something"
	var item_name: String = item.get_display_name()
	if item_name.is_empty():
		return "something"
	if with_modifier and item.mystic_known:
		var modifier: String = _mystic_modifier_word(item.mystic_modifier)
		if not modifier.is_empty():
			item_name = modifier + " " + item_name
	if with_article:
		item_name = "the " + item_name
	if not rich_text:
		return item_name
	var escaped_name: String = _escape_bbcode(item_name)
	var label_color: Color = item.get_label_color()
	if label_color == Color.WHITE:
		return escaped_name
	return "[color=#%s]%s[/color]" % [label_color.to_html(), escaped_name]


func _mystic_modifier_word(modifier: Helper.MysticModifier) -> String:
	match modifier:
		Helper.MysticModifier.CURSED:
			return "cursed"
		Helper.MysticModifier.BLESSED:
			return "blessed"
	return ""


func _ability_name(code: StringName) -> String:
	match code:
		&"STR":
			return "Strength"
		&"DEX":
			return "Dexterity"
		&"CON":
			return "Constitution"
		&"INT":
			return "Intelligence"
		&"WIS":
			return "Wisdom"
		&"CHA":
			return "Charisma"
	return String(code)


func _skill_name(skill: SkillData) -> String:
	if not skill.name.is_empty():
		return skill.name.to_lower()
	return String(skill.id).replace("_", " ")


func _spell_name(spell: SpellData) -> String:
	if not spell.name.is_empty():
		return spell.name
	return String(spell.id).replace("_", " ").capitalize()


func _rich_spell_name(spell: SpellData) -> String:
	if not spell:
		return "something"
	var spell_name: String = _escape_bbcode(_spell_name(spell))
	if not spell.school:
		return spell_name
	var accent_color: Color = spell.school.accent_color
	if accent_color == Color.WHITE:
		return spell_name
	return "[color=#%s]%s[/color]" % [accent_color.to_html(), spell_name]


## The wand or spell behind [param source] as it reads after a verb or
## "with": wands keep their article and label colour, spells their name,
## coloured by their school's accent colour in the rich version.
func _source_name(source: MagicSource, rich_text: bool = false) -> String:
	if source == null:
		return "something"
	if source.kind == MagicSource.Kind.SPELL:
		if not source.spell:
			return "something"
		return _rich_spell_name(source.spell) if rich_text else _spell_name(
				source.spell)
	if source.kind == MagicSource.Kind.SCROLL:
		if not source.scroll:
			return "something"
		var scroll_name: String = source.get_display_name()
		return _escape_bbcode(scroll_name) if rich_text else scroll_name
	if is_instance_valid(source.wand):
		return _item_name(source.wand, true, true, rich_text)
	return "something"


func _source_verb(source: MagicSource) -> String:
	if source != null and source.kind == MagicSource.Kind.SPELL:
		return "cast"
	if source != null and source.kind == MagicSource.Kind.SCROLL:
		return "read"
	return "zapped"


## The roll is shown as the natural die, the total modifier, the final total and
## the target's armor class, e.g. [code]d20 14 + 4 = 18 vs AC 12[/code].
func _roll_text(result: AttackResult) -> String:
	var bonus: int = result.total - result.natural
	var bonus_text: String = "+ %d" % bonus
	if bonus < 0:
		bonus_text = "- %d" % absi(bonus)
	return ("d20 %d %s = %d vs AC %d"
			% [result.natural, bonus_text, result.total, result.target_ac])


func _weapon_phrase(profile: AttackProfile, rich_text: bool = false) -> String:
	if not profile:
		return ""
	if profile.natural_attack:
		var attack_name: String = profile.natural_attack.name
		if attack_name.is_empty():
			attack_name = String(profile.natural_attack.id).replace("_", " ")
		if rich_text:
			attack_name = _escape_bbcode(attack_name)
		return " with its " + attack_name
	if not is_instance_valid(profile.weapon):
		return ""
	return " with the " + _item_name(profile.weapon, false, true, rich_text)


func _property_name(property: PropertyData) -> String:
	if not property.name.is_empty():
		return property.name
	return String(property.id).replace("_", " ")


func _affliction_name(affliction: AfflictionData) -> String:
	if not affliction:
		return "something"
	if not affliction.name.is_empty():
		return affliction.name
	return String(affliction.id).replace("_", " ").capitalize()


func _rich_affliction_name(affliction: AfflictionData) -> String:
	var affliction_name: String = _escape_bbcode(_affliction_name(affliction))
	if not affliction or affliction.accent_color == Color.WHITE:
		return affliction_name
	return "[color=#%s]%s[/color]" % [
			affliction.accent_color.to_html(), affliction_name]


func _escape_bbcode(text: String) -> String:
	return text.replace("[", "[lb]")


func _sentence(text: String) -> String:
	var line: String = text.strip_edges()
	if line.is_empty():
		return ""
	line = line.substr(0, 1).to_upper() + line.substr(1)
	if not [".", "!", "?"].has(line.substr(line.length() - 1)):
		line += "."
	return line
