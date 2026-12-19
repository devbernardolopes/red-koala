class_name VolatileSystem
extends Node

## Owns every [Volatile] in the universe, like [EnvironmentSystem] owns
## terrain effects. Spawning follows the data's stack mode; entering,
## spawning under an entity and each round of standing in one apply
## the volatile's [TerrainEffect]s with the same cadence as lava.
## Durations tick once per world round from
## [method TurnManager._start_round] (via [method tick_round]), after
## that round's per-actor effects, so duration N means exactly N
## per-round applications. Only levels holding a playable entity tick;
## volatiles elsewhere freeze.
##
## Several instances damaging one entity in the same application pass
## (stacked Blazes) are summed: [method begin_application] /
## [method end_application] suppress the per-hit floating labels and
## journal lines, and the summed total is reported once at the end.

var universe: Universe = null
var _connected_boards: Array[Board] = []
## Live applications, keyed by entity: {"total", "source_name", "depth"}.
var _applications: Dictionary[Entity, Dictionary] = {}
## TODO(save): volatiles are children of their level and persist with
## it; if levels ever serialize, store each volatile's data path and
## remaining turns.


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


## Creates one volatile of [param data] on [param cell], or returns null
## when the cell is a barrier, out of bounds, or the stack rules
## refuse. A duration override of 0/0 uses the data's defaults; a
## REFRESH spawn on a cell that already holds this data extends the
## existing instance and returns it. Entities already on the cell
## count as entering the new volatile.
func spawn(level: Level, cell: Vector2i, data: VolatileData,
		duration_min: int = 0, duration_max: int = 0) -> Volatile:
	if not level or not level.board or not data or not data.scene:
		return null
	var board: Board = level.board
	if not _in_bounds(board, cell) or _is_barrier_cell(board, cell):
		return null
	var existing: Array[Volatile] = _instances_of(board, cell, data)
	var rolled_duration: int = _roll_spawn_duration(data, duration_min,
			duration_max)
	if data.stack_mode == VolatileData.StackMode.REFRESH:
		if not existing.is_empty():
			var current: Volatile = existing[0]
			if not current.is_perennial():
				current.remaining_turns = maxi(current.remaining_turns,
						rolled_duration)
			return current
	elif existing.size() >= maxi(data.max_stack, 1):
		return null
	var volatile: Volatile = data.scene.instantiate() as Volatile
	if not volatile:
		push_warning("VolatileSystem: scene for %s is not a Volatile."
				% data.id)
		return null
	volatile.data = data
	volatile.remaining_turns = 0 if data.perennial else rolled_duration
	if not String(data.id).is_empty():
		volatile.name = "%s_%d_%d" % [String(data.id), cell.x, cell.y]
	level.get_volatiles_node().add_child(volatile)
	board.place(volatile, cell)
	if not _connected_boards.has(board):
		# Registration normally applies on-enter (see
		# _on_element_registered); do it directly for unconnected boards.
		_apply_on_enter_to_entities(board, cell, volatile)
	if data.id == &"blaze":
		Burning.check_cell(level, cell)
	return volatile


## Fires [param trigger_name] on every cell of [param cells]. Per
## cell: every volatile whose data reacts to the trigger is removed,
## then one instance per distinct non-null result spawns (so any
## number of Blazes become a single Steam). Returns true when
## anything changed. Burning items are unaffected, and a Steam spawn
## never burns (only Blaze spawns do).
func trigger(level: Level, cells: Array[Vector2i],
		trigger_name: StringName) -> bool:
	if not level or not level.board or cells.is_empty() \
			or String(trigger_name).is_empty():
		return false
	var changed: bool = false
	for cell: Vector2i in cells:
		var matched: Array[Volatile] = []
		var results: Dictionary[VolatileData, VolatileInteraction] = {}
		for volatile: Volatile in level.board.get_volatiles_at(cell):
			var data: VolatileData = volatile.get_volatile_data()
			if not data:
				continue
			for interaction: VolatileInteraction in data.interactions:
				if interaction and interaction.trigger == trigger_name:
					matched.append(volatile)
					if interaction.result \
							and not results.has(interaction.result):
						results[interaction.result] = interaction
					break
		if matched.is_empty():
			continue
		changed = true
		var removed_ids: Dictionary[StringName, bool] = {}
		for volatile: Volatile in matched:
			var data: VolatileData = volatile.get_volatile_data()
			if data:
				removed_ids[data.id] = true
			remove(volatile)
		for result_data: VolatileData in results:
			var interaction: VolatileInteraction = results[result_data]
			spawn(level, cell, result_data, interaction.result_duration_min,
					interaction.result_duration_max)
		if _cell_visible(level, cell):
			Journal.add(_trigger_journal_line(trigger_name, removed_ids))
	return changed


