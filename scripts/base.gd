@tool
class_name Base
extends Area2D

signal walkability_changed
signal blocks_sight_changed
signal concealed_changed(is_concealed: bool)

@export var data: BaseData:
	set(v):
		data = v
		_on_data_changed()
@export var tile_size: int = 1
@export var walkable: bool = true:
	set(v):
		if v == walkable:
			return
		walkable = v
		walkability_changed.emit()
@export var blocks_sight: bool = false:
	set(v):
		if v == blocks_sight:
			return
		blocks_sight = v
		blocks_sight_changed.emit()
@export var lock_data: LockData = null
## Hit points of a breakable object; reaching 0 destroys it (see
## [method damage_object_typed]). 0 means unbreakable. Setting it (re)syncs
## [member current_hp] to the new maximum, for authored scenes and tests.
@export var max_hp: int = 0:
	set(value):
		max_hp = value
		current_hp = value
## Material whose damage modifiers scale typed damage against this object
## and whose flammability decides whether it can burn, as on terrain.
@export var object_material: MaterialData = null
@export var pushable: bool = false
## Whether a reflectable projectile that stops at this element is reflected
## back along its incoming line instead of damaging it. Only consulted at
## the cell where a trace stops; a walkable element the projectile passes
## through never reflects. See [method Board.is_reflective_at].
@export var reflective: bool = false
@export var drops: Array[Item] = []
## Whether this node is concealed: hidden from the player even when no fog of
## war tile obscures it. Concealment is presentation and player-knowledge
## only; the element stays on the board with its full logic.
## TODO: CPU (Limbo) awareness of concealed elements is pending; brains and
## [Perception] still treat concealed elements as ordinary board occupants.
@export var concealed: bool = false:
	set(v):
		if v == concealed:
			return
		concealed = v
		_apply_concealment()
		concealed_changed.emit(v)
## Whether this node takes part in the board logic (the "Elements" group).
## Purely visual children of other elements should opt out.
@export var in_board: bool = true
@export var color: Color = Color.DARK_KHAKI:
	set(v):
		color = v
		if polygon:
			polygon.color = color

var collision: CollisionShape2D = null
var polygon: Polygon2D = null
var light: PointLight2D = null
## The last state passed to [method toggle_light], reapplied whenever
## concealment changes so a concealed element's light never shines.
var _light_requested: bool = false
var occluder: LightOccluder2D = null
var create_polygon: bool = true
var create_occluder: bool = false
## Lazily created visual-only animator. Null in the editor.
var visual: VisualAnimator = null
## Authored light position, so visual offsets can be added without drifting.
var light_base_position: Vector2 = Vector2.ZERO
var lock_state: LockState = null
## Hit points left; [member max_hp]'s setter keeps it synced while intact.
var current_hp: int = 0
var _visual_state_nodes: Dictionary[StringName, Node2D] = {}


func _ready() -> void:
	if in_board:
		add_to_group(&"Elements")
	if lock_data and not lock_state:
		lock_state = LockState.new()
		lock_state.locked = true
	if lock_state:
		if not lock_state.locked_changed.is_connected(_on_lock_state_changed):
			lock_state.locked_changed.connect(_on_lock_state_changed)
		_sync_walkability()
	var visual_state_root: Node2D = get_node_or_null("VisualStates") as Node2D
	collision = Helper.find_control(self, "CollisionShape2D")
	polygon = _find_default_polygon(self, visual_state_root)
	if not polygon:
		if create_polygon:
			if not Engine.is_editor_hint():
				polygon = Polygon2D.new()
				polygon.polygon = [(Vector2.UP + Vector2.LEFT) * Helper.HALF_LENGTH, 
						(Vector2.UP + Vector2.RIGHT) * Helper.HALF_LENGTH, 
						(Vector2.DOWN + Vector2.RIGHT) * Helper.HALF_LENGTH, 
						(Vector2.DOWN + Vector2.LEFT) * Helper.HALF_LENGTH] 
				polygon.color = color
				add_child(polygon)
	_cache_visual_states(visual_state_root)
	occluder = Helper.find_control(self, "LightOccluder2D")
	if not occluder:
		if create_occluder:
			if not Engine.is_editor_hint():
				occluder = LightOccluder2D.new()
				occluder.occluder = OccluderPolygon2D.new()
				occluder.occluder.polygon = polygon.polygon
				add_child(occluder)
	light = Helper.find_control(self, "PointLight2D")
	# Reapply concealment now that the light exists; the disable below still
	# wins for this first frame, as ready has always started lights dark.
	_apply_concealment()
	if light:
		light_base_position = light.position
		light.enabled = false


