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


func apply_round(actor: Entity) -> void:
	if not is_instance_valid(actor) or actor.is_dead:
		return
	var level: Level = Level.of(actor)
	if not level or not level.board:
		return
	_apply_footprint(actor, level.board, actor.get_contact_flags(), true)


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
		if (effect.affects & entity.get_contact_flags()) != 0:
			var origin: Vector2i = level.board.get_origin(entity)
			var cell: Vector2i = origin
			for candidate: Vector2i in Board.footprint_cells(origin, entity.tile_size):
				var candidate_terrain: TerrainData = level.board.get_terrain(candidate)
				if candidate_terrain and candidate_terrain.effects.has(effect):
					cell = candidate
					break
			effect.apply(entity, level.board, cell)


func _apply_footprint(entity: Entity, board: Board, _flags: int,
		each_round: bool) -> void:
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
		if (effect.affects & entity.get_contact_flags()) == 0:
			continue
		for cell: Vector2i in Board.footprint_cells(origin, entity.tile_size):
			var terrain: TerrainData = board.get_terrain(cell)
			if terrain and terrain.effects.has(effect):
				effect.apply(entity, board, cell)
				break
