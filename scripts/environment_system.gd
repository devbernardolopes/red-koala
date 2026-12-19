class_name EnvironmentSystem
extends Node

var universe: Universe = null
var _connected_boards: Array[Board] = []


func setup(the_universe: Universe) -> void:
	universe = the_universe


func connect_board(board: Board) -> void:
	if not board or _connected_boards.has(board):
		return
	_connected_boards.append(board)
	board.element_moved.connect(_on_element_moved)
	board.element_registered.connect(_on_element_registered)
	board.element_unregistered.connect(_on_element_unregistered)
	for element: Base in board.get_all_elements():
		_connect_entity(element)


func apply_round(actor: Entity) -> void:
	if not is_instance_valid(actor) or actor.is_dead:
		return
	var level: Level = Level.of(actor)
	if not level or not level.board:
		return
	_apply_footprint(actor, level.board, true)
	if universe and universe.volatile_system \
			and is_instance_valid(actor) and not actor.is_dead:
		universe.volatile_system.apply_round_effects(actor)


func _on_element_registered(element: Base) -> void:
	_connect_entity(element)
	if element is Entity:
		var entity: Entity = element as Entity
		var level: Level = Level.of(entity)
		if level and level.board:
			_check_holes(entity, level.board)


func _on_element_unregistered(element: Base) -> void:
	if not element is Entity:
		return
	var entity: Entity = element as Entity
	var properties_changed: Callable = _on_entity_properties_changed.bind(entity)
	if entity.effective_properties_changed.is_connected(properties_changed):
		entity.effective_properties_changed.disconnect(properties_changed)


func _connect_entity(element: Base) -> void:
	if not element is Entity:
		return
	var entity: Entity = element as Entity
	var properties_changed: Callable = _on_entity_properties_changed.bind(entity)
	if not entity.effective_properties_changed.is_connected(properties_changed):
		entity.effective_properties_changed.connect(properties_changed)


func _on_entity_properties_changed(
		previous_property_ids: Array[StringName],
		_current_property_ids: Array[StringName],
		entity: Entity) -> void:
	if not is_instance_valid(entity) or entity.is_dead:
		return
	var level: Level = Level.of(entity)
	if not level or not level.board:
		return
	var board: Board = level.board
	var origin: Vector2i = board.get_origin(entity)
	var effects: Dictionary[TerrainEffect, bool] = {}
	for cell: Vector2i in Board.footprint_cells(origin, entity.tile_size):
		var terrain: TerrainData = board.get_terrain(cell)
		if not terrain:
			continue
		for effect: TerrainEffect in terrain.effects:
			if (effect and effect.on_enter
					and effect.is_blocked_by_property_ids(previous_property_ids)
					and effect.can_affect(entity)):
				effects[effect] = true
	for effect: TerrainEffect in effects:
		for cell: Vector2i in Board.footprint_cells(origin, entity.tile_size):
			var terrain: TerrainData = board.get_terrain(cell)
			if terrain and terrain.effects.has(effect):
				effect.apply(entity, board, cell)
				break
	# Gaining flight or levitation frees a trapped entity where it stands;
	# losing it over a hole makes it fall in.
	if entity.trapped_in and (entity.is_flying or entity.is_levitating):
		entity.trapped_in.release(entity)
	else:
		_check_holes(entity, board)


func _on_element_moved(element: Base, from_origin: Vector2i, to_origin: Vector2i) -> void:
	if not element is Entity:
		return
	var entity: Entity = element as Entity
	if not is_instance_valid(entity) or entity.is_dead:
		return
	var level: Level = Level.of(entity)
	if not level or not level.board:
		return
	var old_cells: Dictionary[Vector2i, bool] = {}
	for cell: Vector2i in Board.footprint_cells(from_origin, entity.tile_size):
		old_cells[cell] = true
	var effects: Dictionary[TerrainEffect, bool] = {}
	for cell: Vector2i in Board.footprint_cells(to_origin, entity.tile_size):
		if old_cells.has(cell):
			continue
		var terrain: TerrainData = level.board.get_terrain(cell)
		if not terrain:
			continue
		for effect: TerrainEffect in terrain.effects:
			if effect and effect.on_enter:
				effects[effect] = true
	for effect: TerrainEffect in effects:
		if effect.can_affect(entity):
			var origin: Vector2i = level.board.get_origin(entity)
			var cell: Vector2i = origin
			for candidate: Vector2i in Board.footprint_cells(origin, entity.tile_size):
				var candidate_terrain: TerrainData = level.board.get_terrain(candidate)
				if candidate_terrain and candidate_terrain.effects.has(effect):
					cell = candidate
					break
			effect.apply(entity, level.board, cell)
	_check_holes(entity, level.board)


## Hole arrival rules for [param entity] standing on [param board]: the
## first hole in its footprint that would trap it drops it in; a concealed
## hole under a larger ground-bound entity is revealed without a fall.
## Already-trapped entities are left alone, so arrival checks never
## double-trigger.
func _check_holes(entity: Entity, board: Board) -> void:
	if (not is_instance_valid(entity) or entity.is_dead
			or entity.trapped_in or not board):
		return
	var origin: Vector2i = board.get_origin(entity)
	for cell: Vector2i in Board.footprint_cells(origin, entity.tile_size):
		for element: Base in board.get_elements_at(cell):
			if not element is Hole:
				continue
			var hole: Hole = element as Hole
			if hole.would_trap(entity):
				hole.trap(entity)
				return
			if (hole.concealed and entity.tile_size > hole.tile_size
					and not entity.is_flying and not entity.is_levitating):
				hole.reveal()


func _apply_footprint(entity: Entity, board: Board, each_round: bool) -> void:
	var origin: Vector2i = board.get_origin(entity)
	var effects: Dictionary[TerrainEffect, bool] = {}
	for cell: Vector2i in Board.footprint_cells(origin, entity.tile_size):
		var terrain: TerrainData = board.get_terrain(cell)
		if not terrain:
			continue
		for effect: TerrainEffect in terrain.effects:
			if effect and effect.each_round and each_round:
				effects[effect] = true
	for effect: TerrainEffect in effects:
		if not effect.can_affect(entity):
			continue
		for cell: Vector2i in Board.footprint_cells(origin, entity.tile_size):
			var terrain: TerrainData = board.get_terrain(cell)
			if terrain and terrain.effects.has(effect):
				effect.apply(entity, board, cell)
				break