## The line journalled for a visible trigger, keyed by what was
## removed and what the trigger was.
func _trigger_journal_line(trigger_name: StringName,
		removed_ids: Dictionary[StringName, bool]) -> String:
	if removed_ids.has(&"blaze"):
		if trigger_name == VolatileTriggers.WATER:
			return "The flames are put out, hissing into steam."
		return "The flames die."
	if removed_ids.has(&"steam"):
		return "The steam disperses."
	return "The volatile dissipates."


func _cell_visible(level: Level, cell: Vector2i) -> bool:
	return level.fog_of_war != null and level.fog_of_war.is_tile_visible(cell)


## Removes [param volatile] from its board and frees it.
func remove(volatile: Volatile) -> void:
	if not is_instance_valid(volatile):
		return
	var level: Level = Level.of(volatile)
	if level and level.board:
		level.board.unregister(volatile)
	volatile.queue_free()


## Applies the each-round effects of every volatile covering
## [param actor]'s footprint, once per actor per round. Called from
## [EnvironmentSystem.apply_round] right after terrain effects.
func apply_round_effects(actor: Entity) -> void:
	if not is_instance_valid(actor) or actor.is_dead:
		return
	var level: Level = Level.of(actor)
	if not level or not level.board:
		return
	var board: Board = level.board
	var origin: Vector2i = board.get_origin(actor)
	begin_application(actor)
	var seen: Dictionary[Volatile, bool] = {}
	for cell: Vector2i in Board.footprint_cells(origin, actor.tile_size):
		for volatile: Volatile in board.get_volatiles_at(cell):
			if seen.has(volatile):
				continue
			seen[volatile] = true
			_apply_effects(actor, volatile, board, cell, false)
			if not is_instance_valid(actor) or actor.is_dead:
				break
		if not is_instance_valid(actor) or actor.is_dead:
			break
	end_application(actor)


## Starts one aggregated application pass for [param entity]: damage
## labels are suppressed until [method end_application] reports the
## summed total once. Nested passes only deepen the count.
func begin_application(entity: Entity) -> void:
	if not is_instance_valid(entity):
		return
	if _applications.has(entity):
		_applications[entity]["depth"] = int(_applications[entity]["depth"]) + 1
		return
	_applications[entity] = {"total": 0, "source_name": "", "depth": 1}
	entity.set_damage_labels_suppressed(true)


## Ends the pass started by [method begin_application]. When damage
## was reported during the pass, one summed floating label and journal
## line are shown now.
func end_application(entity: Entity) -> void:
	if not is_instance_valid(entity) or not _applications.has(entity):
		return
	var app: Dictionary = _applications[entity]
	app["depth"] = int(app["depth"]) - 1
	if int(app["depth"]) > 0:
		return
	_applications.erase(entity)
	entity.set_damage_labels_suppressed(false)
	var total: int = int(app["total"])
	if total <= 0:
		return
	entity.show_floating_label("-%d" % total, Color.RED)
	Journal.terrain_damage(entity, String(app["source_name"]), total)


## Advances every volatile on every active level by one world round:
## perennial volatiles stand, others lose a turn and are removed at
## zero. Called once per round, after all per-actor round effects.
func tick_round() -> void:
	for level: Level in _active_levels():
		if not is_instance_valid(level) or not level.board:
			continue
		# Scrolls exposed to Steam may turn blank this round, before
		# any duration decrements.
		_apply_item_effects(level)
		# Burning catches anything resting on a Blaze or lava cell
		# that no arrival hook saw (pre-placed items included).
		var burn_cells: Dictionary[Vector2i, bool] = {}
		for element: Base in level.board.get_all_elements():
			if element is Item or element is Corpse:
				for cell: Vector2i in Board.footprint_cells(
						level.board.get_origin(element), element.tile_size):
					burn_cells[cell] = true
		for cell: Vector2i in burn_cells:
			Burning.check_cell(level, cell)
		var volatiles: Array[Volatile] = []
		for element: Base in level.board.get_all_elements():
			if element is Volatile:
				volatiles.append(element as Volatile)
		for volatile: Volatile in volatiles:
			if not is_instance_valid(volatile) or volatile.is_perennial():
				continue
			volatile.remaining_turns -= 1
			if volatile.remaining_turns <= 0:
				remove(volatile)


