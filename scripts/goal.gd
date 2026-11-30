@tool
class_name Goal
extends Base

signal crated(has_crate: bool)

var crates: Array[Crate] = []
var board: Board = null
var _was_crated: bool = false
var _connected: bool = false


func _ready() -> void:
	super._ready()
	call_deferred("_setup_board")


func _setup_board() -> void:
	if not Engine.is_editor_hint():
		var level: Level = Level.of(self)
		if level:
			level.ensure_references()
			board = level.get_node_or_null("Board") as Board
		if board and not _connected:
			board.element_registered.connect(_on_board_changed)
			board.element_unregistered.connect(_on_board_changed)
			board.element_moved.connect(_on_board_moved)
			_connected = true
		_recompute_crates()


func is_crated() -> bool:
	for i: int in range(crates.size() - 1, -1, -1):
		if not is_instance_valid(crates[i]):
			crates.remove_at(i)
	return not crates.is_empty()


func _on_board_changed(_element: Base) -> void:
	_recompute_crates()


func _on_board_moved(_element: Base, _from_origin: Vector2i,
		_to_origin: Vector2i) -> void:
	_recompute_crates()


func _recompute_crates() -> void:
	if not board:
		return
	var found: Array[Crate] = []
	var origin: Vector2i = board.get_origin(self)
	for cell: Vector2i in Board.footprint_cells(origin, tile_size):
		for element: Base in board.get_elements_at(cell):
			if element is Crate and not found.has(element):
				found.append(element as Crate)
	for crate: Crate in crates.duplicate():
		if not found.has(crate):
			crate.toggle_light(false)
	for crate: Crate in found:
		if not crates.has(crate):
			crate.toggle_light(true)
	crates = found
	var now_crated: bool = not crates.is_empty()
	if now_crated == _was_crated:
		return
	_was_crated = now_crated
	crated.emit(now_crated)
	if now_crated:
		AudioManager.play(Helper.FORCE_FIELD_001)
