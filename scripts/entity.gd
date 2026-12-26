@tool
class_name Entity
extends Base

## Attack rolls, damage and armor class are implemented by [Combat]. The action
## layer ([EntityActions]) is the only place that applies them to the world:
## melee attacks use the first equipped weapon (or an unarmed strike), and a
## player bumps into a visible hostile to attack it.
##
## Damage and death are handled by [method take_damage]. Reaching zero hit
## points sets [member is_dead] and emits [signal died]; the universe then
## removes the entity and leaves a [Corpse] behind.

enum EquipResult {
	EQUIPPED,
	UNEQUIPPED,
	REFUSED_CURSED,
	NO_BODY_PART,
	INVALID,
	REFUSED_STUNNED,
}

enum AfflictResult {
	ADDED,
	ALREADY_AFFLICTED,
	MISSING_ANATOMY,
	IMMUNE,
}

## Why [method read] refuses an item, in refusal order. [method check_read]
## returns one of these with no side effects.
enum ReadBlock {
	NONE,
	BLANK,
	BLIND,
	CONFUSED,
	ILLITERATE,
	NO_EYES,
	NO_EFFECT,
}

## Kilograms an entity can carry per point of Strength.
const CARRY_KG_PER_STRENGTH: float = 7.5
## Speed multiplier while petrifying: movement slows to a quarter of its
## encumbered speed (before the 1.0 floor in [method get_effective_speed]).
const PETRIFYING_SPEED_MULTIPLIER: float = 0.25
## Project-wide fallback when neither the entity nor its data sets a material.
const DEFAULT_HIT_MATERIAL: ShaderMaterial = preload("res://resources/materials/hit_flash.tres")
const FLOATING_LABEL_SCENE: PackedScene = preload("res://scenes/floating_label.tscn")
const LITERACY_SKILL: SkillData = preload("res://resources/skills/literacy.tres")

@export_category("Basic")
## Not all entities have a class and the player can eventually control entities
## without class.
@export var entity_class: ClassData = null
## Optional name used by the journal; falls back to the node name when empty.
@export var display_name: String = ""
@export var skin_color: Color = Color.from_string("eec099", Color.WHEAT):
	set(v):
		skin_color = v
		_set_skin_color()
@export_category("Abilities")
#@export_range(1, 30) var strength: int = 10
#@export_range(1, 30) var dexterity: int = 10
#@export_range(1, 30) var constitution: int = 10
#@export_range(1, 30) var charisma: int = 10
#@export_range(1, 30) var wisdom: int = 10
#@export_range(1, 30) var intelligence: int = 10
## This instance's difference from its kind's base scores; may be negative.
## Null means no adjustment.
@export var ability_adjust: AbilityScores = null
@export_category("Points")
@export_range(1, 40, 1) var level: int = 1:
	set(v):
		level = v
#@export var max_hit_points: int = 1
#@export var hit_points: int = 1
#@export var max_mana_points: int = 1
#@export var mana_points: int = 1
## Field-of view which is a square with size in tiles starting at the entity's
## center.
@export var fov: int = 8
@export_category("In-Game")
@export var inventory: Array[Item] = []
## Editor-authored starting items, instantiated once by
## [method materialize_loadout] at level setup (or when a spawner creates
## this entity). Runtime inventory changes never rewrite these entries.
@export var loadout: Array[LoadoutEntry] = []
## Items currently worn or wielded by this entity, keyed by body part. Slots
## that allow duplicates hold multiple independent Item nodes.
var equipment: Dictionary[AnatomyData, Array] = {}
var last_equipped_item_identities: Dictionary[AnatomyData, Dictionary] = {}
var pending_auto_slot_actions: Array[Dictionary] = []
var skills: Dictionary[SkillData, int] = {}
## Spells this entity has authored or learned (books append here). The
## full list it can cast also includes the spells granted by
## [member entity_class]; read [method get_effective_known_spells]
## instead of this array outside book-learning.
@export var known_spells: Array[SpellData] = []
## Items that this entity will auto-take when entering the same tile.
@export var auto_take: Array[ItemData] = []
## These are properties that can be added via equipped items or spells or other
## ways. Assigning a new array recomputes derived properties and re-checks which
## carried items reveal their mystic modifier.
@export var added_properties: Array[PropertyData] = []:
	set(v):
		added_properties = v
		_update_properties()
var added_resistances: Array[ResistanceEntry] = []
var active_transient_effects: Array[Dictionary] = []
## Innate property ids this entity has lost at runtime (see
## [ScrollReading.confused_enchantment]). The shared EntityData/RaceData
## and class resources are never edited; collection skips these ids for
## the entity-data, race-talent and class-feat sources only, never for
## item, added or transient grants of the same property.
var lost_innate_property_ids: Array[StringName] = []
## Innate resistance entries lost the same way, held by entry identity
## and skipped only for the entity-data and race resistance sources.
var lost_innate_resistances: Array[ResistanceEntry] = []
## Class feats whose resistance this entity has lost (see
## [ScrollReading.confused_enchantment]), held by feat identity and
## skipped only for the class-feat resistance source. A lost feat
## property is tracked separately by id in
## [member lost_innate_property_ids], so losing one side of a feat never
## loses the other.
var lost_feat_resistances: Array[FeatData] = []
## Afflictions currently carried by this entity, in the order they were added.
## Mutated only through [method add_affliction], [method remove_affliction]
## and [method clear_afflictions], which emit [signal afflictions_changed].
var afflictions: Array[AfflictionData] = []
@export var is_invisible: bool = false:
	set(v):
		is_invisible = v
		_toggle_invisible(v)
@export var is_phasing: bool = false:
	set(v):
		is_phasing = v
		_toggle_phasing(v)
@export var is_flying: bool = false:
	set(v):
		is_flying = v
		_toggle_flying(v)
## Levitation without flight: hovers and moves like flying, but the ground
## stays out of reach. Only set while not flying; see [_update_properties].
@export var is_levitating: bool = false:
	set(v):
		is_levitating = v
		_toggle_levitating(v)
## If it is not undead and it is alive then it is living. It is used for spells
## or other stuff that need to make a distinction between living and undead.
@export var is_undead: bool = false
@export_category("Mechanics")
## Logical eight-way facing. Vertical facing preserves the latest visual side.
@export var facing: Helper.Facing = Helper.Facing.SOUTH
var _visual_facing_right: bool = true
@export var team: Helper.EntityTeam = Helper.EntityTeam.NEUTRAL:
	set(v):
		if v == team:
			return
		var previous_team: Helper.EntityTeam = team
		team = v
		team_changed.emit(previous_team, v)
@export_category("Hit effect")
## Per-entity override for the damage flash. Falls back to
## [member EntityData.hit_material], then to the project default.
@export var hit_material: ShaderMaterial = null
@export var hit_duration: float = 0.25

## Final ability scores by code ([code]STR[/code], [code]DEX[/code], ...),
## computed by [_update_abilities] from the kind's base scores, this
## instance's adjustment and the race caps.
var abilities: Dictionary[StringName, int] = {}
var max_hit_points: int = 1
var hit_points: int = 1
var max_mana_points: int = 1
var mana_points: int = 1
var xp: int = 0
## Action points left in the current round. Starts empty and accumulates from
## [member speed] at the start of every round; the turn manager spends one
## action's cost per action taken.
## Rolled hit-point and mana gains of every level-up beyond the starting
## level, in order. Losing a level pops the last entry and reverses
## exactly those gains instead of rerolling.
var _level_pool_gains: Array[Dictionary] = []
var energy: int = 0
var speed_modifier: float = 0.0
var total_speed: float = 0.0
## Cached encumbrance band, recomputed whenever the inventory or the stats
## change.
var encumbrance_level: Encumbrance.EncumbranceLevel = Encumbrance.EncumbranceLevel.NONE
var _updating_encumbrance: bool = false
## Rounds accumulated towards the next natural regeneration tick. While full the
## counter stays at zero; while inhibited it neither advances nor resets.
var hp_regen_progress: int = 0
var mana_regen_progress: int = 0
## Set once hit points reach zero. Dead entities are ignored by perception and
## cannot act or be attacked.
var is_dead: bool = false
## The hole this entity is currently trapped in, or null. Cleared when the
## entity climbs out, dies, changes level, or [Hole.release] frees it.
var trapped_in: Hole = null
## Start-of-turn actions still to pass automatically because of the fall
## that trapped this entity.
var trapped_skip_actions: int = 0
var visible_notifier: VisibleOnScreenNotifier2D = null
## World-space hit point and mana bars, created at runtime for non-editor runs.
var bars: EntityBars = null
## Badges shown above the entity for transient properties that author an
## [member PropertyData.overlay_visual] (charm's heart, slowness's hourglass):
## one centred row of fixed slots, each icon carrying its turns remaining in
## its corner. Created at runtime alongside the bars. The charm heart is
## tinted by who cast it: pink for a playable caster, violet for a CPU one.
const CHARM_HEART_COLOR_PLAYABLE: Color = Color(1.0, 0.45, 0.65)
const CHARM_HEART_COLOR_CPU: Color = Color(0.65, 0.4, 1.0)
## Amber tint for slowness's white hourglass, so it reads on light tiles.
const SLOWNESS_ICON_TINT: Color = Color(1.0, 0.82, 0.45)
## Drawn icon size in world pixels; every badge slot is this wide plus a gap.
const TRANSIENT_ICON_SIZE: float = 28.0
const TRANSIENT_ICON_GAP: float = 6.0
## Clear space between the footprint's top edge and the badge row's bottom.
const TRANSIENT_ICON_ABOVE: float = 4.0
var _transient_icons: Node2D = null
## Live badges by property id, pooled across refreshes so a property change
## only repositions and retexts them instead of rebuilding nodes.
var _transient_icon_badges: Dictionary[StringName, Node2D] = {}
var is_playable: bool = false:
	set(v):
		is_playable = v
		visible_notifier = Helper.find_control(self, "VisibleOnScreenNotifier2D")
		if is_playable:
			if not visible_notifier:
				visible_notifier = VisibleOnScreenNotifier2D.new()
				add_child(visible_notifier)
			_update_mystic_knowledge()
		else:
			if visible_notifier:
				visible_notifier.queue_free()
		_refresh_bars()
var current_inventory_item: Item = null
## Cached [BrainComponent], set by the brain itself when it becomes ready. Kept
## untyped to avoid a dependency cycle between Entity and BrainComponent.
var brain: Node = null
var _resistances: Dictionary[StringName, int] = {}
## While true, [method take_damage] deals its damage without showing the
## per-hit floating label; [VolatileSystem] batches several instances
## into one summed label per application instead.
var _damage_labels_suppressed: bool = false
## Observers that have physically bumped into this entity and therefore know
## it is here even when they cannot see it (e.g. it is invisible).
var _touch_sensed_by: Dictionary[Entity, bool] = {}
var _effective_property_ids: Array[StringName] = []
var _effective_properties: Array[PropertyData] = []
var _properties_initialized: bool = false
var _loadout_materialized: bool = false

signal inventory_changed
signal team_changed(previous_team: Helper.EntityTeam, new_team: Helper.EntityTeam)
signal damaged(amount: int, source: Entity)
signal died(source: Entity)
signal leveled_up(new_level: int)
signal leveled_down(new_level: int)
signal encumbrance_changed(level: Encumbrance.EncumbranceLevel)
signal stats_changed
signal transient_effects_changed
signal afflictions_changed
signal skill_tier_changed(skill: SkillData, new_tier: SkillLevelData)
signal effective_properties_changed(
		previous_property_ids: Array[StringName],
		current_property_ids: Array[StringName])


func _set_skin_color() -> void:
	var _polygon_core: Polygon2D = Helper.find_control(self, "Polygon2D", &"Core")
	if _polygon_core:
		_polygon_core.color = skin_color
	var _polygon_chest: Polygon2D = Helper.find_control(self, "Polygon2D", &"Chest")
	if _polygon_chest:
		_polygon_chest.color = skin_color


func _ready() -> void:
	super._ready()
	_set_skin_color()
	if not Engine.is_editor_hint():
		damaged.connect(_on_damaged)
	inventory_changed.connect(_update_encumbrance)
	stats_changed.connect(_update_encumbrance)
	_update_encumbrance()
	if is_playable and not visible_notifier:
		visible_notifier = Helper.find_control(self, "VisibleOnScreenNotifier2D")
		if not visible_notifier:
			visible_notifier = VisibleOnScreenNotifier2D.new()
			add_child(visible_notifier)
		push_warning(name, " = No visible_notifier!")
	if not data:
		push_warning(name, " = No data!")
		return
	if not Engine.is_editor_hint():
		if not data.race:
			push_warning(name, " = No race!")
		if not entity_class and is_playable:
			push_warning(name, " = No entity class!")
	_toggle_invisible(is_invisible)
	_refresh_hover()
	_update_properties()
	_update_abilities()
	_init_values()
	_create_bars()


func _update_abilities() -> void:
	if not data:
		return
	if not data is EntityData:
		return
	var entity_data: EntityData = (data as EntityData)
	if not entity_data.base_abilities:
		push_warning(entity_data.name, " has no base abilities!")
		return
	# Final score = clamp(base + adjust, 1, race cap), with HARD_MAX when the
	# race sets no cap. Plain ints in a fresh dictionary: nothing here can
	# write into the shared base/cap resources.
	abilities = {}
	for code: StringName in AbilityScores.CODES:
		var cap: int = AbilityScores.HARD_MAX
		if entity_data.race and entity_data.race.ability_caps:
			var race_cap: int = entity_data.race.ability_caps.get_score(code)
			if race_cap > 0:
				cap = race_cap
		var adjust: int = ability_adjust.get_score(code) if ability_adjust else 0
		# Equipment and spell bonuses to abilities would add to adjust here.
		abilities[code] = clampi(
				entity_data.base_abilities.get_score(code) + adjust, 1, cap)


func _init_values() -> void:
	if not data:
		return
	if not data is EntityData:
		return
	var entity_data: EntityData = (data as EntityData)
	if not entity_data.race:
		push_warning(entity_data.name, " has no race!")
		return
	if not (entity_data.race is RaceData):
		push_warning(entity_data.name, " has no race!")
		return
	skills.clear()
	if entity_class:
		for class_skill: ClassSkillData in entity_class.skills:
			if class_skill and class_skill.skill:
				skills[class_skill.skill] = clampi(class_skill.starting_level,
						SkillProgression.min_value(), SkillProgression.max_value())
	_init_pools()
	total_speed = _get_total_speed()
	xp = Helper.LEVEL_CHART.get(level)


## Creates the runtime health and mana bars. Skipped in the editor, where the
## tool script must not add runtime-only nodes.
func _create_bars() -> void:
	if Engine.is_editor_hint() or bars:
		return
	bars = EntityBars.new()
	add_child(bars)
	bars.setup(self)
	_create_transient_icons()