func _on_element_registered(element: Base) -> void:
	_connect_entity(element)
	if element is Volatile:
		# Appearing on a cell (spawned or authored) counts as entering
		# for every entity already standing there.
		var level: Level = Level.of(element)
		if level and level.board:
			var board: Board = level.board
			for cell: Vector2i in Board.footprint_cells(
					board.get_origin(element), element.tile_size):
				_apply_on_enter_to_entities(board, cell, element as Volatile)
		return
	if element is Entity:
		var entity: Entity = element as Entity
		if is_instance_valid(entity) and not entity.is_dead:
			var level: Level = Level.of(entity)
			if level and level.board:
				_apply_on_enter_at(level.board, entity,
						board_footprint(level.board, entity))
	elif element is Item or element is Corpse:
		var item_level: Level = Level.of(element)
		if item_level and item_level.board:
			for cell: Vector2i in Board.footprint_cells(
					item_level.board.get_origin(element), element.tile_size):
				Burning.check_cell(item_level, cell)


func _on_element_unregistered(element: Base) -> void:
	if element is Entity:
		_disconnect_entity(element as Entity)


func _on_element_moved(element: Base, from_origin: Vector2i,
		to_origin: Vector2i) -> void:
	if element is Item or element is Corpse:
		var item_level: Level = Level.of(element)
		if item_level and item_level.board:
			for cell: Vector2i in Board.footprint_cells(
					to_origin, element.tile_size):
				Burning.check_cell(item_level, cell)
		return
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
	var new_cells: Array[Vector2i] = []
	for cell: Vector2i in Board.footprint_cells(to_origin, entity.tile_size):
		if not old_cells.has(cell):
			new_cells.append(cell)
	_apply_on_enter_at(level.board, entity, new_cells)


## Re-applies on-enter effects whose blocking property the entity just
## lost while standing in the volatile (mirrors the terrain rule).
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
	begin_application(entity)
	var seen: Dictionary[Volatile, bool] = {}
	for cell: Vector2i in board_footprint(board, entity):
		for volatile: Volatile in board.get_volatiles_at(cell):
			if seen.has(volatile):
				continue
			seen[volatile] = true
			var volatile_data: VolatileData = volatile.get_volatile_data()
			if not volatile_data:
				continue
			for effect: TerrainEffect in volatile_data.effects:
				if (effect and effect.on_enter
						and effect.is_blocked_by_property_ids(previous_property_ids)
						and effect.can_affect(entity)):
					_apply_effect(entity, effect, board, cell)
	end_application(entity)


func _connect_entity(element: Base) -> void:
	if not element is Entity:
		return
	var entity: Entity = element as Entity
	var properties_changed: Callable = _on_entity_properties_changed.bind(entity)
	if not entity.effective_properties_changed.is_connected(properties_changed):
		entity.effective_properties_changed.connect(properties_changed)


func _disconnect_entity(entity: Entity) -> void:
	if not is_instance_valid(entity):
		return
	var properties_changed: Callable = _on_entity_properties_changed.bind(entity)
	if entity.effective_properties_changed.is_connected(properties_changed):
		entity.effective_properties_changed.disconnect(properties_changed)


func board_footprint(board: Board, entity: Entity) -> Array[Vector2i]:
	return Board.footprint_cells(board.get_origin(entity), entity.tile_size)


## Applies [param volatile]'s on-enter effects to every entity already
## standing on [param cell] (appearing under someone counts as entering).
func _apply_on_enter_to_entities(board: Board, cell: Vector2i,
		volatile: Volatile) -> void:
	for element: Base in board.get_elements_at(cell):
		if not element is Entity:
			continue
		var entity: Entity = element as Entity
		if not is_instance_valid(entity) or entity.is_dead:
			continue
		begin_application(entity)
		_apply_effects(entity, volatile, board, cell, true)
		end_application(entity)


## Applies [param volatile]'s on-enter effects for the volatiles on
## the entity's [param cells] (arriving on a volatile counts as entering).
func _apply_on_enter_at(board: Board, entity: Entity, cells: Array[Vector2i]) -> void:
	if cells.is_empty():
		return
	begin_application(entity)
	var seen: Dictionary[Volatile, bool] = {}
	for cell: Vector2i in cells:
		for volatile: Volatile in board.get_volatiles_at(cell):
			if seen.has(volatile):
				continue
			seen[volatile] = true
			_apply_effects(entity, volatile, board, cell, true)
			if not is_instance_valid(entity) or entity.is_dead:
				break
	end_application(entity)


