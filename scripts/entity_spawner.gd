class_name EntitySpawner
extends RefCounted

## Runtime entity spawning around an origin entity, driven by a
## [class SpawnSpec]. All helpers are static and journal nothing; callers
## decide what a spawn means to the player.
##
## Spawned entities go through the same registration a scene-placed entity
## gets in [method Level.load_elements]: they enter the tree under the
## level's entities node, materialize their authored loadout, register on
## the [Board] (which notifies the universe's death handling and the fog
## of war), and join the turn manager with no energy, taking effect from
## the next round.


## Tiles around [param origin] where a one-tile entity may be placed,
## nearest first (breadth-first layer), random within each layer. The
## search expands eight-way without corner cutting inside the Chebyshev
## radius [param max_distance], passes through tiles occupied by entities,
## but not through walls, closed doors, crates, other non-walkable elements
## or tiles without walkable terrain. Hazardous terrain and teleport pads
## are valid candidates as long as the tile itself is free of entities and
## barriers. Returns up to [param count] tiles.
static func find_spawn_tiles(board: Board, origin: Vector2i,
		max_distance: int, count: int) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	if not board or count <= 0:
		return result
	var radius: int = maxi(max_distance, 0)
	var visited: Dictionary[Vector2i, bool] = {origin: true}
	var frontier: Array[Vector2i] = [origin]
	while not frontier.is_empty() and result.size() < count:
		var next_frontier: Array[Vector2i] = []
		var layer_candidates: Array[Vector2i] = []
		for current: Vector2i in frontier:
			for dir: Vector2i in Board.NEIGHBOURS:
				var next: Vector2i = current + dir
				if visited.has(next):
					continue
				if (absi(next.x - origin.x) > radius
						or absi(next.y - origin.y) > radius):
					continue
				visited[next] = true
				if (dir.x != 0 and dir.y != 0
						and (not _is_passable_for_expansion(
								board, current + Vector2i(dir.x, 0))
						or not _is_passable_for_expansion(
								board, current + Vector2i(0, dir.y)))):
					continue
				if not _is_passable_for_expansion(board, next):
					continue
				next_frontier.append(next)
				if _is_spawn_candidate(board, next):
					layer_candidates.append(next)
		layer_candidates.shuffle()
		for candidate: Vector2i in layer_candidates:
			if result.size() >= count:
				break
			result.append(candidate)
		frontier = next_frontier
	return result


## Instantiates [param scene] as a one-tile entity on [param tile] of
## [param level], applying [param spec]'s team and brain overrides, and
## registers it with the board and the turn manager. Only scenes whose root
## entity is one tile large are supported; anything else is skipped with a
## warning. Returns the spawned entity, or null when nothing was spawned.
static func spawn_entity(level: Level, scene: PackedScene, tile: Vector2i,
		spec: SpawnSpec) -> Entity:
	if not is_instance_valid(level) or not scene:
		return null
	level.ensure_references()
	var instance: Node = scene.instantiate()
	if not instance is Entity:
		push_warning("EntitySpawner: %s does not root an Entity; skipping spawn."
				% scene.resource_path)
		instance.free()
		return null
	var entity: Entity = instance as Entity
	if entity.tile_size != 1:
		push_warning(("EntitySpawner: %s is %d tiles large; only one-tile "
				+ "entities can be spawned for now.")
				% [scene.resource_path, entity.tile_size])
		entity.free()
		return null
	if spec:
		if spec.override_team:
			entity.team = spec.team
		if spec.behavior_tree:
			var brain: BrainComponent = _find_brain(entity)
			if brain:
				brain.behavior_tree = spec.behavior_tree
	entity.position = Board.tile_to_world(tile, 1)
	entity.energy = 0
	if is_instance_valid(level.entities_node):
		level.entities_node.add_child(entity)
	else:
		level.add_child(entity)
	entity.materialize_loadout()
	if is_instance_valid(level.board):
		level.board.register(entity)
	var universe: Universe = Universe.of(level)
	if universe and is_instance_valid(universe.turn_manager):
		universe.turn_manager.register_actor(entity)
	return entity


