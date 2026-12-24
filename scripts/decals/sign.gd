@tool
class_name Sign
extends Base

const ACTION_READ: StringName = &"read"
const ACTION_BREAK: StringName = &"break"
const ACTION_INFO: StringName = &"info"

## The text carved on this sign, authored per instance. Shown only through
## reading (see [method can_read]); the object Info panel never reveals it.
@export_multiline var message: String = ""

var _is_broken: bool = false


func _ready() -> void:
	super._ready()


func get_display_name() -> String:
	return "Wooden Sign"


## Whether this sign has been smashed and stays as walkable debris.
func is_broken() -> bool:
	return _is_broken


## Whether [param actor] may read this sign's message: it is standing, the
## message is written, and the reader is literate, not blind, not confused
## and has a body part that can see — the same refusals as reading a book
## (see [method Entity.check_read]). Pure check: no journal, XP or turn
## effects, so callers may probe it before offering the Read choice.
func can_read(actor: Entity) -> bool:
	if not is_instance_valid(actor) or _is_broken:
		return false
	if message.strip_edges().is_empty():
		return false
	if actor.has_property_id(&"blindness"):
		return false
	if actor.has_property_id(&"confusion"):
		return false
	if not actor.skills.has(Entity.LITERACY_SKILL):
		return false
	if not actor.can_see_with_body():
		return false
	return true


## Whether any cell of this sign's footprint is in [param actor]'s lit
## field of view (see [Perception.visible_tiles]). Reading is allowed at
## any such distance; ordinary interactions still require adjacency.
func is_visible_to(actor: Entity) -> bool:
	if not is_instance_valid(actor) or _is_broken:
		return false
	var level: Level = Level.of(self)
	if not level or not level.board:
		return false
	var lit_tiles: Array[Vector2i] = Perception.new(level.board).visible_tiles(actor)
	var origin: Vector2i = level.board.get_origin(self)
	for cell: Vector2i in Board.footprint_cells(origin, tile_size):
		if lit_tiles.has(cell):
			return true
	return false


func get_interaction_choices(actor: Entity) -> Array[Dictionary]:
	var choices: Array[Dictionary] = []
	if _is_broken:
		return choices
	if can_read(actor):
		choices.append({"text": "Read", "meta": ACTION_READ})
	if is_breakable():
		choices.append({"text": "Break", "meta": ACTION_BREAK})
	choices.append({"text": "Info", "meta": ACTION_INFO})
	return choices


## Only Break is performed here (through the action layer, as doors do).
## Read and Info are owned by the Universe, which opens their panels for
## free without spending a turn; this hook merely accepts them when the
## reader could still read/see the sign when the choice resolves, so
## direct [method EntityActions.interact_with_object] callers at a
## distance get the same answer as the panel path.
func perform_interaction(actor: Entity, action_id: StringName) -> bool:
	match action_id:
		ACTION_BREAK:
			if not is_breakable():
				return false
			var actions = _entity_actions()
			if not actions:
				return false
			return actions.break_object(actor, self)
		ACTION_READ:
			return can_read(actor) and is_visible_to(actor)
		ACTION_INFO:
			return is_visible_to(actor)
	return false


func _on_object_destroyed(source: Entity = null) -> void:
	Journal.object_broken(self, source)
	destroy_object()


## Destroying a sign leaves its broken post in place (walkable debris)
## instead of freeing it. Idempotent.
func destroy_object() -> void:
	if _is_broken:
		return
	_is_broken = true
	walkable = true
	set_visual_state(&"Broken")


## The [EntityActions] instance owned by the universe above this sign, so
## [method perform_interaction] can route breaking through the action
## layer. Null when no universe is wired up.
func _entity_actions():
	var resolved_universe: Universe = Universe.of(self)
	if (resolved_universe
			and is_instance_valid(resolved_universe.turn_manager)):
		return resolved_universe.turn_manager.actions
	return null