func _apply_effects(entity: Entity, volatile: Volatile, board: Board,
		cell: Vector2i, on_enter_pass: bool) -> void:
	var volatile_data: VolatileData = volatile.get_volatile_data()
	if not volatile_data:
		return
	for effect: TerrainEffect in volatile_data.effects:
		if not effect:
			continue
		if on_enter_pass and not effect.on_enter:
			continue
		if not on_enter_pass and not effect.each_round:
			continue
		_apply_effect(entity, effect, board, cell)


func _apply_effect(entity: Entity, effect: TerrainEffect, board: Board,
		cell: Vector2i) -> void:
	if not is_instance_valid(entity) or entity.is_dead:
		return
	if not effect.can_affect(entity):
		return
	if effect is DamageEffect:
		var damage: DamageEffect = effect as DamageEffect
		var dealt: int = damage.apply_reporting(entity, board, cell, false)
		_report_damage(entity, dealt, damage.journal_source_name(board, cell))
	else:
		effect.apply(entity, board, cell)


## Adds [param amount] to the running aggregated total for [param entity]
## (see [method begin_application]).
func _report_damage(entity: Entity, amount: int, source_name: String) -> void:
	if amount <= 0 or not is_instance_valid(entity):
		return
	if not _applications.has(entity):
		# Damage outside a pass still reports once, unbatched.
		entity.show_floating_label("-%d" % amount, Color.RED)
		Journal.terrain_damage(entity, source_name, amount)
		return
	var app: Dictionary = _applications[entity]
	app["total"] = int(app["total"]) + amount
	if String(app["source_name"]).is_empty():
		app["source_name"] = source_name


func _roll_spawn_duration(data: VolatileData, duration_min: int,
		duration_max: int) -> int:
	if data.perennial:
		return 0
	if duration_min > 0 or duration_max > 0:
		var low: int = duration_min if duration_min > 0 else 1
		var high: int = duration_max if duration_max > low else low
		return Dice.rng.randi_range(low, high)
	return data.roll_duration()


func _instances_of(board: Board, cell: Vector2i,
		data: VolatileData) -> Array[Volatile]:
	var result: Array[Volatile] = []
	for volatile: Volatile in board.get_volatiles_at(cell):
		var volatile_data: VolatileData = volatile.get_volatile_data()
		if volatile_data == data or (volatile_data and data
				and not String(data.id).is_empty()
				and volatile_data.id == data.id):
			result.append(volatile)
	return result


## A cell refuses a volatile when its terrain is unwalkable or a
## non-walkable element other than an entity or a volatile stands
## there (entities are allowed: spawning under someone is entering).
func _is_barrier_cell(board: Board, cell: Vector2i) -> bool:
	var terrain: TerrainData = board.get_terrain(cell)
	if terrain and not terrain.walkable:
		return true
	for element: Base in board.get_elements_at(cell):
		if element is Entity or element is Volatile:
			continue
		if not element.walkable:
			return true
	return false


func _in_bounds(board: Board, cell: Vector2i) -> bool:
	var bounds: Rect2i = board.get_bounds()
	if bounds.size == Vector2i.ZERO:
		return true
	return bounds.has_point(cell)


## Rolls each volatile's authored scroll-blanking chances once per
## exposed scroll stack this round: stacks on the volatile's cells
## and stacks carried by entities overlapping them. A stack covered
## by several cells or instances still rolls only once per tick.
func _apply_item_effects(level: Level) -> void:
	var board: Board = level.board
	var rolled: Dictionary[Item, bool] = {}
	for element: Base in board.get_all_elements():
		if not element is Volatile:
			continue
		var data: VolatileData = (element as Volatile).get_volatile_data()
		if not data or data.item_effects.is_empty():
			continue
		for cell: Vector2i in Board.footprint_cells(
				board.get_origin(element), element.tile_size):
			var stacks: Array[Item] = []
			var owners: Array[Entity] = []
			for occupant: Base in board.get_elements_at(cell):
				if occupant is Item:
					stacks.append(occupant as Item)
				elif occupant is Entity:
					owners.append(occupant as Entity)
			for _owner: Entity in owners:
				for carried: Item in _owner.inventory:
					if is_instance_valid(carried):
						stacks.append(carried)
			for stack: Item in stacks:
				if rolled.has(stack) or not _is_blankable_scroll(stack):
					continue
				rolled[stack] = true
				if _roll_blanking(data):
					_convert_scroll_to_blank(level, board, cell, stack, owners)