## Creates the empty badge row above the entity. Same runtime-only lifetime
## as the bars; [_update_transient_icons] populates it per property change.
func _create_transient_icons() -> void:
	if Engine.is_editor_hint() or _transient_icons:
		return
	_transient_icons = Node2D.new()
	_transient_icons.name = "TransientIcons"
	_transient_icons.z_index = 11
	_transient_icons.visible = false
	add_child(_transient_icons)


## Rebuilds the badge row from the active transient effects: one badge per
## effective, transient-granted property with an authored
## [member PropertyData.overlay_visual], deduplicated by id with the longest
## remaining duration winning (the moment that property actually expires).
## Badges sit in a centred row above the footprint, charm first so the team
## override keeps its slot when other effects join. Called from
## [_update_properties], the funnel for every transient change.
func _update_transient_icons() -> void:
	if not _transient_icons:
		return
	var badges: Dictionary[StringName, Dictionary] = {}
	var order: Array[StringName] = []
	for active_effect: Dictionary in active_transient_effects:
		var effect: TransientEffectData = active_effect.get("effect")
		if not effect:
			continue
		var turns_remaining: int = int(active_effect.get("turns_remaining", 0))
		if turns_remaining <= 0:
			continue
		for property: PropertyData in effect.properties:
			if (not property or not property.overlay_visual
					or has_innate_property_id(property.id)
					or not has_property_id(property.id)):
				continue
			if not badges.has(property.id):
				order.append(property.id)
				badges[property.id] = {
					"property": property, "turns_remaining": turns_remaining}
			elif turns_remaining > int(badges[property.id]["turns_remaining"]):
				badges[property.id] = {
					"property": property, "turns_remaining": turns_remaining}
	if order.has(&"charm"):
		order.erase(&"charm")
		order.insert(0, &"charm")
	_transient_icons.visible = not order.is_empty() and not is_dead
	var _tile: int = maxi(tile_size, 1)
	_transient_icons.position = Vector2(
			0.0,
			-float(_tile * Helper.LENGTH) * 0.5
			- TRANSIENT_ICON_ABOVE - TRANSIENT_ICON_SIZE * 0.5)
	var _slot: float = TRANSIENT_ICON_SIZE + TRANSIENT_ICON_GAP
	var _total_width: float = _slot * float(order.size()) - TRANSIENT_ICON_GAP
	var _start_x: float = -_total_width * 0.5 + TRANSIENT_ICON_SIZE * 0.5
	for index: int in order.size():
		var property_id: StringName = order[index]
		var entry: Dictionary = badges[property_id]
		var property: PropertyData = entry["property"]
		var badge: Node2D = _get_or_create_transient_badge(property)
		badge.visible = true
		badge.position = Vector2(
				_start_x + _slot * float(index), 0.0)
		var _sprite: Sprite2D = badge.get_node("Icon") as Sprite2D
		_sprite.visible = true
		_sprite.texture = property.overlay_visual
		_sprite.modulate = _overlay_tint(property)
		var _turns_label: Label = badge.get_node("TurnsLabel") as Label
		_turns_label.text = str(int(entry["turns_remaining"]))
	for pooled_id: StringName in _transient_icon_badges.keys():
		if not order.has(pooled_id):
			var _pooled_badge: Node2D = _transient_icon_badges[pooled_id]
			_pooled_badge.visible = false
			(_pooled_badge.get_node("Icon") as Sprite2D).visible = false


## Tint for one badge's icon: charm follows its caster (see
## [method _update_transient_icons]), the white hourglass gets amber, and
## authored icons default to their own colours.
func _overlay_tint(property: PropertyData) -> Color:
	if property.id == &"charm":
		var override_index: int = _team_override_index()
		if override_index >= 0:
			var from_playable: bool = bool(active_transient_effects[
					override_index].get("team_override_source_playable", true))
			return (CHARM_HEART_COLOR_PLAYABLE if from_playable
					else CHARM_HEART_COLOR_CPU)
	elif property.id == &"slowness":
		return SLOWNESS_ICON_TINT
	return Color.WHITE


## Returns the pooled badge for [param property], creating its icon sprite
## and corner turns label on first use. Badge children are named plainly
## ("Icon", "TurnsLabel") under a root named after the property, so tests
## can address e.g. the charm sprite as "charm/Icon".
func _get_or_create_transient_badge(property: PropertyData) -> Node2D:
	if _transient_icon_badges.has(property.id):
		return _transient_icon_badges[property.id]
	var badge: Node2D = Node2D.new()
	badge.name = String(property.id)
	var _sprite: Sprite2D = Sprite2D.new()
	_sprite.name = "Icon"
	_sprite.texture = property.overlay_visual
	var _texture_size: float = 1.0
	if property.overlay_visual:
		_texture_size = float(maxi(
				property.overlay_visual.get_width(),
				property.overlay_visual.get_height()))
	_sprite.scale = Vector2.ONE * (TRANSIENT_ICON_SIZE / _texture_size)
	badge.add_child(_sprite)
	var _turns_label: Label = Label.new()
	_turns_label.name = "TurnsLabel"
	_turns_label.text = "0"
	_turns_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_turns_label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_turns_label.offset_left = TRANSIENT_ICON_SIZE * 0.5 - 30.0
	_turns_label.offset_top = TRANSIENT_ICON_SIZE * 0.5 - 18.0
	_turns_label.offset_right = TRANSIENT_ICON_SIZE * 0.5
	_turns_label.offset_bottom = TRANSIENT_ICON_SIZE * 0.5
	var _label_settings: LabelSettings = LabelSettings.new()
	_label_settings.font_size = 14
	_label_settings.font_color = Color.WHITE
	_label_settings.outline_size = 4
	_label_settings.outline_color = Color.BLACK
	_turns_label.label_settings = _label_settings
	_turns_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.add_child(_turns_label)
	badge.visible = false
	_transient_icons.add_child(badge)
	_transient_icon_badges[property.id] = badge
	return badge


## Extra upward distance a floating label must spawn to clear the badge row
## (label half-height plus margin), or zero when no badge is showing. The
## row's top sits TRANSIENT_ICON_ABOVE + TRANSIENT_ICON_SIZE above the
## footprint's top edge; the base spawn in [method show_floating_label]
## already clears the footprint by 8px, hence the difference.
func _transient_icon_lift() -> float:
	if not _transient_icons or not _transient_icons.visible:
		return 0.0
	return TRANSIENT_ICON_ABOVE + TRANSIENT_ICON_SIZE + 8.0


func _refresh_bars() -> void:
	if is_instance_valid(bars):
		bars.refresh()


## Total speed before encumbrance: the kind's speed override when set
## (> 0), otherwise the race base speed, plus the quickness property bonus
## and the slowness property penalty (they cancel out when both are held),
## and any runtime [member speed_modifier]. The single speed computation,
## used by both initialisation and property recomputation.
func _get_total_speed() -> float:
	var result: float = speed_modifier
	if not data:
		return result
	if not data is EntityData:
		return result
	var entity_data: EntityData = (data as EntityData)
	if not entity_data.race:
		return result
	if not (entity_data.race is RaceData):
		return result
	var entity_race_data: RaceData = (entity_data.race as RaceData)
	result += (entity_data.speed if entity_data.speed > 0.0
			else entity_race_data.base_speed)
	if has_property_id(&"quickness"):
		result += 2.5
	if has_property_id(&"slowness"):
		result -= 2.5
	for item: Item in get_equipped_items():
		var item_data: ItemData = item.get_item_data()
		if item_data and item_data.speed_per_enchantment != 0.0:
			result += (item_data.speed_per_enchantment
					* float(item.enchantment_level))
	return result


## Adds [param amount] experience and applies every level-up it unlocks.
## Returns how many levels were gained.
func gain_xp(amount: int) -> int:
	if amount <= 0:
		return 0
	xp += amount
	show_floating_label("+%d" % amount, Color(1.0, 0.84, 0.0))
	var gained: int = 0
	while level < Helper.level_for_xp(xp):
		_level_up()
		gained += 1
	stats_changed.emit()
	return gained


## The active hit point progression: the class's when this entity has a
## class, otherwise its kind's own. Null means no progression was authored.
func _hp_progression() -> DiceProgression:
	if entity_class:
		return entity_class.hp_progression
	if data is EntityData:
		return (data as EntityData).hp_progression
	return null


## The active mana progression, with the same class-wins rule as
## [_hp_progression].
func _mana_progression() -> DiceProgression:
	if entity_class:
		return entity_class.mana_progression
	if data is EntityData:
		return (data as EntityData).mana_progression
	return null


## Hit points gained from one level-up under [param progression]: its roll
## (0 without a progression) plus the Constitution modifier, at least 1.
func _hp_gain(progression: DiceProgression) -> int:
	var rolled: int = progression.roll_gain() if progression else 0
	return maxi(1, rolled + get_ability_modifier(&"CON"))


## Mana gained from one level-up under [param progression]. A missing
## progression, or one with neither dice nor a fixed bonus, gains nothing;
## otherwise the roll plus the Wisdom modifier, at least 0.
func _mana_gain(progression: DiceProgression) -> int:
	if not progression:
		return 0
	if progression.dice_sides <= 0 and progression.fixed_bonus == 0:
		return 0
	return maxi(0, progression.roll_gain() + get_ability_modifier(&"WIS"))


## (Re)sets the hit and mana pools from the active progressions' bases, then
## silently applies the gains for every level already granted at placement,
## so an entity starting at level N has N-1 level-ups of pools. Computed
## from scratch on every call, so repeating it never stacks gains. Emits no
## signals and shows no labels.
func _init_pools() -> void:
	var hp_progression: DiceProgression = _hp_progression()
	var mana_progression: DiceProgression = _mana_progression()
	max_hit_points = hp_progression.base if hp_progression else 1
	max_mana_points = mana_progression.base if mana_progression else 0
	hit_points = max_hit_points
	mana_points = max_mana_points
	_level_pool_gains = []
	for _level_index: int in range(maxi(level - 1, 0)):
		var gained_hit_points: int = _hp_gain(hp_progression)
		max_hit_points += gained_hit_points
		hit_points += gained_hit_points
		var gained_mana: int = _mana_gain(mana_progression)
		max_mana_points += gained_mana
		mana_points += gained_mana
		_level_pool_gains.append({
			"hit_points": gained_hit_points,
			"mana_points": gained_mana,
		})


## Expected maximum hit points: [_init_pools] computed deterministically,
## with every level-up gain replaced by its average. Identical entities
## therefore always agree, unlike their rolled [member max_hit_points].
func get_expected_max_hit_points() -> int:
	var hp_progression: DiceProgression = _hp_progression()
	var total: float = float(hp_progression.base) if hp_progression else 1.0
	var average_gain: float = hp_progression.average_gain() if hp_progression else 0.0
	var gain_per_level: float = maxf(
			1.0, average_gain + float(get_ability_modifier(&"CON")))
	for _level_index: int in range(maxi(level - 1, 0)):
		total += gain_per_level
	return roundi(total)


## Rises one level, rolling the active progression's dice. The Constitution
## modifier is added to the hit points; the Wisdom modifier to the mana.
## Properties and resistances refresh afterwards, so class feats whose
## level this level-up crosses take effect (see [method get_unlocked_feats]).
func _level_up() -> void:
	level += 1
	var gained_hit_points: int = _hp_gain(_hp_progression())
	max_hit_points += gained_hit_points
	hit_points += gained_hit_points
	var gained_mana: int = _mana_gain(_mana_progression())
	max_mana_points += gained_mana
	mana_points += gained_mana
	_level_pool_gains.append({
		"hit_points": gained_hit_points,
		"mana_points": gained_mana,
	})
	leveled_up.emit(level)
	_update_properties()


func get_move_mode() -> Helper.MoveMode:
	if is_phasing:
		return Helper.MoveMode.PHASE
	if is_flying or is_levitating:
		return Helper.MoveMode.FLY
	return Helper.MoveMode.WALK


## The reach of the weapon a melee attack would actually use: the same
## first equipped weapon [method Combat.attack_profile] picks (never a
## projectile that needs a launcher). 1 for unarmed and natural attacks.
func get_melee_reach() -> int:
	var weapon: Item = Combat.first_equipped_weapon(self)
	if weapon and weapon.data is WeaponData:
		return maxi(1, (weapon.data as WeaponData).reach)
	return 1


## Whether this entity can reach items lying on the ground. Levitating
## without flying hovers above them; flight wins over levitation, so a
## flying entity always reaches the ground.
func can_reach_ground() -> bool:
	return not is_levitating


## Whether this entity's body has a part that can take items. The part does
## not need to be free: can_take is a property of the body, not of the
## current equipment. An entity without a body cannot take.
func can_take() -> bool:
	var body: BodyData = get_body()
	if not body:
		return false
	for part: AnatomyData in body.anatomy:
		if part and part.can_take_items:
			return true
	return false


## Whether this entity's body has a part that can throw items, checked the
## same way as [method can_take].
func can_throw() -> bool:
	var body: BodyData = get_body()
	if not body:
		return false
	for part: AnatomyData in body.anatomy:
		if part and part.can_throw_items:
			return true
	return false


## Hook for future teleport immunity.
func can_be_teleported() -> bool:
	return not is_dead


func get_contact_flags() -> int:
	var flags: int = 0
	if is_phasing:
		flags |= 4
	if is_flying or is_levitating:
		flags |= 2
	if flags == 0:
		flags = 1
	return flags


## Speed after encumbrance and petrifying. [member total_speed] already
## includes the kind override, the race base speed, quickness, slowness and
## [member speed_modifier] (see [_get_total_speed]), so the slowness penalty
## is applied before the petrifying multiplier. The result never drops
## below 1.0: the floor applies once, after both multipliers, so even a
## slowed, overloaded, petrified entity still gains energy and acts
## eventually.
func get_effective_speed() -> float:
	var petrify_multiplier: float = (
			PETRIFYING_SPEED_MULTIPLIER
			if has_property_id(&"petrifying") else 1.0)
	return maxf(
			total_speed * Encumbrance.speed_multiplier(encumbrance_level)
					* petrify_multiplier,
			1.0)


## Speed used to rate this entity's challenge and XP reward: the effective
## speed without transient quickness, slowness or petrifying. Temporary
## conditions must not change what a kill pays (slowing, hastening or
## petrifying a monster before killing it cannot move its reward), while
## speed from innate, equipment, added and enchanted-item sources still
## counts. A quickness, slowness or petrifying granted only by an active
## transient effect is backed out here; one also granted by any
## non-transient source keeps counting.
func get_challenge_speed() -> float:
	var adjusted_total_speed: float = total_speed
	if (has_property_id(&"quickness")
			and not _has_non_transient_property_id(&"quickness")):
		adjusted_total_speed -= 2.5
	if (has_property_id(&"slowness")
			and not _has_non_transient_property_id(&"slowness")):
		adjusted_total_speed += 2.5
	var petrify_multiplier: float = 1.0
	if (has_property_id(&"petrifying")
			and _has_non_transient_property_id(&"petrifying")):
		petrify_multiplier = PETRIFYING_SPEED_MULTIPLIER
	return maxf(
			adjusted_total_speed
					* Encumbrance.speed_multiplier(encumbrance_level)
					* petrify_multiplier,
			1.0)


