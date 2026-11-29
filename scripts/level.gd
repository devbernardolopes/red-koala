class_name Level
extends Node2D

@export var party_members: Array[Entity] = []
@export var starting_player: Entity = null

var board: Board = null
var fog_of_war: FogOfWar = null
var board_debug_overlay: Node2D = null
var decals_node: Node2D = null
var goals_node: Node2D = null
var items_node: Node2D = null
var crates_node: Node2D = null
var entities_node: Node2D = null
var walls_node: TileMapLayer = null
var wall_proxies: Array[Wall] = []


static func of(node: Node) -> Level:
	var current: Node = node
	while is_instance_valid(current):
		if current is Level:
			return current as Level
		current = current.get_parent()
	return null


func _ready() -> void:
	ensure_references()


func ensure_references() -> void:
	board = get_node_or_null("Board") as Board
	fog_of_war = get_node_or_null("FogOfWar") as FogOfWar
	if board:
		board_debug_overlay = board.get_node_or_null("BoardDebugOverlay") as Node2D
	decals_node = get_node_or_null("Decals") as Node2D
	goals_node = get_node_or_null("Goals") as Node2D
	items_node = get_node_or_null("Items") as Node2D
	crates_node = get_node_or_null("Crates") as Node2D
	entities_node = get_node_or_null("Entities") as Node2D
	walls_node = get_node_or_null("Walls") as TileMapLayer


func get_actors() -> Array[Entity]:
	var result: Array[Entity] = []
	if not entities_node:
		entities_node = get_node_or_null("Entities") as Node2D
	if not entities_node:
		return result
	for child: Node in entities_node.get_children():
		if child is Entity and not (child as Entity).is_dead:
			result.append(child as Entity)
	return result


func load_elements() -> void:
	if not board:
		board = get_node_or_null("Board") as Board
	if not board:
		push_warning("Level %s has no Board." % name)
		return
	for child: Node in find_children("*"):
		if child.is_queued_for_deletion():
			continue
		if child.is_in_group(&"Elements"):
			if child is Base:
				board.register(child as Base)
			if child is Goal and not (child as Goal).walkable:
				push_warning("%s isn't walkable!" % child.name)
			if child is TeleportPad and not (child as TeleportPad).destination:
				push_warning("%s has no destination!" % child.name)
			if child is Item:
				var item: Item = child as Item
				if not item.data:
					push_warning("%s has no data!" % child.name)
				elif (item.data is ArmorData or item.data is WeaponData):
					if not item.data.category:
						push_warning("%s has no category!" % child.name)
	if walls_node:
		for cell: Vector2i in walls_node.get_used_cells():
			var wall_proxy: Wall = Wall.new()
			wall_proxy.walkable = false
			wall_proxy.blocks_sight = true
			board.place(wall_proxy, cell)
			wall_proxies.append(wall_proxy)
	for entity: Entity in board.get_entities():
		if not entity.inventory:
			continue
		for item: Item in entity.inventory:
			if is_instance_valid(item.get_parent()):
				item.get_parent().remove_child(item)
			board.unregister(item)
			entity.equip(item)