func _roll_blanking(data: VolatileData) -> bool:
	for effect: ScrollBlankingEffect in data.item_effects:
		if effect and Dice.rng.randf() < effect.chance:
			return true
	return false


## Only non-blank [ScrollData] stacks qualify; blank paper itself
## never reconverts.
func _is_blankable_scroll(item: Item) -> bool:
	var scroll: ScrollData = item.get_item_data() as ScrollData
	return scroll != null and scroll.behavior != ScrollData.Behavior.BLANK


var _blank_paper_data: ScrollData = null


## Replaces the whole [param stack] with blank paper of the same
## quantity, mystic modifier and known state, merging into a matching
## blank stack when one is already at hand (ground cell or inventory).
func _convert_scroll_to_blank(level: Level, board: Board, cell: Vector2i,
		stack: Item, owners: Array[Entity]) -> void:
	var blank: Item = _make_blank_copy(stack)
	var _owner: Entity = _inventory_owner(owners, stack)
	if _owner:
		var _target_a: Item = _find_stack(_owner.inventory, blank, stack)
		if _target_a:
			_target_a.merge_from(blank)
			blank.free()
		else:
			var index: int = _owner.inventory.find(stack)
			_owner.inventory[index] = blank
			if not blank.get_parent():
				_owner.add_child(blank)
			_owner._connect_item(blank)
		_owner.inventory.erase(stack)
		stack.queue_free()
		_owner.inventory_changed.emit()
		if _owner.is_playable:
			Journal.add("Your scrolls turn blank in the steam.")
		return
	# Ground stack: merge into a matching blank stack on the cell, or
	# place the replacement there.
	var _target_b: Item = _find_stack(board.get_elements_at(cell), blank, stack)
	if _target_b:
		_target_b.merge_from(blank)
		blank.free()
	else:
		var parent: Node2D = level.items_node if level.items_node else level
		parent.add_child(blank)
		board.place(blank, cell)
	board.unregister(stack)
	stack.queue_free()
	if _cell_visible(level, cell):
		Journal.add("The scroll turns blank in the steam.")


## The first stack in [param items] sharing [param candidate]'s
## identity (same data, modifier and enchantment), or null.
func _find_stack(items: Array, candidate: Item, exclude: Item) -> Item:
	for entry: Variant in items:
		var item: Item = entry as Item
		if item and item != exclude and item != candidate \
				and item.is_same_stack_as(candidate):
			return item
	return null


func _inventory_owner(owners: Array[Entity], stack: Item) -> Entity:
	for _owner: Entity in owners:
		if _owner.inventory.has(stack):
			return _owner
	return null


## A fresh blank-paper copy of [param source] with its quantity,
## mystic modifier, known state and enchantment preserved (the same
## fields item splitting copies).
func _make_blank_copy(source: Item) -> Item:
	if not _blank_paper_data:
		_blank_paper_data = load(
				"res://resources/items/scrolls/scroll_of_blank_paper.tres") \
				as ScrollData
	var blank: Item = null
	if not source.scene_file_path.is_empty():
		var scene: PackedScene = load(source.scene_file_path) as PackedScene
		if scene:
			blank = scene.instantiate() as Item
	if not blank:
		blank = Item.new()
	blank.data = _blank_paper_data
	blank.quantity = source.quantity
	blank.mystic_modifier = source.mystic_modifier
	blank.mystic_known = source.mystic_known
	blank.enchantment_level = source.enchantment_level
	blank.damage_element_override = source.damage_element_override
	blank.properties = source.properties.duplicate()
	return blank


## Levels whose volatiles tick this round: live levels when the
## universe can report them, otherwise every connected level holding
## a living playable entity. Levels without one freeze.
func _active_levels() -> Array[Level]:
	var result: Array[Level] = []
	if universe:
		for level: Level in universe.get_live_levels():
			if not result.has(level):
				result.append(level)
		if result.is_empty():
			for level_value: Variant in universe.levels.values():
				var level: Level = level_value as Level
				if level and _has_playable_entity(level) \
						and not result.has(level):
					result.append(level)
	if result.is_empty():
		for board: Board in _connected_boards:
			var level: Level = Level.of(board)
			if level and _has_playable_entity(level) and not result.has(level):
				result.append(level)
	return result


func _has_playable_entity(level: Level) -> bool:
	if not level.board:
		return false
	for entity: Entity in level.board.get_entities():
		if is_instance_valid(entity) and entity.is_playable \
				and not entity.is_dead:
			return true
	return false