## Whether a non-transient source grants [param property_id] to this entity:
## its innate properties, race talents or unlocked class feats (see
## [method has_innate_property_id]), an equipped item, or
## [member added_properties]. Callers check effective presence first, so a
## non-transient grant suppressed from the effective set (immunity or an
## unmet anatomy flag) never reaches this question.
func _has_non_transient_property_id(property_id: StringName) -> bool:
	if has_innate_property_id(property_id):
		return true
	for item: Item in get_equipped_items():
		for property: PropertyData in item.properties:
			if property and property.id == property_id:
				return true
		if item.data is ItemData:
			for property: PropertyData in (item.data as ItemData).properties:
				if property and property.id == property_id:
					return true
	for property: PropertyData in added_properties:
		if property and property.id == property_id:
			return true
	return false


func get_display_name() -> String:
	if display_name.is_empty():
		return name
	return display_name


## Suppresses (or restores) the floating damage label of
## [method take_damage] while a caller batches several damage sources
## into one application; the caller shows the summed total itself.
func set_damage_labels_suppressed(suppressed: bool) -> void:
	_damage_labels_suppressed = suppressed


## Applies [param amount] damage from [param source]. Dead entities ignore
## further damage, and hit points never leave the [code][0, max_hit_points][/code]
## range. Returns how much damage was actually dealt.
func take_damage(amount: int, source: Entity = null) -> int:
	if is_dead or amount <= 0:
		return 0
	var previous: int = hit_points
	hit_points = clampi(hit_points - amount, 0, max_hit_points)
	var dealt: int = previous - hit_points
	if dealt > 0 and not _damage_labels_suppressed:
		show_floating_label("-%d" % dealt, Color.RED)
	# Being attacked by one's own effective team breaks a charm-like
	# override: the authored team takes over again at once.
	if (dealt > 0 and hit_points > 0 and is_instance_valid(source)
			and source != self and _team_override_index() >= 0
			and source.get_effective_team() == get_effective_team()):
		_break_team_override()
	damaged.emit(dealt, source)
	stats_changed.emit()
	if hit_points == 0:
		is_dead = true
		if trapped_in:
			trapped_in.release(self)
		_refresh_bars()
		_refresh_hover()
		died.emit(source)
	return dealt


## Applies a typed damage resistance before delegating to [method take_damage].
## Immunity emits neither damage nor hit effects.
func take_typed_damage(amount: int, type_id: StringName, source: Entity = null) -> int:
	if amount <= 0 or is_dead:
		return 0
	var resistance: int = get_resistance(type_id)
	if resistance >= 100:
		return 0
	var scaled: int = maxi(
			1,
			roundi(float(amount) * float(100 - resistance) / 100.0))
	return take_damage(scaled, source)


func get_resistance(id: StringName) -> int:
	return clampi(_resistances.get(id, 0), -200, 100)


func is_immune_to(id: StringName) -> bool:
	return get_resistance(id) >= 100


## Whether this entity currently carries [param affliction]. Afflictions are
## compared by [member BaseData.id], not by resource reference, so a different
## resource instance with the same id counts as the same affliction.
func has_affliction(affliction: AfflictionData) -> bool:
	if not affliction:
		return false
	for carried: AfflictionData in afflictions:
		if carried and carried.id == affliction.id:
			return true
	return false


## First entry of [param affliction]'s requirements that this entity's body
## lacks, compared by [member BaseData.id] and in the order the requirements
## are authored. [code]null[/code] when the affliction requires nothing or
## every requirement is present. An entity without a body lacks everything.
func get_missing_anatomy(affliction: AfflictionData) -> AnatomyData:
	if not affliction:
		return null
	var body: BodyData = get_body()
	for required_anatomy: AnatomyData in affliction.requires:
		if not required_anatomy:
			continue
		var present: bool = false
		if body:
			for present_anatomy: AnatomyData in body.anatomy:
				if present_anatomy and present_anatomy.id == required_anatomy.id:
					present = true
					break
		if not present:
			return required_anatomy
	return null


## Whether any of [param affliction]'s immunities is one this entity is fully
## resistant to (see [method is_immune_to]).
func is_immune_to_affliction(affliction: AfflictionData) -> bool:
	if not affliction:
		return false
	for immunity: ResistanceData in affliction.immunities:
		if immunity and is_immune_to(immunity.id):
			return true
	return false


## Tries to afflict this entity with [param affliction]. The outcome is
## checked in this order: already afflicted, then missing required anatomy,
## then immunity. Only [enum AfflictResult.ADDED] mutates state, emits
## [signal afflictions_changed] and journals the change (playable entities
## only). A [code]null[/code] affliction changes nothing and reports
## [enum AfflictResult.ALREADY_AFFLICTED].
func add_affliction(affliction: AfflictionData) -> AfflictResult:
	if not affliction:
		return AfflictResult.ALREADY_AFFLICTED
	if has_affliction(affliction):
		return AfflictResult.ALREADY_AFFLICTED
	if get_missing_anatomy(affliction):
		return AfflictResult.MISSING_ANATOMY
	if is_immune_to_affliction(affliction):
		return AfflictResult.IMMUNE
	afflictions.append(affliction)
	afflictions_changed.emit()
	if is_playable:
		Journal.affliction_added(self, affliction)
	return AfflictResult.ADDED


## Removes [param affliction] (matched by [member BaseData.id]) from this
## entity. Returns whether anything was removed; only an actual removal emits
## [signal afflictions_changed] and journals the change (playable entities
## only).
func remove_affliction(affliction: AfflictionData) -> bool:
	if not affliction:
		return false
	for index: int in range(afflictions.size()):
		var carried: AfflictionData = afflictions[index]
		if carried and carried.id == affliction.id:
			afflictions.remove_at(index)
			afflictions_changed.emit()
			if is_playable:
				Journal.affliction_removed(self, carried)
			return true
	return false


## Removes every carried affliction as one change: a single
## [signal afflictions_changed] emission, with one journal line per affliction
## removed (playable entities only), unless [param silent] asks for the
## removal itself to say nothing (the caller journals the batch instead).
## Does nothing when no affliction is carried.
func clear_afflictions(silent: bool = false) -> void:
	if afflictions.is_empty():
		return
	var removed_afflictions: Array[AfflictionData] = afflictions.duplicate()
	afflictions.clear()
	afflictions_changed.emit()
	if is_playable and not silent:
		for removed_affliction: AfflictionData in removed_afflictions:
			Journal.affliction_removed(self, removed_affliction)


## Every affliction this entity currently carries. Always returns a new array,
## so callers may modify their copy without touching the entity's state.
func get_afflictions() -> Array[AfflictionData]:
	return afflictions.duplicate()


## Public entry point for code-driven hit effects. An explicit override wins
## over the inspector material, which wins over the creature type's material,
## which falls back to the project default.
func play_hit_effect(material_override: ShaderMaterial = null) -> void:
	var _material: ShaderMaterial = material_override
	if not _material:
		_material = hit_material
	if not _material and data is EntityData:
		_material = (data as EntityData).hit_material
	if not _material:
		_material = DEFAULT_HIT_MATERIAL
	var animator: VisualAnimator = get_visual()
	if animator:
		animator.apply_material(_material, hit_duration)


## Own damage signal: flash first, then recoil away from the attacker if it
## still exists. A killing blow frees the entity before the flash is seen.
func _on_damaged(_amount: int, source: Entity) -> void:
	play_hit_effect()
	if not is_instance_valid(source):
		return
	var animator: VisualAnimator = get_visual()
	if animator:
		animator.play_hit(global_position - source.global_position)


## Restores [param amount] hit points, clamped to the maximum. Returns how many
## points were actually applied and emits [signal stats_changed] only when any.
func heal(amount: int) -> int:
	if amount <= 0 or is_dead:
		return 0
	var previous: int = hit_points
	hit_points = mini(hit_points + amount, max_hit_points)
	var applied: int = hit_points - previous
	if applied > 0:
		show_floating_label("+%d" % applied, Color.GREEN)
		stats_changed.emit()
	return applied


## Spends [param amount] mana points. Returns `false` and changes nothing when
## [param amount] is negative or greater than the current mana; otherwise
## subtracts the amount, emits [signal stats_changed] when any was spent and
## returns `true`.
func spend_mana(amount: int) -> bool:
	if amount < 0 or mana_points < amount:
		return false
	mana_points -= amount
	if amount > 0:
		stats_changed.emit()
	return true


## Restores [param amount] mana points, clamped to the maximum. Returns how many
## points were actually applied and emits [signal stats_changed] only when any.
func restore_mana(amount: int) -> int:
	if amount <= 0 or is_dead:
		return 0
	var previous: int = mana_points
	mana_points = mini(mana_points + amount, max_mana_points)
	var applied: int = mana_points - previous
	if applied > 0:
		show_floating_label("+%d" % applied, Color.BLUE)
		stats_changed.emit()
	return applied


func show_floating_label(text: String, label_color: Color = Color.WHITE) -> void:
	if Engine.is_editor_hint() or not is_inside_tree():
		return
	var entity_level: Level = Level.of(self)
	if not entity_level:
		return
	var resolved_universe: Universe = Universe.of(self)
	if resolved_universe:
		if not resolved_universe.is_entity_visible_to_party(self):
			return
	elif not is_playable:
		# Without a universe, party visibility cannot be proven.
		return
	var floating_label: FloatingLabel = FLOATING_LABEL_SCENE.instantiate()
	entity_level.add_child(floating_label)
	# Spawn above the transient badge row when one is showing (see
	# [_transient_icon_lift]) so damage and status labels never cross it.
	floating_label.global_position = global_position + Vector2(
			0.0,
			-(Helper.HALF_LENGTH * tile_size + 8.0) - _transient_icon_lift())
	floating_label.present(text, label_color)


## Whether natural regeneration may run. Inhibitors such as phasing stop it;
## future conditions (poison, hunger) extend this method.
func can_regenerate() -> bool:
	return not is_dead and not is_phasing


## Advances natural regeneration by one game round. While inhibited the counters
## neither advance nor reset; while a pool is full its counter stays at zero.
func tick_regeneration() -> void:
	if not can_regenerate():
		return
	if hit_points < max_hit_points:
		hp_regen_progress += 1
		var hp_interval: int = Combat.regen_interval(get_ability_modifier(&"CON"))
		if hp_regen_progress >= hp_interval:
			hp_regen_progress = 0
			heal(Combat.regen_amount(level))
	else:
		hp_regen_progress = 0
	if mana_points < max_mana_points:
		mana_regen_progress += 1
		var mana_interval: int = Combat.regen_interval(get_ability_modifier(&"WIS"))
		if mana_regen_progress >= mana_interval:
			mana_regen_progress = 0
			restore_mana(Combat.regen_amount(level))
	else:
		mana_regen_progress = 0


func get_ability_score(code: StringName) -> int:
	return abilities.get(code, 0)


## Ability modifier for [param code] ([code]STR[/code], [code]DEX[/code],
## [code]CON[/code], [code]INT[/code], [code]WIS[/code] or [code]CHA[/code]).
## Unknown codes give 0.
func get_ability_modifier(code: StringName) -> int:
	if not AbilityScores.CODES.has(code):
		return 0
	return Combat.ability_modifier(get_ability_score(code))


func get_armor_class() -> int:
	return Combat.armor_class(self)


## Innate attacks of this entity's kind: its own list when non-empty,
## otherwise its race's. Always returns a new array.
func get_natural_attacks() -> Array[NaturalAttackData]:
	var result: Array[NaturalAttackData] = []
	if not data is EntityData:
		return result
	var entity_data: EntityData = (data as EntityData)
	if not entity_data.natural_attacks.is_empty():
		result.append_array(entity_data.natural_attacks)
		return result
	if entity_data.race:
		result.append_array(entity_data.race.natural_attacks)
	return result


## Body of this entity's kind: its own body when set, otherwise its race's.
## [code]null[/code] without entity data, or when neither the kind nor its
## race defines a body.
func get_body() -> BodyData:
	if not data is EntityData:
		return null
	var entity_data: EntityData = (data as EntityData)
	if entity_data.body:
		return entity_data.body
	if entity_data.race:
		return entity_data.race.body
	return null


## Whether any part of this entity's body has the boolean anatomy property
## [param flag] (for example `&"can_see"` or `&"can_speak"`) set. An entity
## with no body has no parts and answers false.
func has_anatomy_flag(flag: StringName) -> bool:
	var body: BodyData = get_body()
	if not body:
		return false
	for part: AnatomyData in body.anatomy:
		if part and bool(part.get(flag)):
			return true
	return false


func can_see_with_body() -> bool:
	return has_anatomy_flag(&"can_see")


func can_speak_with_body() -> bool:
	return has_anatomy_flag(&"can_speak")


## Flat natural armor: the race's natural armor plus this kind's bonus.
## Zero without entity data or a race.
func get_natural_armor() -> int:
	if not data is EntityData:
		return 0
	var entity_data: EntityData = (data as EntityData)
	var natural: int = entity_data.natural_armor_bonus
	if entity_data.race:
		natural += entity_data.race.natural_armor
	return natural


func get_proficiency_bonus() -> int:
	return Combat.proficiency_bonus(level)


## Every ability code this entity is proficient in saving throws with: the
## union of its class's, its kind's and its race's authored
## [member ClassData.save_proficiencies] (in that order, de-duplicated).
## Fresh array; the shared resources are never mutated.
func get_save_proficiencies() -> Array[StringName]:
	var result: Array[StringName] = []
	if entity_class:
		_append_save_codes(result, entity_class.save_proficiencies)
	if data is EntityData:
		var entity_data: EntityData = data as EntityData
		_append_save_codes(result, entity_data.save_proficiencies)
		if entity_data.race:
			_append_save_codes(result, entity_data.race.save_proficiencies)
	return result


func _append_save_codes(result: Array[StringName],
		proficiencies: Array[AbilityData]) -> void:
	for ability: AbilityData in proficiencies:
		if ability and ability.code != &"" and not result.has(ability.code):
			result.append(ability.code)


## Whether this entity adds its proficiency bonus to saving throws of
## ability [param code] (see [method get_save_proficiencies]).
func is_save_proficient(code: StringName) -> bool:
	return get_save_proficiencies().has(code)


## This entity's saving-throw bonus for ability [param code]: ability
## modifier plus proficiency bonus when proficient (see
## [method Combat.save_bonus]).
func get_save_bonus(code: StringName) -> int:
	return Combat.save_bonus(self, code)


func get_skill_level(skill: SkillData) -> int:
	if not skill:
		return SkillProgression.min_value()
	return skills.get(skill, SkillProgression.min_value())


func get_skill_bonus(skill: SkillData) -> int:
	if not skill:
		return 0
	return SkillProgression.competency_bonus(get_skill_level(skill))