## State sets are Node2D children of a `VisualStates` node. Their names are
## state IDs, and each set can contain any number of Polygon2D children.
func set_visual_state(state: StringName) -> void:
	var selected: Node2D = _visual_state_nodes.get(state) as Node2D
	for state_name: StringName in _visual_state_nodes:
		var state_node: Node2D = _visual_state_nodes[state_name]
		state_node.visible = state_node == selected
	_apply_default_polygon_visual_state(not is_instance_valid(selected))


## Applies whether the visual-state selection allows the default polygon to
## show. [Item] overrides this to combine it with its equipped-visual mode
## instead of writing [member polygon] directly.
func _apply_default_polygon_visual_state(state_allows_default: bool) -> void:
	if polygon:
		polygon.visible = state_allows_default


func _find_default_polygon(node: Node, visual_state_root: Node2D) -> Polygon2D:
	if node == visual_state_root:
		return null
	if node is Node and node.name == &"ProjectileVisual":
		return null
	if node is Node and node.name == &"EquippedVisual":
		return null
	if node is Polygon2D:
		return node as Polygon2D
	for child: Node in node.get_children():
		var found: Polygon2D = _find_default_polygon(child, visual_state_root)
		if found:
			return found
	return null


func _cache_visual_states(visual_state_root: Node2D) -> void:
	if not visual_state_root:
		return
	for child: Node in visual_state_root.get_children():
		if child is Node2D:
			_visual_state_nodes[StringName(child.name)] = child as Node2D


## The visual-only animator, created on first use. Returns null in the editor
## and for elements without a polygon.
func get_visual() -> VisualAnimator:
	if Engine.is_editor_hint():
		return null
	if not polygon:
		return null
	if not is_instance_valid(visual):
		visual = VisualAnimator.new()
		visual.base = self
		add_child(visual)
	return visual


## World position the camera should follow: the logical position plus the slide
## offset only, so idle wobble and attacks never shake the camera.
func get_camera_anchor() -> Vector2:
	if is_instance_valid(visual):
		return global_position + visual.slide_offset
	return global_position


func is_locked() -> bool:
	return lock_state != null and lock_state.locked


func _on_lock_state_changed(_locked: bool) -> void:
	_sync_walkability()


func _sync_walkability() -> void:
	if lock_state:
		walkable = not lock_state.locked


## Whether this object can still take breaking damage: it has hit points
## to lose and has not already been destroyed.
func is_breakable() -> bool:
	return max_hp > 0 and current_hp > 0


## Hit points left, or 0 when there are none to lose.
func get_current_hp() -> int:
	return current_hp if max_hp > 0 else 0


## Whether this object is undamaged (or unbreakable).
func is_intact() -> bool:
	return max_hp <= 0 or current_hp >= max_hp


## Whether this object's material can burn.
func is_flammable() -> bool:
	return object_material != null and object_material.flammable


func has_equipped_key_for_lock(actor: Entity) -> bool:
	if (not is_instance_valid(actor) or not lock_data
			or lock_data.key_id == &""):
		return false
	for item: Item in actor.get_equipped_items():
		if item and item.data is ItemData:
			if (item.data as ItemData).id == lock_data.key_id:
				return true
	return false


func attempt_unlock(actor: Entity) -> bool:
	if not lock_data or not lock_state or not lock_state.locked:
		return false
	if not has_equipped_key_for_lock(actor):
		return false
	lock_state.locked = false
	lock_state.attempts = 0
	Journal.lock_unlocked(self, actor)
	return true


## Applies [param amount] damage of kind [param kind_id] (a [DamageData] or
## [ResistanceData] id, empty for untyped) to this object, scaled by its
## material's modifiers (see [method MaterialData.scale_damage]). Returns
## the outcome: how much damage was dealt after scaling ("dealt", 0 when
## immune or nothing took damage) and whether the object was destroyed
## ("destroyed"). The one damage entry point every source shares, mirroring
## [method Board.damage_terrain_typed].
func damage_object_typed(amount: int, kind_id: StringName,
		source: Entity = null) -> Dictionary:
	var result: Dictionary = {"dealt": 0, "destroyed": false}
	if amount <= 0 or not is_breakable():
		return result
	var scaled: int = amount
	if object_material:
		scaled = object_material.scale_damage(amount, kind_id)
		if scaled <= 0:
			return result
	current_hp = maxi(0, current_hp - scaled)
	result["dealt"] = scaled
	if current_hp <= 0:
		result["destroyed"] = true
		_on_object_destroyed(source)
	return result