## Spawns a group described by [param spec] around [param origin_entity].
## Does nothing when the origin's level is not live. The group size is
## rolled between the spec's (sanitized) counts, tiles come from
## [method find_spawn_tiles] and scenes are picked by weight, so the group
## is as large as the available tiles and usable scenes allow.
static func spawn_group(origin_entity: Entity,
		spec: SpawnSpec) -> Array[Entity]:
	var result: Array[Entity] = []
	if not is_instance_valid(origin_entity) or not spec:
		return result
	var level: Level = Level.of(origin_entity)
	if not level or not level.is_inside_tree():
		return result
	var universe: Universe = Universe.of(origin_entity)
	if universe and not universe.is_level_live(level):
		return result
	level.ensure_references()
	if not is_instance_valid(level.board):
		return result
	var entries: Array[SpawnEntry] = []
	for entry: SpawnEntry in spec.entries:
		if entry and entry.weight > 0 and _entry_scene(entry):
			entries.append(entry)
	if entries.is_empty():
		return result
	var min_count: int = maxi(spec.min_count, 1)
	var count: int = randi_range(min_count, maxi(spec.max_count, min_count))
	var origin: Vector2i = level.board.get_origin(origin_entity)
	while result.size() < count:
		var tiles: Array[Vector2i] = find_spawn_tiles(
				level.board, origin, spec.max_distance, count - result.size())
		if tiles.is_empty():
			break
		var spawned_any: bool = false
		for tile: Vector2i in tiles:
			var entry: SpawnEntry = _pick_entry(entries)
			if not entry:
				continue
			var entity: Entity = spawn_entity(
					level, _entry_scene(entry), tile, spec)
			if entity:
				result.append(entity)
				spawned_any = true
		if not spawned_any:
			break
	return result


## Whether the search may pass through [param tile]: it has walkable
## terrain and no non-walkable element other than entities, which never
## barrier the search.
static func _is_passable_for_expansion(board: Board, tile: Vector2i) -> bool:
	var terrain: TerrainData = board.get_terrain(tile)
	if not terrain or not terrain.walkable:
		return false
	for element: Base in board.get_elements_at(tile):
		if not is_instance_valid(element) or element is Entity:
			continue
		if not element.walkable:
			return false
	return true


## Whether a one-tile entity may be placed on [param tile]: passable for
## the search and free of entities.
static func _is_spawn_candidate(board: Board, tile: Vector2i) -> bool:
	if not _is_passable_for_expansion(board, tile):
		return false
	for element: Base in board.get_elements_at(tile):
		if is_instance_valid(element) and element is Entity:
			return false
	return true


## The first [BrainComponent] under [param root], if any. Used before the
## entity enters the tree, when [member Entity.brain] is not set yet.
static func _find_brain(root: Node) -> BrainComponent:
	for child: Node in root.get_children():
		if child is BrainComponent:
			return child as BrainComponent
		var nested: BrainComponent = _find_brain(child)
		if nested:
			return nested
	return null


## Scene of [param entry]: its direct reference, or the scene at
## [member SpawnEntry.scene_path] loaded on demand. Null when the entry
## carries neither.
static func _entry_scene(entry: SpawnEntry) -> PackedScene:
	if not entry:
		return null
	if entry.scene:
		return entry.scene
	if entry.scene_path.is_empty():
		return null
	return load(entry.scene_path) as PackedScene


## One entry of [param entries] picked by weight, or null when none of
## them carries a usable scene.
static func _pick_entry(entries: Array[SpawnEntry]) -> SpawnEntry:
	var total_weight: int = 0
	for entry: SpawnEntry in entries:
		if entry and entry.weight > 0 and _entry_scene(entry):
			total_weight += entry.weight
	if total_weight <= 0:
		return null
	var roll: int = randi_range(1, total_weight)
	for entry: SpawnEntry in entries:
		if not entry or entry.weight <= 0 or not _entry_scene(entry):
			continue
		roll -= entry.weight
		if roll <= 0:
			return entry
	return null