## Whether this entity can use [param item]'s required weapon or armor
## skill without the unskilled penalty: the item's category skill must be
## known at a level of 0 or more. Absent skills and negative levels are
## unskilled. Items whose data requires no skill category (or carries no
## data) can always be used. Pure check; combat still applies the actual
## penalty through [method get_skill_bonus].
func can_use_item_skill(item: Item) -> bool:
	if not is_instance_valid(item) or not item.data:
		return true
	var required_skill: SkillData = null
	if item.data is WeaponData:
		required_skill = (item.data as WeaponData).category
	elif item.data is ArmorData:
		required_skill = (item.data as ArmorData).category
	else:
		return true
	if not required_skill:
		return true
	if not skills.has(required_skill):
		return false
	return get_skill_level(required_skill) >= 0


func exercise_skill(skill: SkillData, amount: int = 1) -> void:
	if not skill:
		return
	var is_new_skill: bool = not skills.has(skill)
	var previous_level: int = SkillProgression.min_value()
	if is_new_skill:
		skills[skill] = previous_level
		if is_playable:
			Journal.skill_learned(self, skill)
	else:
		previous_level = skills[skill]
	var previous_tier: SkillLevelData = SkillProgression.tier_for(previous_level)
	var new_level: int = mini(previous_level + amount, SkillProgression.max_value())
	skills[skill] = new_level
	var new_tier: SkillLevelData = SkillProgression.tier_for(new_level)
	if previous_tier != new_tier:
		skill_tier_changed.emit(skill, new_tier)
		if is_playable:
			Journal.skill_tier_changed(self, skill, new_tier)
	stats_changed.emit()


func on_attack_evaded() -> void:
	var exercised_skills: Dictionary[SkillData, bool] = {}
	for item: Item in get_equipped_items():
		if not item.data is ArmorData:
			continue
		var armor: ArmorData = item.data as ArmorData
		if not armor.category or exercised_skills.has(armor.category):
			continue
		exercised_skills[armor.category] = true
		exercise_skill(armor.category)


## Extra Strength granted by items and other effects. Nothing feeds it yet;
## carry capacity and Strength-based rules read it once they exist.
func get_strength_bonus() -> int:
	return 0


## Kilograms this entity can carry before being encumbered.
func get_carry_capacity() -> float:
	return float(get_ability_score(&"STR") + get_strength_bonus()) * CARRY_KG_PER_STRENGTH


## Total weight in kilograms of every carried item. Equipped items count even
## when they are not listed in [member inventory].
func get_carried_weight() -> float:
	var total: float = 0.0
	var counted: Dictionary[Item, bool] = {}
	var items: Array[Item] = []
	items.append_array(inventory)
	items.append_array(get_equipped_items())
	for item: Item in items:
		if not item or counted.has(item):
			continue
		counted[item] = true
		total += item.get_total_weight()
	return total


## Records that [param observer] has bumped into this entity by touch, so it
## knows the entity is present even when sight cannot confirm it.
func mark_touch_sensed_by(observer: Entity) -> void:
	if not is_instance_valid(observer) or observer == self:
		return
	_purge_touch_sense_observers()
	_touch_sensed_by[observer] = true


## Whether [param observer] has previously bumped into this entity by touch.
func is_touch_sensed_by(observer: Entity) -> bool:
	if not is_instance_valid(observer):
		return false
	_purge_touch_sense_observers()
	return _touch_sensed_by.has(observer)


## Forgets every observer that touch-sensed this entity. Called when its
## invisibility state changes so becoming invisible again must be sensed anew.
func clear_touch_sense() -> void:
	_touch_sensed_by.clear()


func _purge_touch_sense_observers() -> void:
	for sensed_observer: Entity in _touch_sensed_by.keys():
		if not is_instance_valid(sensed_observer):
			_touch_sensed_by.erase(sensed_observer)


## [FogOfWar] owns entity visibility, concealment included (with the party
## exemption), so concealment never writes [member visible] here; it only
## keeps a concealed entity's light dark.
func _apply_concealment() -> void:
	if Engine.is_editor_hint():
		return
	_apply_concealment_light()


func _toggle_invisible(toggle: bool) -> void:
	if not polygon:
		return
	if toggle:
		polygon.self_modulate.a = 0.5
	else:
		polygon.self_modulate.a = 1.0


func _toggle_phasing(_toggle: bool) -> void:
	_refresh_hover()


func _toggle_flying(_toggle: bool) -> void:
	_refresh_hover()


func _toggle_levitating(_toggle: bool) -> void:
	_refresh_hover()


## Idle, flying and phasing are independent hover channels, so all enabled
## motions run together. The dead stop all three. Levitation shares the
## flying channel, so both together still hover exactly once.
func _refresh_hover() -> void:
	var animator: VisualAnimator = get_visual()
	if not animator:
		return
	var _alive: bool = not is_dead
	animator.set_hover_channel(VisualAnimator.Hover.IDLE, _alive)
	animator.set_hover_channel(
			VisualAnimator.Hover.FLYING, _alive and (is_flying or is_levitating))
	animator.set_hover_channel(VisualAnimator.Hover.PHASING, _alive and is_phasing)


## Appends the properties of [param source] that have not been seen yet,
## skipping any id in [param skip_ids] (lost innate properties; only the
## innate sources pass a non-empty list).
func _collect_properties(
		source: Array[PropertyData],
		result: Array[PropertyData],
		seen: Dictionary[StringName, bool],
		skip_ids: Array[StringName] = []) -> void:
	for property: PropertyData in source:
		if not property or seen.has(property.id) or skip_ids.has(property.id):
			continue
		seen[property.id] = true
		result.append(property)


## Whether any of this entity's properties has [param property_id].
## Answered from the effective-property cache maintained by
## [_update_properties] (every equipment, transient and added-property
## mutation path in game code ends there), falling back to a fresh
## [method get_properties] scan before the first update. This is called
## per tile by perception, so it must stay O(properties), not
## O(equipped items).
func has_property_id(property_id: StringName) -> bool:
	if _properties_initialized:
		return _effective_property_ids.has(property_id)
	for property: PropertyData in get_properties():
		if property.id == property_id:
			return true
	return false


## Whether this entity is paralyzed: its muscles are seized, so it cannot
## walk or attack. Hand and mouth actions (speaking, casting, reading,
## drinking, taking, equipping, dropping, throwing, zapping a wand and
## waiting) stay available; see [EntityActions].
func is_paralyzed() -> bool:
	return has_property_id(&"paralysis")


## Whether this entity may jump right now (see [method get_jump_refusal]
## for the blocking reasons). Unlike stunned elsewhere, stun is a flat
## block for jumping, by design.
func can_jump() -> bool:
	return get_jump_refusal().is_empty()


## The short reason this entity cannot jump, or an empty string when it
## can. Used as the floating-label text and in the journal line, and to
## dim the self panel's Jump row.
func get_jump_refusal() -> String:
	if has_property_id(&"stunned"):
		return "STUNNED"
	if is_flying or has_property_id(&"flight"):
		return "FLYING"
	if is_levitating or has_property_id(&"levitation"):
		return "LEVITATING"
	if is_paralyzed():
		return "PARALYZED"
	if trapped_in != null:
		return "TRAPPED"
	if Encumbrance.blocks_movement(encumbrance_level):
		return "TOO HEAVY"
	if not has_property_id(&"jumping"):
		return "CAN'T JUMP"
	return ""


## Whether this entity's authored data grants [param property_id] innately.
## Innate sources are the entity data's own properties, its race talents
## and the properties of its unlocked class feats, minus any this entity
## has lost at runtime ([member lost_innate_property_ids]). Feats count
## as innate here because they are equally permanent: transient and
## consumable grants of an innate property are no-ops, and item or
## transient sources of one are not annotated in the panel.
func has_innate_property_id(property_id: StringName) -> bool:
	if lost_innate_property_ids.has(property_id):
		return false
	if data is EntityData:
		var entity_data: EntityData = data as EntityData
		for property: PropertyData in entity_data.properties:
			if property and property.id == property_id:
				return true
		if entity_data.race:
			for property: PropertyData in entity_data.race.talents:
				if property and property.id == property_id:
					return true
	for feat: FeatData in get_unlocked_feats():
		if feat.property and feat.property.id == property_id:
			return true
	return false


## Every feat of this entity's [member entity_class] the entity's current
## level has unlocked ([member FeatData.level] at or below [member level]),
## in authored order. Empty for classless entities. Fresh array: the
## shared class resource is never mutated. Grants from these feats are
## derived from the current level wherever properties and resistances
## are collected, so they apply at placement when the starting level is
## already past the threshold and revoke when a level loss drops the
## entity back below it.
func get_unlocked_feats() -> Array[FeatData]:
	var result: Array[FeatData] = []
	if not entity_class:
		return result
	for feat: FeatData in entity_class.feats:
		if feat and feat.level <= level:
			result.append(feat)
	return result


## Property entries annotated with equipped item names and active durations.
## Entity/race innate properties intentionally have no secondary source
## annotations; properties granted by an unlocked class feat are annotated
## as "feat" instead.
func get_property_sources() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var indices: Dictionary[StringName, int] = {}
	for property: PropertyData in get_properties():
		indices[property.id] = result.size()
		result.append({
			"property": property,
			"item_names": PackedStringArray(),
			"turns_remaining": PackedInt32Array(),
		})

	for item: Item in get_equipped_items():
		var item_properties: Array[PropertyData] = item.properties.duplicate()
		if item.data is ItemData:
			item_properties.append_array((item.data as ItemData).properties)
		for property: PropertyData in item_properties:
			if not property or has_innate_property_id(property.id):
				continue
			if not indices.has(property.id):
				continue
			var source_index: int = indices[property.id]
			var entry: Dictionary = result[source_index]
			var item_names: PackedStringArray = entry["item_names"]
			var item_name: String = item.get_display_name()
			if not item_names.has(item_name):
				item_names.append(item_name)
			entry["item_names"] = item_names
			result[source_index] = entry

	for active_effect: Dictionary in active_transient_effects:
		var effect: TransientEffectData = active_effect.get("effect")
		if not effect:
			continue
		var turns_remaining: int = int(active_effect.get("turns_remaining", 0))
		var seen_effect_properties: Dictionary[StringName, bool] = {}
		for property: PropertyData in effect.properties:
			if (not property or seen_effect_properties.has(property.id)
					or has_innate_property_id(property.id)):
				continue
			seen_effect_properties[property.id] = true
			if not indices.has(property.id):
				continue
			var source_index: int = indices[property.id]
			var entry: Dictionary = result[source_index]
			var turns: PackedInt32Array = entry["turns_remaining"]
			turns.append(turns_remaining)
			entry["turns_remaining"] = turns
			result[source_index] = entry

	for feat: FeatData in get_unlocked_feats():
		var feat_property: PropertyData = feat.property
		if (not feat_property or lost_innate_property_ids.has(feat_property.id)
				or not indices.has(feat_property.id)):
			continue
		var feat_source_index: int = indices[feat_property.id]
		var feat_entry: Dictionary = result[feat_source_index]
		var feat_details: PackedStringArray = feat_entry["item_names"]
		if not feat_details.has("feat"):
			feat_details.append("feat")
			feat_entry["item_names"] = feat_details
			result[feat_source_index] = feat_entry
	return result


## Reveals the mystic modifier of every item this entity can currently perceive:
## with Beatitude every carried item, otherwise only the equipped ones. Only
## playable entities learn, and a known item is never forgotten. Returns
## whether anything was newly learned.
func _update_mystic_knowledge() -> bool:
	if Engine.is_editor_hint() or not is_playable:
		return false
	var learned_any: bool = false
	var has_beatitude: bool = has_property_id(&"beatitude")
	for item: Item in inventory:
		if not item:
			continue
		_connect_item(item)
		if _learn_mystic_modifier(
				item, has_beatitude or item.is_equipped):
			learned_any = true
	for item: Item in get_equipped_items():
		_connect_item(item)
		if _learn_mystic_modifier(item, true):
			learned_any = true
	return learned_any


## Learns mystic modifiers now (see [_update_mystic_knowledge]) and emits
## [signal inventory_changed] when anything was newly learned, so HUD rows
## pick up the revealed modifier. Callers that log their own line before
## the sense line (taking an item) defer learning to here, after that line.
func refresh_mystic_knowledge() -> void:
	if _update_mystic_knowledge():
		inventory_changed.emit()


## Marks [param item] as known when [param can_learn] is true and logs the
## reveal once. Knowledge is sticky, so this is safe to call repeatedly.
## Returns whether the item was newly learned.
func _learn_mystic_modifier(item: Item, can_learn: bool) -> bool:
	if not can_learn or not item or item.mystic_known:
		return false
	item.mystic_known = true
	if item.mystic_modifier != Helper.MysticModifier.NONE:
		Journal.sensed_mystic_modifier(item, self)
	return true


## Reveals [param item]'s modifier as learned by use (drinking or reading):
## the drank/read Journal line announces it, so no "You sense" line is
## logged. Only playable entities learn; the flag is the party's knowledge.
func reveal_mystic_on_use(item: Item) -> void:
	if not is_playable or not is_instance_valid(item):
		return
	_connect_item(item)
	item.reveal_mystic_modifier()


## Watches [param item] so later modifier or enchantment changes rebuild
## the HUD rows and derived bonuses.
func _connect_item(item: Item) -> void:
	if not item:
		return
	if not item.mystic_changed.is_connected(_on_item_mystic_changed):
		item.mystic_changed.connect(_on_item_mystic_changed)
	if not item.enchantment_changed.is_connected(_on_item_enchantment_changed):
		item.enchantment_changed.connect(_on_item_enchantment_changed)


func _on_item_mystic_changed() -> void:
	inventory_changed.emit()


func _on_item_enchantment_changed() -> void:
	_update_properties()
	stats_changed.emit()
	inventory_changed.emit()


func _update_properties() -> void:
	var previous_property_ids: Array[StringName] = _effective_property_ids.duplicate()
	var previous_properties: Array[PropertyData] = _effective_properties.duplicate()
	var current_properties: Array[PropertyData] = get_properties()
	current_properties = _purge_immunised_properties(
			current_properties, previous_property_ids)
	var current_property_ids: Array[StringName] = []
	for property: PropertyData in current_properties:
		current_property_ids.append(property.id)
	# Publish the cache before anything below consults has_property_id
	# (speed computation reads the quickness bonus from it), so this
	# update is answered from the new property set, not the previous one.
	_effective_property_ids = current_property_ids
	_effective_properties = current_properties.duplicate()

	var was_invisible: bool = is_invisible
	is_flying = false
	is_levitating = false
	is_phasing = false
	is_invisible = false
	var has_levitation: bool = false
	_update_resistances()
	total_speed = _get_total_speed()
	for property: PropertyData in current_properties:
		if property.id == &"flight":
			is_flying = true
		elif property.id == &"levitation":
			has_levitation = true
		elif property.id == &"phasing":
			is_phasing = true
		elif property.id == &"invisibility":
			is_invisible = true
	# Flight wins over levitation: a flying entity is flying only and keeps
	# its reach to the ground.
	is_levitating = has_levitation and not is_flying
	if is_invisible != was_invisible:
		clear_touch_sense()
	_update_mystic_knowledge()
	_update_transient_icons()
	if previous_property_ids != current_property_ids:
		effective_properties_changed.emit(
				previous_property_ids, current_property_ids)
	if _properties_initialized and is_playable and not Engine.is_editor_hint():
		for property: PropertyData in previous_properties:
			if not current_property_ids.has(property.id):
				Journal.property_disabled(self, property)
		for property: PropertyData in current_properties:
			if not previous_property_ids.has(property.id):
				Journal.property_enabled(self, property)
	_properties_initialized = true