## Runs when damage destroys this object: journals the break and destroys
## it. Subclasses with a lasting broken state (doors, chests, signs)
## override this instead of [method destroy_object].
func _on_object_destroyed(source: Entity = null) -> void:
	Journal.object_broken(self, source)
	destroy_object()


func detonate_trap(_source: Entity = null) -> void:
	if not lock_data or not lock_data.trap or not lock_data.trap.effect:
		return
	var level: Level = Level.of(self)
	if not level or not level.board:
		return
	var trap: TrapData = lock_data.trap
	var origin: Vector2i = level.board.get_origin(self)
	Journal.trap_triggered(self)
	for entity: Entity in level.board.get_entities():
		if not is_instance_valid(entity) or entity.is_dead:
			continue
		var distance: int = Board.footprint_distance(
				origin,
				1,
				level.board.get_origin(entity),
				entity.tile_size)
		if distance <= trap.radius:
			trap.effect.apply(entity, level.board, level.board.get_origin(entity))
	if trap.destroys_owner:
		destroy_object()


## Spawns this object's authored [member drops] as ground items on its cell.
## Split out of [method destroy_object] so objects that stay in place as
## broken debris (chests) can drop their contents without freeing themselves.
func _spawn_drops() -> void:
	var level: Level = Level.of(self)
	if not level or not level.board:
		return
	var origin: Vector2i = level.board.get_origin(self)
	for item: Item in drops:
		if not is_instance_valid(item):
			continue
		if item.get_parent():
			item.get_parent().remove_child(item)
		item.position = Board.tile_to_world(origin)
		if level.items_node:
			level.items_node.add_child(item)
		else:
			level.add_child(item)
		level.board.register(item)


func destroy_object() -> void:
	var level: Level = Level.of(self)
	_spawn_drops()
	if level and level.board:
		level.board.unregister(self)
	queue_free()


func toggle_light(toggle: bool) -> void:
	_light_requested = toggle
	if toggle and not light:
		light = PointLight2D.new()
		light.texture = Helper.RADIAL_LIGHT
		add_child(light)
		light_base_position = light.position
	if not light:
		return
	light.enabled = toggle and not concealed


func toggle_concealment(toggle: bool) -> void:
	concealed = toggle


## Reveals this element to the player by clearing [member concealed]. Emits
## [signal concealed_changed] through the setter and calls [_on_revealed] on
## an actual transition; journals nothing.
func reveal() -> void:
	if concealed:
		concealed = false
		_on_revealed()


## Hook run when [method reveal] clears concealment. Empty by default;
## later phases override it for reveal side effects.
func _on_revealed() -> void:
	pass


## Applies [member concealed] to this node's presentation. The default hides
## the node outside the editor; in the editor the node always stays visible
## so authors can see concealed things. Fog-managed subclasses ([Item],
## [Corpse], [Entity]) override this because [FogOfWar] owns their
## visibility; they only suppress their light while concealed.
func _apply_concealment() -> void:
	if Engine.is_editor_hint():
		if concealed:
			visible = true
		return
	visible = not concealed
	_apply_concealment_light()


## A concealed element's light must not shine, whatever [method toggle_light]
## last requested. Tolerates being called before the light exists.
func _apply_concealment_light() -> void:
	if is_instance_valid(light):
		light.enabled = _light_requested and not concealed


## Name shown in the journal and other UI. Subclasses may override it.
func get_display_name() -> String:
	return name


## Subclasses can keep runtime state in sync when their data resource changes.
func _on_data_changed() -> void:
	pass


## Whether pathfinding should route around this element for [param mover] when
## [member PathOptions.avoid_path_elements] is set. This only affects route
## planning: it never changes walkability, blocking, prompts or step cost.
func is_avoided_by_pathing(_mover: Entity) -> bool:
	return false


## Whether this element hides ground items beneath its footprint. Blocks
## such as crates and boulders override this; doors and walls do not.
func hides_items_beneath() -> bool:
	return false


## Choices are dictionaries with a display "text" and stable StringName "meta".
## Subclasses can override these hooks without coupling their actions to the HUD.
func get_interaction_choices(_actor: Entity) -> Array[Dictionary]:
	return []


## Returns true when the selected interaction was performed, including actions
## whose result is uncertain (such as an attempted break).
func perform_interaction(_actor: Entity, _action_id: StringName) -> bool:
	return false
