class_name Burning
extends RefCounted

## Static rules for fire destroying ground items. A burnable Item or
## Corpse on a Blaze cell or a lava cell is destroyed whole (the whole
## stack node); a flammable one additionally leaves a Blaze behind
## (subject to the stack cap). Inventory items are never affected.
##
## TODO(burn-inventory): burning carried items.
## TODO(burnable-world-objects): crates, doors and chests burning over
## time (phase 6c); they already carry a material, so [method
## material_for] answers for any [Base].

static var _checking: bool = false
static var _flesh_material: MaterialData = null
static var _blaze_data: VolatileData = null


## The material [param element] burns as: items through their item
## data (a flask counts as its glass container, never its liquid),
## corpses as flesh, and every other element (doors, chests, crates,
## signs) through its own authored [member Base.object_material].
static func material_for(element: Base) -> MaterialData:
	if element is Corpse:
		if not _flesh_material:
			_flesh_material = load(
					"res://resources/materials/flesh.tres") as MaterialData
		return _flesh_material
	if element is Item:
		var item_data: ItemData = (element as Item).get_item_data()
		return item_data.material if item_data else null
	return element.object_material


## Whether the element's material is flammable on its own.
static func is_flammable(element: Base) -> bool:
	var material: MaterialData = material_for(element)
	return material.flammable if material else false


## Whether fire destroys the element: its material is flammable or
## weak to the fire element.
static func is_burnable(element: Base) -> bool:
	var material: MaterialData = material_for(element)
	if not material:
		return false
	if material.flammable:
		return true
	for weakness: ResistanceData in material.weakness:
		if weakness and weakness.id == &"fire":
			return true
	return false


## Destroys every burnable Item/Corpse on [param cell] when the cell
## holds a Blaze or its terrain is lava. Flammable stacks each leave
## one spawned Blaze (the stack cap may refuse extras). Safe to call
## re-entrantly: nested calls while a check runs are no-ops, because
## the outer pass already covers the cell.
static func check_cell(level: Level, cell: Vector2i) -> void:
	if _checking or not level or not level.board:
		return
	var board: Board = level.board
	if not _cell_burns(board, cell):
		return
	_checking = true
	for element: Base in board.get_elements_at(cell):
		if not is_instance_valid(element):
			continue
		if not (element is Item or element is Corpse):
			continue
		if element is Item and (element as Item).is_equipped:
			continue
		if not is_burnable(element):
			continue
		var flammable: bool = is_flammable(element)
		var display_name: String = element.get_display_name()
		board.unregister(element)
		element.queue_free()
		if _cell_visible(level, cell):
			Journal.add("The %s burns up" % display_name)
		if flammable:
			_spawn_blaze(level, cell)
	_checking = false


## Whether [param cell] burns its contents: a Blaze stands there or
## the terrain is lava.
static func _cell_burns(board: Board, cell: Vector2i) -> bool:
	for volatile: Volatile in board.get_volatiles_at(cell):
		var data: VolatileData = volatile.get_volatile_data()
		if data and data.id == &"blaze":
			return true
	var terrain: TerrainData = board.get_terrain(cell)
	return terrain != null and terrain.id == &"lava"


static func _spawn_blaze(level: Level, cell: Vector2i) -> void:
	var universe: Universe = Universe.of(level)
	if not universe or not universe.volatile_system:
		return
	if not _blaze_data:
		_blaze_data = load(
				"res://resources/volatiles/blaze.tres") as VolatileData
	if _blaze_data:
		universe.volatile_system.spawn(level, cell, _blaze_data)


static func _cell_visible(level: Level, cell: Vector2i) -> bool:
	return level.fog_of_war != null and level.fog_of_war.is_tile_visible(cell)