## Removes what newly appeared properties immunise from this entity's own
## stores: matching [member added_properties] entries are erased, and
## active transient entries whose properties are now all suppressed (and
## which grant no resistance) are dropped. Item-granted and innate
## sources are left alone; [method get_properties] suppresses those
## without removing them, so they return when the immunity source goes
## away. Recomputes after each purge round, capped at three rounds so an
## immunity cycle cannot loop; the caller then derives flags, journal
## diffs and signals from the returned list.
func _purge_immunised_properties(
		current_properties: Array[PropertyData],
		previous_property_ids: Array[StringName]) -> Array[PropertyData]:
	for _iteration: int in 3:
		var immune_ids: Dictionary[StringName, bool] = {}
		for property: PropertyData in current_properties:
			if previous_property_ids.has(property.id):
				continue
			for immunity: PropertyData in property.immunities:
				if immunity:
					immune_ids[immunity.id] = true
		if immune_ids.is_empty():
			break
		var purged: bool = false
		for index: int in range(added_properties.size() - 1, -1, -1):
			var added: PropertyData = added_properties[index]
			if added and immune_ids.has(added.id):
				added_properties.remove_at(index)
				purged = true
		if purged:
			current_properties = get_properties()
		var effective_ids: Dictionary[StringName, bool] = {}
		for property: PropertyData in current_properties:
			effective_ids[property.id] = true
		for index: int in range(
				active_transient_effects.size() - 1, -1, -1):
			var effect: TransientEffectData = (
					active_transient_effects[index].get("effect"))
			if _is_fully_suppressed_transient(effect, effective_ids):
				active_transient_effects.remove_at(index)
				purged = true
		if not purged:
			break
		current_properties = get_properties()
	return current_properties


## Whether every property of [param effect] is suppressed (absent from
## [param effective_ids]) while the effect grants no resistance. Effects
## with no properties at all are never fully suppressed here.
func _is_fully_suppressed_transient(effect: TransientEffectData,
		effective_ids: Dictionary[StringName, bool]) -> bool:
	if not effect:
		return false
	for resistance: ResistanceData in effect.resistances:
		if resistance:
			return false
	var has_property: bool = false
	for property: PropertyData in effect.properties:
		if not property:
			continue
		has_property = true
		if effective_ids.has(property.id):
			return false
	return has_property


func _update_resistances() -> void:
	_resistances.clear()
	if data is EntityData:
		var entity_data: EntityData = data as EntityData
		_collect_resistance_entries(
				entity_data.resistances, lost_innate_resistances)
		if entity_data.race:
			_collect_resistance_entries(
					entity_data.race.resistances, lost_innate_resistances)
	for item: Item in get_equipped_items():
		if item.data is ItemData:
			_collect_resistance_entries((item.data as ItemData).resistances)
	_collect_resistance_entries(added_resistances)
	for active_effect: Dictionary in active_transient_effects:
		var effect: TransientEffectData = active_effect.get("effect")
		if effect:
			_collect_resistance_types(effect.resistances)
	# Class feats: each unlocked feat adds its resistance_percent (the
	# shared feat resource is only read; losing one records the feat in
	# lost_feat_resistances and never touches the feat's property).
	for feat: FeatData in get_unlocked_feats():
		if (not feat.resistance or feat.resistance.id == &""
				or lost_feat_resistances.has(feat)):
			continue
		var feat_resistance_id: StringName = feat.resistance.id
		_resistances[feat_resistance_id] = (
				_resistances.get(feat_resistance_id, 0)
				+ feat.resistance_percent)
	for id: StringName in _resistances:
		_resistances[id] = clampi(_resistances[id], -200, 100)


func _collect_resistance_entries(entries: Array[ResistanceEntry],
		skip_entries: Array[ResistanceEntry] = []) -> void:
	for entry: ResistanceEntry in entries:
		if not entry or not entry.type or skip_entries.has(entry):
			continue
		var id: StringName = entry.type.id
		if id == &"":
			continue
		_resistances[id] = _resistances.get(id, 0) + entry.percent


func _collect_resistance_types(types: Array[ResistanceData]) -> void:
	# Transient effects specify resistance types without a percentage.
	for resistance: ResistanceData in types:
		if not resistance or resistance.id == &"":
			continue
		# Each type therefore grants full resistance while its effect is active.
		_resistances[resistance.id] = _resistances.get(resistance.id, 0) + 100


## Recomputes the encumbrance band and reports a change only when it moves.
## Called from [signal inventory_changed] and [signal stats_changed]; the guard
## keeps a listener that changes either signal from looping back in.
func _update_encumbrance() -> void:
	if _updating_encumbrance:
		return
	_updating_encumbrance = true
	var _level: Encumbrance.EncumbranceLevel = Encumbrance.level_for(self)
	_updating_encumbrance = false
	if _level == encumbrance_level:
		return
	encumbrance_level = _level
	encumbrance_changed.emit(_level)


func _sort_equipped_items() -> void:
	if not polygon or equipment.is_empty():
		return
	# Item-to-slots and slot-to-rank maps built in one pass over the
	# equipment dictionary, instead of rescanning every body slot (with
	# an array copy per slot) for every equipped item.
	var slots_by_item: Dictionary[Item, Array] = {}
	var slot_ranks: Dictionary[AnatomyData, int] = {}
	var has_body_ranks: bool = false
	var ordered_slots: Array[AnatomyData] = []
	var body: BodyData = get_body()
	if data is EntityData and (data as EntityData).race and body:
		has_body_ranks = true
		for rank_index: int in range(body.anatomy.size()):
			var body_part: AnatomyData = body.anatomy[rank_index]
			slot_ranks[body_part] = rank_index
			ordered_slots.append(body_part)
	var seen_slots: Dictionary[AnatomyData, bool] = {}
	for part: AnatomyData in ordered_slots:
		seen_slots[part] = true
	for slot_value: Variant in equipment.keys():
		var extra_part: AnatomyData = slot_value as AnatomyData
		if not seen_slots.has(extra_part):
			ordered_slots.append(extra_part)
	for part: AnatomyData in ordered_slots:
		for value: Variant in equipment.get(part, []):
			if value is Item and is_instance_valid(value):
				var item_slots: Array = slots_by_item.get(value, [])
				if not item_slots.has(part):
					item_slots.append(part)
					slots_by_item[value] = item_slots
	var entries: Array[Dictionary] = []
	for item: Item in get_equipped_items():
		var slots: Array = slots_by_item.get(item, [])
		var draw_visual: bool = false
		var order: int = slots[0].draw_order if not slots.is_empty() else 0
		for slot: AnatomyData in slots:
			order = maxi(order, slot.draw_order)
			draw_visual = draw_visual or slot.draw_equipped_item_visual
		item.show_behind_parent = order < 0
		item.set_equipped_visual_visible(draw_visual)
		var slot_rank: int = 0
		if has_body_ranks and not slots.is_empty():
			slot_rank = slot_ranks.get(slots[0], -1)
		entries.append({"item": item, "order": order, "slot_rank": slot_rank})
	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["order"]) != int(b["order"]):
			return int(a["order"]) < int(b["order"])
		return int(a["slot_rank"]) < int(b["slot_rank"])
	)
	for entry: Dictionary in entries:
		var item: Item = entry["item"] as Item
		if item and item.get_parent() == polygon:
			polygon.move_child(item, polygon.get_child_count() - 1)


## The slot to equip into when the caller did not name one: the first empty
## compatible slot, else the first slot that holds multiple items, else the
## first slot it may displace. Returns [code]null[/code] when a cursed item
## blocks every compatible slot.
func _choose_equipment_slot(
		candidate_slots: Array[AnatomyData]) -> AnatomyData:
	var multi_slot: AnatomyData = null
	var fallback_slot: AnatomyData = null
	for slot: AnatomyData in candidate_slots:
		var slot_items: Array[Item] = get_equipped_items_in_slot(slot)
		if slot_items.is_empty():
			return slot
		if slot.allow_multiple_of_the_same:
			if not multi_slot:
				multi_slot = slot
			continue
		if fallback_slot or _slot_holds_cursed_item(slot_items):
			continue
		fallback_slot = slot
	return multi_slot if multi_slot else fallback_slot


func _slot_holds_cursed_item(slot_items: Array[Item]) -> bool:
	for equipped_item: Item in slot_items:
		if equipped_item.mystic_modifier == Helper.MysticModifier.CURSED:
			return true
	return false


## Every anatomy slot this item can use, in the entity's authored body order.
func _candidate_equipment_slots(item_data: ItemData) -> Array[AnatomyData]:
	var slots: Array[AnatomyData] = []
	if not (data is EntityData) or not (data as EntityData).race:
		return slots
	var body: BodyData = get_body()
	if not body:
		return slots
	for bodypart: AnatomyData in body.anatomy:
		if item_data.equipped_on.has(bodypart):
			slots.append(bodypart)
	if item_data.requires_all_slots and slots.size() != item_data.equipped_on.size():
		slots.clear()
	return slots


## The item worn on [param part], or [code]null[/code] when the slot is empty.
func get_equipped_item(part: AnatomyData) -> Item:
	var items: Array = equipment.get(part, [])
	for value: Variant in items:
		if is_instance_valid(value) and value is Item:
			return value as Item
	return null


## Every item occupying [param part], in equip order.
func get_equipped_items_in_slot(part: AnatomyData) -> Array[Item]:
	var result: Array[Item] = []
	for value: Variant in equipment.get(part, []):
		if is_instance_valid(value) and value is Item:
			result.append(value as Item)
	return result


## Every item currently equipped by this entity, in body order (slots
## outside the body follow in equipment order). De-duplication uses a
## dictionary seen-set: this runs inside property recomputation, which
## perception drives per tile, so it must stay linear in equipped items
## instead of rescanning the result array for every item.
func get_equipped_items() -> Array[Item]:
	var result: Array[Item] = []
	if not data:
		return result
	if not (data as EntityData).race:
		return result
	var body: BodyData = get_body()
	if not body:
		return result
	var seen_items: Dictionary[Item, bool] = {}
	var seen_slots: Dictionary[AnatomyData, bool] = {}
	for part: AnatomyData in body.anatomy:
		seen_slots[part] = true
		for value: Variant in equipment.get(part, []):
			if (value is Item and is_instance_valid(value)
					and not seen_items.has(value)):
				seen_items[value] = true
				result.append(value as Item)
	for slot_value: Variant in equipment.keys():
		var part: AnatomyData = slot_value as AnatomyData
		if seen_slots.has(part):
			continue
		for value: Variant in equipment.get(part, []):
			if (value is Item and is_instance_valid(value)
					and not seen_items.has(value)):
				seen_items[value] = true
				result.append(value as Item)
	return result


## Every body part occupied by [param item], in the entity's authored body order.
func get_item_slots(item: Item) -> Array[AnatomyData]:
	var result: Array[AnatomyData] = []
	if not item or not (data is EntityData):
		return result
	if not (data as EntityData).race:
		return result
	var body: BodyData = get_body()
	if not body:
		return result
	for part: AnatomyData in body.anatomy:
		if get_equipped_items_in_slot(part).has(item):
			result.append(part)
	return result


func make_item_stack_identity(item: Item) -> Dictionary:
	if not is_instance_valid(item):
		return {}
	return {
		"item_data": item.get_item_data(),
		"data": item.data,
		"mystic_modifier": item.mystic_modifier,
		"enchantment_level": item.enchantment_level,
		"display_name": item.get_display_name(),
	}


func item_matches_stack_identity(item: Item, identity: Dictionary) -> bool:
	if not is_instance_valid(item) or identity.is_empty():
		return false
	if (item.mystic_modifier != identity.get("mystic_modifier")
			or item.enchantment_level != identity.get("enchantment_level")):
		return false
	var item_data: ItemData = item.get_item_data()
	if item_data != identity.get("item_data"):
		return false
	if item.data != identity.get("data"):
		return false
	if item.data == null:
		return item.get_display_name() == identity.get("display_name")
	return true


func get_auto_take_identities(slot: AnatomyData) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if not is_instance_valid(slot) or not slot.auto_take_and_equip_last_equipped:
		return result
	var current_items: Array[Item] = get_equipped_items_in_slot(slot)
	if not current_items.is_empty():
		var representatives: Array[Item] = []
		for item: Item in current_items:
			var has_identity: bool = false
			for representative: Item in representatives:
				if representative.is_same_stack_as(item):
					has_identity = true
					break
			if has_identity:
				continue
			representatives.append(item)
			result.append(make_item_stack_identity(item))
		return result
	var remembered: Dictionary = last_equipped_item_identities.get(slot, {})
	if not remembered.is_empty():
		result.append(remembered.duplicate())
	return result


## Every effective property granted to this entity, deduplicated by
## [member BaseData.id]. The order of precedence is
## [member EntityData.properties], the race talents of its
## [member EntityData.race], the unlocked feats of its
## [member entity_class], the properties of every equipped item,
## [member added_properties], and finally active transient effects. Always
## returns a new array, so callers may modify their copy without touching the
## shared data resources.
##
## The collected list is filtered once (see [method _is_suppressed_property]):
## a property another collected property immunises, or whose anatomy
## requirement this body cannot meet, is suppressed here rather than
## removed from its source, so item-granted and innate properties return
## when the suppressing source goes away. Mutual immunity cycles (each
## property immunising the other) are undefined under this one pass.
func get_properties() -> Array[PropertyData]:
	var raw_result: Array[PropertyData] = []
	var seen: Dictionary[StringName, bool] = {}
	if data is EntityData:
		var entity_data: EntityData = data as EntityData
		_collect_properties(
				entity_data.properties, raw_result, seen,
				lost_innate_property_ids)
		if entity_data.race:
			_collect_properties(
					entity_data.race.talents, raw_result, seen,
					lost_innate_property_ids)
	for feat: FeatData in get_unlocked_feats():
		if feat.property:
			var feat_properties: Array[PropertyData] = [feat.property]
			_collect_properties(
					feat_properties, raw_result, seen,
					lost_innate_property_ids)
	for item: Item in get_equipped_items():
		_collect_properties(item.properties, raw_result, seen)
		if item.data and item.data is ItemData:
			if (item.data as ItemData).properties and not (item.data as ItemData).properties.is_empty():
				_collect_properties((item.data as ItemData).properties, raw_result, seen)
	_collect_properties(added_properties, raw_result, seen)
	for active_effect: Dictionary in active_transient_effects:
		var effect: TransientEffectData = active_effect.get("effect")
		if effect:
			_collect_properties(effect.properties, raw_result, seen)
	var result: Array[PropertyData] = []
	for property: PropertyData in raw_result:
		if not _is_suppressed_property(property, raw_result):
			result.append(property)
	return result


## Whether [param property] is suppressed within the collected
## [param raw_properties]: another collected property grants immunity to
## it, or its anatomy requirement is unmet. Judged against the raw list
## in one pass, so suppression never cascades within a single call.
func _is_suppressed_property(property: PropertyData,
		raw_properties: Array[PropertyData]) -> bool:
	if not PropertyGate.anatomy_met(self, property):
		return true
	for other: PropertyData in raw_properties:
		if (other and other != property
				and PropertyGate.grants_immunity_to(other, property)):
			return true
	return false


## Whether [param property] could newly be granted to this entity: the
## [PropertyGate] check passes. Pure; granting is [method try_add_property].
func can_acquire_property(property: PropertyData) -> bool:
	return PropertyGate.check(self, property) == PropertyGate.Block.NONE


## Grants [param property] to this entity at runtime, such as through a
## spell, when the [PropertyGate] allows it. A blocked grant shows the
## gate's floating label (already-held properties are silent) and stores
## nothing; an allowed grant is appended and properties are recomputed,
## which also purges anything the new property immunises. Returns whether
## the property was newly granted.
func try_add_property(property: PropertyData) -> bool:
	if not property:
		return false
	var block: PropertyGate.Block = PropertyGate.check(self, property)
	if block != PropertyGate.Block.NONE:
		var block_label: String = PropertyGate.label_for(
				self, property, block)
		if not block_label.is_empty():
			show_floating_label(block_label)
		return false
	added_properties.append(property)
	_update_properties()
	stats_changed.emit()
	return true


## Grants [param property] to this entity at runtime, such as through a
## spell. Blocked grants are refused (with a label) by
## [method try_add_property]; see there.
func add_property(property: PropertyData) -> void:
	try_add_property(property)


## Revokes a property previously granted through [method add_property].
func remove_property(property: PropertyData) -> void:
	if not property or not added_properties.has(property):
		return
	added_properties.erase(property)
	_update_properties()
	stats_changed.emit()


func face(direction: Vector2i) -> void:
	if direction == Vector2i.ZERO:
		return
	facing = Helper.facing_from_direction(direction)
	if direction.x == 0:
		return
	_visual_facing_right = direction.x > 0
	if polygon:
		polygon.scale.x = 1.0 if _visual_facing_right else -1.0


func take(item: Item) -> bool:
	if not item:
		return false
	var items: Array[Item] = [item]
	return not take_items(items).is_empty()


## Transfers multiple items into the inventory and emits one change notification.
## With [param defer_mystic_learning] the mystic reveal (and its sense line)
## is skipped here; the caller logs its own line first and then calls
## [method refresh_mystic_knowledge].
func take_items(items: Array[Item],
		defer_mystic_learning: bool = false) -> Array[Item]:
	var transferred: Array[Item] = []
	for item: Item in items:
		if not is_instance_valid(item) or inventory.has(item):
			continue
		if take_quantity(item, item.quantity) > 0:
			transferred.append(item)
	if transferred.is_empty():
		return transferred
	if not defer_mystic_learning:
		_update_mystic_knowledge()
	inventory_changed.emit()
	return transferred


## Transfers up to [param amount] copies of [param source] into the
## inventory, returning how many actually moved. Stackable sources merge
## into the first matching unequipped stack already carried, freeing the
## source node when its whole amount merges; equipped stacks are never
## merged into here, so equipping (or auto-equipping) stays its own action.
## Without a match, a partial amount splits into a new carried node and a
## whole amount moves the source node itself. Non-stackable sources always
## move whole. Like [method take_items] this is ungated and emits nothing:
## callers refresh mystic knowledge and emit [signal inventory_changed]
## (whole-stack callers unregister merged-away sources from the board in
## the same frame, before their deferred free).
func take_quantity(source: Item, amount: int) -> int:
	if not is_instance_valid(source) or inventory.has(source) or amount < 1:
		return 0
	var source_parent: Node = source.get_parent()
	if source_parent == null:
		return 0
	var transferred_amount: int = mini(amount, source.quantity)
	if transferred_amount < 1:
		return 0
	var target: Item = _find_inventory_stack(source)
	if target != null and source.is_stackable():
		if transferred_amount >= source.quantity:
			transferred_amount = target.merge_from(source)
		else:
			target.quantity += transferred_amount
			source.quantity -= transferred_amount
			return transferred_amount
		if transferred_amount < 1:
			return 0
		source_parent.remove_child(source)
		source.queue_free()
		return transferred_amount
	if transferred_amount < source.quantity:
		var piece: Item = source.split(transferred_amount)
		if piece == null:
			return 0
		inventory.append(piece)
		return transferred_amount
	source_parent.remove_child(source)
	inventory.append(source)
	return transferred_amount


## The carried stack [param source] would merge into: the first matching
## stack that is not equipped, else null. Equipped stacks are left alone so
## that equipping recovered copies remains the separate action it was
## before stacks could merge.
func _find_inventory_stack(source: Item) -> Item:
	for item: Item in inventory:
		if (is_instance_valid(item) and not item.is_equipped
				and source.is_same_stack_as(item)):
			return item
	return null


## Removes [param item] from the inventory. An equipped item is unequipped
## through the same slot-clearing path as [method equip]. Cursed items are
## refused unless [param _ignore_cursed] is set, which the universe uses when
## the entity dies.
func drop(item: Item, _ignore_cursed: bool = false) -> bool:
	if not item:
		return false
	if item.is_equipped:
		if item.mystic_modifier == Helper.MysticModifier.CURSED and not _ignore_cursed:
			return false
		if _ignore_cursed:
			force_unequip(item)
			item.is_equipped = false
		elif equip(item, true) != EquipResult.UNEQUIPPED:
			return false
	inventory.erase(item)
	item.position = position
	inventory_changed.emit()
	return true


## Stores [param effect] as one active entry when it grants a property or a
## resistance, consolidating into any active entry that grants exactly the
## same properties and resistances: the rolled duration is added to that
## entry's remaining turns instead of appending a second entry, so repeated
## applications show as one summed duration everywhere. With
## [param consolidate_refresh] the entry instead keeps the longer of its
## remaining turns and the rolled duration (steam re-exposure refreshes
## blindness rather than stacking it). When [param roll_probability] is
## set the effect only applies on a successful probability roll. Emits no
## signals and does not refresh properties; callers use
## [method apply_transient_effects] for that. A team-override effect
## (see [member TransientEffectData.team_override_to_source]) instead
## stores/replaces the single override entry: reapplication resets its
## duration to the rolled turns and its stored team to [param source]'s
## team (stealing from another team's override), playable entities are
## immune, and an entity already counting as [param source]'s team with
## no override active is unaffected (nothing is stored).
func apply_transient_effect(effect: TransientEffectData,
		roll_probability: bool = false,
		consolidate_refresh: bool = false,
		source: Entity = null) -> bool:
	if not effect:
		return false
	if roll_probability and Dice.rng.randf() > effect.probability:
		return false
	var min_turns: int = maxi(0, mini(effect.min_turns, effect.max_turns))
	var max_turns: int = maxi(0, maxi(effect.min_turns, effect.max_turns))
	if max_turns <= 0:
		return false
	var wants_team_override: bool = (effect.team_override_to_source
			and is_instance_valid(source))
	if wants_team_override:
		if is_playable:
			_show_property_block_labels(["IMMUNE"])
			return false
		if (_team_override_index() < 0
				and get_effective_team() == source.team):
			return false
	var grants_property: bool = false
	var blocked_labels: Array[String] = []
	for property: PropertyData in effect.properties:
		if not property or has_innate_property_id(property.id):
			continue
		var block: PropertyGate.Block = PropertyGate.check(self, property)
		if (block == PropertyGate.Block.ANATOMY
				or block == PropertyGate.Block.IMMUNE):
			var block_label: String = PropertyGate.label_for(
					self, property, block)
			if not block_label.is_empty():
				blocked_labels.append(block_label)
		else:
			# NONE (newly granted) and ALREADY_HAS (effective from another
			# source): the effect stores either way, consolidating into a
			# matching active entry below (durations stack, or refresh
			# under [param consolidate_refresh]). The shared effect
			# resources themselves are never mutated; suppression of a
			# blocked property inside a stored entry happens in
			# [method get_properties].
			grants_property = true
	var grants_resistance: bool = false
	for resistance: ResistanceData in effect.resistances:
		if resistance:
			grants_resistance = true
			break
	if not grants_property and not grants_resistance:
		_show_property_block_labels(blocked_labels)
		return false
	var rolled_turns: int = Dice.rng.randi_range(min_turns, max_turns)
	if wants_team_override:
		var existing_override: int = _team_override_index()
		if existing_override >= 0:
			var override_entry: Dictionary = (
					active_transient_effects[existing_override])
			override_entry["turns_remaining"] = rolled_turns
			override_entry["team_override_team"] = int(source.team)
			override_entry["team_override_source_playable"] = source.is_playable
			override_entry["fresh"] = true
			active_transient_effects[existing_override] = override_entry
			_show_property_block_labels(blocked_labels)
			return true
	var consolidated: bool = false
	for index: int in active_transient_effects.size():
		var active_effect: Dictionary = active_transient_effects[index]
		var active_data: TransientEffectData = active_effect.get("effect")
		if active_data and _same_transient_signature(active_data, effect):
			var current_turns: int = int(active_effect.get("turns_remaining", 0))
			active_effect["turns_remaining"] = (
					maxi(current_turns, rolled_turns)
					if consolidate_refresh
					else current_turns + rolled_turns)
			active_transient_effects[index] = active_effect
			consolidated = true
			break
	if not consolidated:
		var new_entry: Dictionary = {
			"effect": effect,
			"turns_remaining": rolled_turns,
			"fresh": true,
		}
		if wants_team_override:
			new_entry["team_override_team"] = int(source.team)
			new_entry["team_override_source_playable"] = source.is_playable
		active_transient_effects.append(new_entry)
	_show_property_block_labels(blocked_labels)
	return true


## Whether [param first] and [param second] grant exactly the same
## properties and resistances, compared by id in order, so an application
## of one consolidates into an active entry of the other.
func _same_transient_signature(first: TransientEffectData,
		second: TransientEffectData) -> bool:
	if first.properties.size() != second.properties.size():
		return false
	for index: int in first.properties.size():
		var first_property: PropertyData = first.properties[index]
		var second_property: PropertyData = second.properties[index]
		if (first_property == null) != (second_property == null):
			return false
		if first_property and first_property.id != second_property.id:
			return false
	if first.resistances.size() != second.resistances.size():
		return false
	for index: int in first.resistances.size():
		var first_resistance: ResistanceData = first.resistances[index]
		var second_resistance: ResistanceData = second.resistances[index]
		if (first_resistance == null) != (second_resistance == null):
			return false
		if first_resistance and first_resistance.id != second_resistance.id:
			return false
	return true


## Applies every non-null effect in [param effects] without filtering by
## mystic modifier; the caller has already selected them. Refreshes
## properties and emits once when at least one effect was applied or
## consolidated into an existing entry. [param source] is the entity the
## effects originate from, for team-override effects (see
## [method apply_transient_effect]); null applies them without an
## override.
func apply_transient_effects(effects: Array[TransientEffectData],
		roll_probability: bool = false,
		consolidate_refresh: bool = false,
		source: Entity = null) -> bool:
	if not effects:
		return false
	var any_applied: bool = false
	for effect: TransientEffectData in effects:
		if not effect:
			continue
		if apply_transient_effect(effect, roll_probability,
				consolidate_refresh, source):
			any_applied = true
	if any_applied:
		_update_properties()
		stats_changed.emit()
		transient_effects_changed.emit()
	return any_applied


## Shows one floating label per blocked property, staggered by 0.3 s so
## simultaneous blocks do not overlap. Outside the tree there is nobody
## to stagger for, so every label is attempted immediately (and
## [method show_floating_label] simply has nowhere to put it).
func _show_property_block_labels(blocked_labels: Array[String]) -> void:
	for index: int in blocked_labels.size():
		if index == 0 or not is_inside_tree():
			show_floating_label(blocked_labels[index])
		else:
			_show_property_block_label_delayed(
					blocked_labels[index], 0.3 * float(index))


func _show_property_block_label_delayed(block_text: String,
		delay: float) -> void:
	await get_tree().create_timer(delay).timeout
	if is_instance_valid(self):
		show_floating_label(block_text)


## Drinks a full flask: reveals its modifier on use and journals the drink
## (naming the liquid still inside) before its effects apply. Thrown-flask
## impacts share [method apply_consumable_effects] and neither reveal nor
## journal a drink.
func drink(item: Item) -> bool:
	if (not item is GlassFlask or not item.data is ConsumableData
			or (item as GlassFlask).liquid_amount != 100):
		return false
	var flask: GlassFlask = item as GlassFlask
	var liquid_data: ConsumableData = flask.data as ConsumableData
	var modifier: Helper.MysticModifier = flask.mystic_modifier
	reveal_mystic_on_use(flask)
	Journal.drank(self, flask)
	if flask.quantity > 1:
		# One stacked potion drunk; the remaining copies stay full.
		flask.quantity -= 1
	else:
		flask.set_liquid(null)
	apply_consumable_effects(liquid_data, modifier)
	return true


## Applies [param liquid_data]'s contents to this entity as if it had drunk
## them, selecting transient and consumable effects by
## [param mystic_modifier]. Shared by [method drink] and thrown-flask
## impacts. Returns whether anything applied; a playable entity that got
## nothing from it journals so.
func apply_consumable_effects(liquid_data: ConsumableData,
		mystic_modifier: Helper.MysticModifier) -> bool:
	if not liquid_data:
		return false
	var effect_applied: bool = false
	var blocked_labels: Array[String] = []
	for property: PropertyData in liquid_data.properties:
		if not property:
			continue
		var block: PropertyGate.Block = PropertyGate.check(self, property)
		if block == PropertyGate.Block.NONE:
			added_properties.append(property)
			effect_applied = true
		elif (block == PropertyGate.Block.ANATOMY
				or block == PropertyGate.Block.IMMUNE):
			var block_label: String = PropertyGate.label_for(
					self, property, block)
			if not block_label.is_empty():
				blocked_labels.append(block_label)
		# ALREADY_HAS (innate, held or already added) is a silent no-op.
	for resistance: ResistanceEntry in liquid_data.resistances:
		if resistance and not added_resistances.has(resistance):
			added_resistances.append(resistance)
			effect_applied = true
	for effect: TransientEffectData in liquid_data.transient_effects:
		if not effect or effect.mystic_modifier != mystic_modifier:
			continue
		if apply_transient_effect(effect):
			effect_applied = true
	# Composable effects, in authored order. Once the entity dies (for
	# example to cursed damage above) later steps no longer apply.
	for consumable_effect: ConsumableEffectData in liquid_data.effects:
		if is_dead:
			break
		if (not consumable_effect
				or consumable_effect.mystic_modifier != mystic_modifier):
			continue
		if _apply_consumable_effect(consumable_effect):
			effect_applied = true
	_show_property_block_labels(blocked_labels)
	_update_properties()
	stats_changed.emit()
	transient_effects_changed.emit()
	if not effect_applied and is_playable:
		Journal.nothing_happened(self)
	return effect_applied


## Applies one selected [class ConsumableEffectData]. Returns whether any
## state actually changed (a heal at full hit points, a drain at zero
## mana or an ability already at its cap therefore does not count).
## Playable entities journal the healed/restored/lost amounts here;
## property gains and losses from timed symptoms journal through
## [method _update_properties] afterwards, preserving drink order.
func _apply_consumable_effect(effect: ConsumableEffectData) -> bool:
	match effect.kind:
		ConsumableEffectData.Kind.HEAL_HIT_POINTS:
			var healed_amount: int = heal(effect.roll())
			if healed_amount > 0:
				Journal.potion_healed(self, healed_amount)
			return healed_amount > 0
		ConsumableEffectData.Kind.ADJUST_MAX_HIT_POINTS:
			var hp_delta: int = _adjust_max_hit_points(effect.amount)
			if hp_delta > 0:
				Journal.gained_max_hit_points(self, hp_delta)
			elif hp_delta < 0:
				Journal.lost_max_hit_points(self, -hp_delta)
			return hp_delta != 0
		ConsumableEffectData.Kind.RESTORE_MANA:
			var restored_amount: int = restore_mana(effect.roll())
			if restored_amount > 0:
				Journal.restored_mana(self, restored_amount)
			return restored_amount > 0
		ConsumableEffectData.Kind.DRAIN_MANA:
			var drain_roll: int = effect.roll()
			if drain_roll <= 0:
				return false
			var previous_mana: int = mana_points
			mana_points = maxi(0, mana_points - drain_roll)
			var drained_amount: int = previous_mana - mana_points
			if drained_amount > 0:
				Journal.lost_mana_points(self, drained_amount)
			return drained_amount > 0
		ConsumableEffectData.Kind.ADJUST_MAX_MANA:
			var mana_delta: int = _adjust_max_mana_points(effect.amount)
			if mana_delta > 0:
				Journal.gained_mana_points(self, mana_delta)
			elif mana_delta < 0:
				Journal.lost_max_mana_points(self, -mana_delta)
			return mana_delta != 0
		ConsumableEffectData.Kind.ADJUST_ABILITY:
			return _apply_ability_adjustment(effect)
		ConsumableEffectData.Kind.GAIN_LEVEL:
			return _gain_one_level(effect.random_xp_bonus)
		ConsumableEffectData.Kind.LOSE_LEVEL:
			return _lose_one_level()
		ConsumableEffectData.Kind.DAMAGE:
			var damage_roll: int = effect.roll()
			if damage_roll <= 0:
				return false
			var dealt_amount: int = 0
			if effect.damage_type:
				dealt_amount = take_typed_damage(
						damage_roll, effect.damage_type.id, null)
			else:
				dealt_amount = take_damage(damage_roll, null)
			if dealt_amount > 0:
				Journal.took_damage(self, dealt_amount)
			return dealt_amount > 0
		ConsumableEffectData.Kind.ADD_TRANSIENT:
			if not effect.transient_effect:
				return false
			return apply_transient_effect(effect.transient_effect)
		ConsumableEffectData.Kind.REMOVE_TRANSIENTS:
			return not _remove_transient_properties(
					effect.properties).is_empty()
		ConsumableEffectData.Kind.CLEAR_AFFLICTIONS:
			if afflictions.is_empty():
				return false
			clear_afflictions(true)
			Journal.afflictions_cleared(self)
			return true
	return false


## Changes [member max_hit_points] by [param amount] (floored at 1) and
## clamps the current pool into range. The current pool never grows from
## a maximum increase. Returns the actual delta.
func _adjust_max_hit_points(amount: int) -> int:
	var previous_max: int = max_hit_points
	max_hit_points = maxi(1, max_hit_points + amount)
	hit_points = clampi(hit_points, 0, max_hit_points)
	return max_hit_points - previous_max


## The [method _adjust_max_hit_points] counterpart for mana (floored at 0).
func _adjust_max_mana_points(amount: int) -> int:
	var previous_max: int = max_mana_points
	max_mana_points = maxi(0, max_mana_points + amount)
	mana_points = clampi(mana_points, 0, max_mana_points)
	return max_mana_points - previous_max


## Upper cap for [param code]: the race cap when authored, else the hard
## maximum. Mirrors [method _update_abilities].
func _ability_cap(code: StringName) -> int:
	if data is EntityData:
		var entity_data: EntityData = data as EntityData
		if entity_data.race and entity_data.race.ability_caps:
			var race_cap: int = entity_data.race.ability_caps.get_score(code)
			if race_cap > 0:
				return race_cap
	return AbilityScores.HARD_MAX


## Writes [param new_final] as the final score for [param code] by
## duplicating [member ability_adjust] first (a shared authored resource
## is never mutated) and setting the adjustment so base + adjust lands
## exactly on the clamped final. Returns the actual delta applied.
func _set_ability_final(code: StringName, new_final: int) -> int:
	var current_final: int = get_ability_score(code)
	var applied_delta: int = new_final - current_final
	if applied_delta == 0:
		return 0
	var original_adjust: int = (
			ability_adjust.get_score(code) if ability_adjust else 0)
	if ability_adjust == null:
		ability_adjust = AbilityScores.new()
	else:
		ability_adjust = ability_adjust.duplicate() as AbilityScores
	if (data is EntityData
			and (data as EntityData).base_abilities):
		var base_score: int = (
				data as EntityData).base_abilities.get_score(code)
		ability_adjust.set_score(code, new_final - base_score)
	else:
		ability_adjust.set_score(code, original_adjust + applied_delta)
	abilities[code] = new_final
	return applied_delta


## Applies an [constant ConsumableEffectData.Kind.ADJUST_ABILITY] effect:
## one random eligible ability, or every eligible ability, moved by the
## effect's signed amount clamped to [1, cap]. Eligibility is snapshotted
## before any change; raises need headroom under the cap, lowers need a
## score above the minimum.
func _apply_ability_adjustment(effect: ConsumableEffectData) -> bool:
	if effect.amount == 0 or abilities.is_empty():
		return false
	var eligible: Array[StringName] = []
	for code: StringName in AbilityScores.CODES:
		var current_score: int = get_ability_score(code)
		if effect.amount > 0 and current_score < _ability_cap(code):
			eligible.append(code)
		elif effect.amount < 0 and current_score > 1:
			eligible.append(code)
	if eligible.is_empty():
		return false
	var chosen: Array[StringName] = []
	if effect.ability_scope == ConsumableEffectData.AbilityScope.ALL:
		chosen = eligible
	else:
		chosen = [eligible[Dice.rng.randi_range(0, eligible.size() - 1)]]
	var any_applied: bool = false
	for code: StringName in chosen:
		var new_final: int = clampi(
				get_ability_score(code) + effect.amount,
				1, _ability_cap(code))
		var applied_delta: int = _set_ability_final(code, new_final)
		if applied_delta != 0:
			any_applied = true
			Journal.ability_changed(self, code, applied_delta)
	if any_applied:
		_update_abilities()
	return any_applied


## Advances one level through [method _level_up] (tracking the rolled
## pool gains for an exact later reversal) and sets XP to the new
## level's starting value, plus a random bonus strictly below the next
## level when [param random_bonus] asks for it. At the chart's maximum
## level nothing changes. Returns whether a level was gained.
func _gain_one_level(random_bonus: bool) -> bool:
	var chart_levels: Array = Helper.LEVEL_CHART.keys()
	var max_chart_level: int = (
			int(chart_levels.max()) if not chart_levels.is_empty() else level)
	if level >= max_chart_level:
		return false
	_level_up()
	var base_xp: int = int(Helper.LEVEL_CHART.get(level, xp))
	xp = base_xp
	if random_bonus and level < max_chart_level:
		var next_xp: int = int(Helper.LEVEL_CHART.get(level + 1, base_xp))
		var segment: int = maxi(next_xp - base_xp, 0)
		if segment > 0:
			xp = base_xp + Dice.rng.randi_range(0, segment - 1)
	return true


## Loses one level, reversing exactly the tracked pool gains of that
## level-up (see [member _level_pool_gains]) and setting XP to the new
## level's starting value. At level 1 only XP resets to zero.
func _lose_one_level() -> bool:
	if level <= 1:
		if xp == 0:
			return false
		xp = 0
		return true
	var gained_hit_points: int = 0
	var gained_mana: int = 0
	if not _level_pool_gains.is_empty():
		var gains: Dictionary = _level_pool_gains.pop_back()
		gained_hit_points = int(gains.get("hit_points", 0))
		gained_mana = int(gains.get("mana_points", 0))
	level -= 1
	max_hit_points = maxi(1, max_hit_points - gained_hit_points)
	hit_points = clampi(
			hit_points - gained_hit_points, 0, max_hit_points)
	max_mana_points = maxi(0, max_mana_points - gained_mana)
	mana_points = clampi(mana_points - gained_mana, 0, max_mana_points)
	xp = int(Helper.LEVEL_CHART.get(level, 0))
	leveled_down.emit(level)
	Journal.leveled_down(self, level)
	# Refresh after the journal line so class feats this level loss
	# un-crosses revoke (see [method get_unlocked_feats]).
	_update_properties()
	return true


## Removes [param properties] (matched by id) from the active timed
## symptoms only: innate, added and equipment-granted sources are never
## touched. An entry granting other properties or resistances keeps them
## on a duplicated effect resource; an entry left with neither is
## dropped. Returns the removed property ids.
func _remove_transient_properties(
		properties: Array[PropertyData]) -> Array[StringName]:
	var removed: Array[StringName] = []
	var target_ids: Dictionary[StringName, bool] = {}
	for property: PropertyData in properties:
		if property:
			target_ids[property.id] = true
	if target_ids.is_empty():
		return removed
	for index: int in range(active_transient_effects.size() - 1, -1, -1):
		var active_entry: Dictionary = active_transient_effects[index]
		var active_effect: TransientEffectData = active_entry.get("effect")
		if not active_effect:
			continue
		var remaining: Array[PropertyData] = []
		var removed_here: bool = false
		for property: PropertyData in active_effect.properties:
			if property and target_ids.has(property.id):
				removed_here = true
				if not removed.has(property.id):
					removed.append(property.id)
			elif property:
				remaining.append(property)
		if not removed_here:
			continue
		if remaining.is_empty() and active_effect.resistances.is_empty():
			active_transient_effects.remove_at(index)
		else:
			var trimmed: TransientEffectData = (
					active_effect.duplicate() as TransientEffectData)
			trimmed.properties = remaining
			active_entry["effect"] = trimmed
			active_transient_effects[index] = active_entry
	return removed


## The team this entity currently counts as for hostility: the source team
## stored by an active team-override transient effect (see
## [member TransientEffectData.team_override_to_source]), or the authored
## [member team] when none is active. The authored [member team] itself
## never changes, so party membership is unaffected by an override and
## expiry simply drops it.
func get_effective_team() -> Helper.EntityTeam:
	var override_index: int = _team_override_index()
	if override_index >= 0:
		return active_transient_effects[override_index].get(
				"team_override_team", int(team)) as Helper.EntityTeam
	return team


## Index of the active transient entry carrying a team override, or -1.
func _team_override_index() -> int:
	for index: int in active_transient_effects.size():
		if active_transient_effects[index].has("team_override_team"):
			return index
	return -1


## Drops the active team override (charm), restoring the authored team as
## the effective one. Returns whether an override was removed. Used when
## an entity counting as the target's own effective team attacks it.
func _break_team_override() -> bool:
	var override_index: int = _team_override_index()
	if override_index < 0:
		return false
	active_transient_effects.remove_at(override_index)
	_update_properties()
	stats_changed.emit()
	transient_effects_changed.emit()
	var who: String = display_name if not display_name.is_empty() else String(name)
	Journal.add("%s is no longer charmed." % who)
	return true


func get_active_transient_effects() -> Array[Dictionary]:
	return active_transient_effects.duplicate()


## Advances timed effects after this entity spends an action. Newly applied
## effects skip their first action boundary so they last for the full duration.
func tick_transient_effects() -> void:
	var changed: bool = false
	for index: int in range(active_transient_effects.size() - 1, -1, -1):
		var active_effect: Dictionary = active_transient_effects[index]
		if bool(active_effect.get("fresh", false)):
			active_effect["fresh"] = false
			active_transient_effects[index] = active_effect
			continue
		var turns_remaining: int = int(active_effect.get("turns_remaining", 0)) - 1
		if turns_remaining <= 0:
			active_transient_effects.remove_at(index)
		else:
			active_effect["turns_remaining"] = turns_remaining
			active_transient_effects[index] = active_effect
		changed = true
	if not changed:
		return
	_update_properties()
	stats_changed.emit()
	transient_effects_changed.emit()


## Every body slot the player may choose from when equipping [param item].
## Returns an empty array when there is nothing to choose: the item is already
## equipped, it only fits one slot, or it must occupy all of its slots at once.
func get_equip_slot_choices(item: Item) -> Array[AnatomyData]:
	var slots: Array[AnatomyData] = []
	if (not is_instance_valid(item) or item.is_equipped or not item.data
			or not item.data is ItemData or not inventory.has(item)):
		return slots
	var item_data: ItemData = item.data as ItemData
	if item_data.requires_all_slots:
		return slots
	slots = _candidate_equipment_slots(item_data)
	if slots.size() <= 1:
		slots.clear()
	return slots


## Also acts as the unequip action.
## If an item is [Helper.MysticModifier.CURSED] then it can't be unequiped.
## Equipping an item reveals its true mystic modifier to a playable entity.
## Without [param preferred_slot] the first free compatible slot is used, so an
## item that fits several slots (rings, wands) does not displace one that is
## already worn. When every compatible slot is occupied the first one is
## displaced.
func equip(
		item: Item,
		preserve_last_equipped: bool = false,
		preferred_slot: AnatomyData = null,
		merge_matching_equipped_stack: bool = false) -> EquipResult:
	if not data:
		return EquipResult.INVALID
	if not (data as EntityData).race:
		return EquipResult.INVALID
	if not get_body():
		return EquipResult.INVALID
	if not item:
		return EquipResult.INVALID
	if not item.data:
		return EquipResult.INVALID
	if not inventory.has(item):
		return EquipResult.INVALID
	if not polygon:
		return EquipResult.INVALID
	var result: EquipResult = EquipResult.INVALID
	# Unequip item.
	if item.is_equipped:
		if item.mystic_modifier == Helper.MysticModifier.CURSED:
			result = EquipResult.REFUSED_CURSED
		else:
			var previously_equipped_slots: Array[AnatomyData] = (
					get_item_slots(item))
			if not force_unequip(item):
				return result
			if not preserve_last_equipped:
				for slot: AnatomyData in previously_equipped_slots:
					if (slot.auto_take_and_equip_last_equipped
							and get_equipped_items_in_slot(slot).is_empty()):
						last_equipped_item_identities.erase(slot)
			else:
				# Refresh the remembered identity at unequip time, so a
				# stack enchanted while equipped is remembered at its
				# current level rather than its equip-time level.
				for slot: AnatomyData in previously_equipped_slots:
					if (slot.auto_take_and_equip_last_equipped
							and get_equipped_items_in_slot(slot).is_empty()):
						last_equipped_item_identities[slot] = (
								make_item_stack_identity(item))
			result = EquipResult.UNEQUIPPED
	else:
		if not item.data is ItemData:
			return EquipResult.INVALID
		var item_data: ItemData = item.data as ItemData
		if item_data.equipped_on.is_empty():
			return EquipResult.INVALID
		var candidate_slots: Array[AnatomyData] = (
				_candidate_equipment_slots(item_data))
		if candidate_slots.is_empty():
			result = EquipResult.NO_BODY_PART
		else:
			var target_slots: Array[AnatomyData] = []
			if item_data.requires_all_slots:
				target_slots.append_array(candidate_slots)
			elif preferred_slot and candidate_slots.has(preferred_slot):
				# An explicit choice wins even when the slot is occupied.
				target_slots.append(preferred_slot)
			else:
				var chosen_slot: AnatomyData = _choose_equipment_slot(
						candidate_slots)
				if chosen_slot:
					target_slots.append(chosen_slot)
			if target_slots.is_empty():
				result = EquipResult.REFUSED_CURSED
			else:
				var can_merge_equipped_stack: bool = merge_matching_equipped_stack
				if can_merge_equipped_stack:
					for slot: AnatomyData in target_slots:
						if not slot.allow_multiple_of_the_same:
							can_merge_equipped_stack = false
							break
						for equipped_item: Item in get_equipped_items_in_slot(slot):
							if not equipped_item.is_same_stack_as(item):
								can_merge_equipped_stack = false
								break
						if not can_merge_equipped_stack:
							break
				var displaced: Array[Item] = []
				if not can_merge_equipped_stack:
					for slot: AnatomyData in target_slots:
						for equipped_item: Item in get_equipped_items_in_slot(slot):
							if not displaced.has(equipped_item):
								displaced.append(equipped_item)
				var blocked_by_curse: bool = false
				for equipped_item: Item in displaced:
					if equipped_item.mystic_modifier == Helper.MysticModifier.CURSED:
						blocked_by_curse = true
						break
				if blocked_by_curse:
					result = EquipResult.REFUSED_CURSED
				else:
					var items_to_equip: Array[Item] = [item]
					var can_equip_stack: bool = true
					for slot: AnatomyData in target_slots:
						if not slot.allow_multiple_of_the_same:
							can_equip_stack = false
							break
					if can_equip_stack:
						for inventory_item: Item in inventory:
							if (inventory_item != item
									and not inventory_item.is_equipped
									and inventory_item.is_same_stack_as(item)):
								items_to_equip.append(inventory_item)
					for equipped_item: Item in displaced:
						force_unequip(equipped_item)
					for item_to_equip: Item in items_to_equip:
						for slot: AnatomyData in target_slots:
							var slot_items: Array = equipment.get(slot, [])
							if not equipment.has(slot):
								slot_items = []
								equipment[slot] = slot_items
							if not slot_items.has(item_to_equip):
								slot_items.append(item_to_equip)
							if slot.auto_take_and_equip_last_equipped:
								last_equipped_item_identities[slot] = (
										make_item_stack_identity(item_to_equip))
						item_to_equip.is_equipped = true
						item_to_equip.position = (
								item_to_equip.equipped_offset_override
								if item_data.requires_all_slots
								else target_slots[0].equipped_offset)
						polygon.add_child(item_to_equip)
					result = EquipResult.EQUIPPED
	_update_properties()
	inventory_changed.emit()
	_sort_equipped_items()
	return result


## Clears the slot holding [param item] regardless of its mystic modifier.
## Returns whether the item was equipped. Used by [method drop] on death, where
## the cursed rule no longer applies.
func force_unequip(item: Item) -> bool:
	if not item:
		return false
	var slots: Array[AnatomyData] = get_item_slots(item)
	if slots.is_empty():
		return false
	for slot: AnatomyData in slots:
		var slot_items: Array = equipment.get(slot, [])
		slot_items.erase(item)
		if slot_items.is_empty():
			equipment.erase(slot)
	item.is_equipped = false
	if polygon and item.get_parent() == polygon:
		polygon.remove_child(item)
	item.set_equipped_visual_visible(true)
	_sort_equipped_items()
	return true


## Instantiates every authored [member loadout] entry once: each copy
## becomes an individual item in [member inventory] with the entry's
## overrides applied (a stackable entry becomes one node carrying the
## rolled quantity instead), and copies of entries marked equipped are
## equipped into their selected slot(s) (the first slot when several are
## authored, or every candidate slot for items that require all of theirs).
## All copies of an entry are appended before any equipping, so an equipped
## entry equips its whole matching stack. Carried copies start
## unrevealed unless marked identified (the usual beatitude rule still
## applies through [method _update_mystic_knowledge]); equipped copies
## are revealed. Choice groups ([member LoadoutEntry.alternatives])
## materialize exactly one uniformly picked alternative, and quantities
## roll once per entry inside its authored range; neither roll consumes
## the shared random source when the outcome is fixed. Rolls and picks
## are computed into locals only, so shared entry resources (for example
## through a [ClassData]) are never mutated and every entity rolls
## independently. Returns the created items; later calls return an empty
## array. Intended callers are level setup for manually authored scenes,
## [class EntitySpawner] for spawned entities, and future generators.
## [param rng] defaults to the shared [member Dice.rng]. Entries authored
## on [member entity_class] materialize before this entity's own entries,
## so the entity's entries win contested equip slots.
func materialize_loadout(rng: RandomNumberGenerator = null) -> Array[Item]:
	var created: Array[Item] = []
	if _loadout_materialized:
		return created
	_loadout_materialized = true
	var roller: RandomNumberGenerator = rng if rng else Dice.rng
	# The class kit (when the entity has a class) materializes first and
	# the entity's own entries afterwards, so the entity's entries win
	# contested equip slots: [method equip] displaces the occupant when
	# every compatible slot is taken, making the later entry the final
	# authority in a slot.
	var authored_entries: Array[LoadoutEntry] = []
	if entity_class:
		authored_entries.append_array(entity_class.loadout)
	authored_entries.append_array(loadout)
	for entry: LoadoutEntry in authored_entries:
		if not entry:
			continue
		var concrete_entry: LoadoutEntry = LoadoutItems.resolve_entry(
				entry, roller, name)
		if not concrete_entry:
			continue
		created.append_array(
				_materialize_loadout_entry(concrete_entry, roller))
	if not created.is_empty():
		_update_mystic_knowledge()
		inventory_changed.emit()
	return created


## Instantiates [param entry]'s rolled number of copies (through
## [LoadoutItems]) into [member inventory], equipping them afterwards
## when the entry asks for it. Returns the created items.
func _materialize_loadout_entry(entry: LoadoutEntry,
		rng: RandomNumberGenerator) -> Array[Item]:
	var created: Array[Item] = []
	var instances: Array[Item] = LoadoutItems.instantiate_entry(
			entry, rng, name)
	for item: Item in instances:
		if not inventory.has(item):
			inventory.append(item)
			created.append(item)
	if entry.equipped:
		var preferred_slot: AnatomyData = (
				entry.slots[0] if not entry.slots.is_empty() else null)
		for item: Item in instances:
			if item.is_equipped:
				continue
			if equip(item, false, preferred_slot) != EquipResult.EQUIPPED:
				var equip_warning: String = (
						"%s could not equip loadout item %s; "
						+ "leaving it carried.")
				push_warning(equip_warning % [name, item.get_display_name()])
		for item: Item in instances:
			if item.is_equipped:
				item.mystic_known = true
	return created


## Why reading [param item] would be refused, or [constant ReadBlock.NONE]
## when it may be read. This check is pure: it changes no skills, journal
## lines, labels or turn state, so callers may probe it before resolving
## (for example before opening a panel that a dismissed read must not pay
## Literacy XP for). Refusal order: blank scroll (nothing written at
## all), blindness, confusion (books only), missing Literacy, no body part
## that can see, then the scroll effect rule. The scroll effect rule only
## applies to MAGIC scrolls read unconfused: non-MAGIC scrolls have their
## own reading paths, and a confused MAGIC read resolves (or fizzles)
## through its confused effects instead.
func check_read(item: Item) -> ReadBlock:
	if (is_instance_valid(item) and item.data is ScrollData
			and (item.data as ScrollData).behavior
					== ScrollData.Behavior.BLANK):
		return ReadBlock.BLANK
	if has_property_id(&"blindness"):
		return ReadBlock.BLIND
	if (is_instance_valid(item) and item.data is BookData
			and has_property_id(&"confusion")):
		return ReadBlock.CONFUSED
	if not skills.has(LITERACY_SKILL):
		return ReadBlock.ILLITERATE
	if not can_see_with_body():
		return ReadBlock.NO_EYES
	if (is_instance_valid(item) and item.data is ScrollData
			and (item.data as ScrollData).behavior
					== ScrollData.Behavior.MAGIC
			and not has_property_id(&"confusion")):
		var effect: MysticEffectData = _scroll_effect_for_read(item)
		if not effect or effect.get_kind() == MagicEffectData.Kind.NONE:
			return ReadBlock.NO_EFFECT
		if effect.get_target_kind() != Helper.SpellTarget.SELF:
			return ReadBlock.NO_EFFECT
	return ReadBlock.NONE


## The effect a scroll read would pick for the item's mystic modifier, or
## null when [param item] is not a scroll.
func _scroll_effect_for_read(item: Item) -> MysticEffectData:
	if (not is_instance_valid(item) or not item.data
			or not (item.data is ScrollData)):
		return null
	var scroll: ScrollData = item.data as ScrollData
	return MysticEffectData.pick(scroll.effects, item.mystic_modifier)


## Reads a book (learning its spell and gaining mana) or readies a scroll
## for [EntityActions] to resolve and consume. Scrolls only read
## successfully with a pickable SELF-targeted effect for the item's mystic
## modifier; effectless scrolls and targeted effects change nothing (and
## do not exercise Literacy). Refusals cost no turn (the caller spends it)
## and are reported by [method check_read]'s block.
func read(item: Item) -> bool:
	if (not is_instance_valid(item) or not item.data
			or not (item.data is BookData or item.data is ScrollData)):
		return false
	if check_and_report_read_block(item):
		return false
	commit_read(item)
	return true


## Runs [method check_read] and, when the read is blocked, emits the
## refusal feedback (journal line and any floating label) exactly as
## [method read] does. Returns whether the read is blocked. Callers with
## their own resolution paths (scroll behaviours) use this to gate on the
## check without committing Literacy XP yet; see [method commit_read].
func check_and_report_read_block(item: Item) -> bool:
	var read_block: ReadBlock = check_read(item)
	if read_block == ReadBlock.NONE:
		return false
	match read_block:
		ReadBlock.BLANK:
			Journal.nothing_written(self)
		ReadBlock.BLIND:
			Journal.cannot_see(self)
		ReadBlock.CONFUSED:
			show_floating_label("CONFUSED")
			Journal.confused(self)
		ReadBlock.ILLITERATE:
			Journal.cannot_read(self)
		ReadBlock.NO_EYES:
			show_floating_label("NO EYES")
			Journal.no_eyes(self)
		ReadBlock.NO_EFFECT:
			var effect: MysticEffectData = _scroll_effect_for_read(item)
			if (effect
					and effect.get_kind() != MagicEffectData.Kind.NONE
					and effect.get_target_kind()
							!= Helper.SpellTarget.SELF):
				Journal.add(
						"The scroll's magic needs a target "
						+ "and nothing happens yet")
		_:
			pass
	return true


## Announces a committed read: reveals the modifier on use (playable only,
## without a "You sense" line) and writes the read Journal line, so it
## precedes every result line of the read.
func announce_read(item: Item) -> void:
	if not is_instance_valid(item):
		return
	reveal_mystic_on_use(item)
	Journal.read_item(self, item)


## Every spell this entity can cast: its own authored and learned
## [member known_spells] first, then the spells granted by
## [member entity_class] that are not already present, in authored
## order. Deduplication is by spell resource identity, nulls are
## skipped, and a fresh array is returned: the authored lists (this
## entity's and the shared class's) are never rewritten, so granting a
## class never has to copy spells into the entity. Classless entities
## simply get their own list.
func get_effective_known_spells() -> Array[SpellData]:
	var result: Array[SpellData] = []
	for spell: SpellData in known_spells:
		if spell and not result.has(spell):
			result.append(spell)
	if entity_class:
		for spell: SpellData in entity_class.known_spells:
			if spell and not result.has(spell):
				result.append(spell)
	return result


## Whether [param spell] is among this entity's
## [method get_effective_known_spells], including spells known only
## through its class.
func knows_spell(spell: SpellData) -> bool:
	return spell != null and get_effective_known_spells().has(spell)


## Commits a read that [method check_read] cleared: announces it, exercises
## Literacy and, for a book, learns its spell and applies its mana changes.
## Scrolls only announce and exercise Literacy here; [EntityActions]
## resolves and consumes them, after this commit. Callers that only probe
## eligibility must call [method check_read] alone so no Literacy XP is
## granted until the read actually commits.
func commit_read(item: Item) -> void:
	if not is_instance_valid(item) or not item.data:
		return
	announce_read(item)
	exercise_skill(LITERACY_SKILL)
	if item.data is BookData:
		var book: BookData = item.data as BookData
		var spell: SpellData = book.grants
		if spell:
			if knows_spell(spell):
				exercise_skill(spell.school, 200)
			else:
				known_spells.append(spell)
				if spell.school and not skills.has(spell.school):
					exercise_skill(spell.school, 0)
				Journal.spell_learned(self, spell)
				stats_changed.emit()

		var mana_points_increased: int = randi_range(
				book.min_mana_points_increase,
				book.max_mana_points_increase)
		max_mana_points += mana_points_increased
		if mana_points_increased > 0:
			Journal.gained_mana_points(self, mana_points_increased)
		var mana_recovered: int = restore_mana(randi_range(
				book.min_mana_points_recovery,
				book.max_mana_points_recovery))
		if mana_points_increased != 0 and mana_recovered == 0:
			stats_changed.emit()
