class_name BrainComponent
extends Node

## Pluggable CPU brain. Assign a [BehaviorTree] resource to give an entity a
## behavior; a different resource means a different brain.
##
## The node owns a [BTPlayer] in manual mode, so nothing ticks until
## [TurnManager] calls [method take_turn]. The turn manager injects the shared
## action layer and perception helper through [method configure].

@export var behavior_tree: BehaviorTree = null
@export var enabled: bool = true

var agent: Entity = null
var actions: EntityActions = null
var perception: Perception = null
var bt_player: BTPlayer = null

## Brain ticks taken so far; injected as [constant BrainBlackboard.TURN].
var _turn: int = 0
var _home_origin: Vector2i = Vector2i.ZERO
var _has_home_origin: bool = false
## Most recent attacker and the tick it last landed, fed by the agent's
## `damaged` signal between ticks. Injected every tick so flee/provoke
## tasks can react to attackers team rules would never surface.
var _last_attacker: Entity = null
var _last_attacker_turn: int = 0


func _enter_tree() -> void:
	agent = get_parent() as Entity
	if agent:
		agent.brain = self


func _ready() -> void:
	agent = get_parent() as Entity
	if not agent:
		push_error("%s must be a child of an Entity." % name)
		return
	agent.brain = self
	if not behavior_tree:
		push_warning("%s has no behavior tree." % name)
		return
	if not agent.damaged.is_connected(_on_agent_damaged):
		agent.damaged.connect(_on_agent_damaged)
	bt_player = BTPlayer.new()
	bt_player.name = "BTPlayer"
	# The player is a child of this component, which is a child of the entity.
	bt_player.agent_node = NodePath("../..")
	bt_player.behavior_tree = behavior_tree
	bt_player.update_mode = BTPlayer.MANUAL
	bt_player.set_scene_root_hint(_find_scene_root())
	add_child(bt_player)


func _exit_tree() -> void:
	if is_instance_valid(agent):
		if agent.damaged.is_connected(_on_agent_damaged):
			agent.damaged.disconnect(_on_agent_damaged)
		if agent.brain == self:
			agent.brain = null


## Remembers who last hurt the agent, for
## [constant BrainBlackboard.LAST_ATTACKER]. The tick stamp is the brain's
## own counter, so “turns since attacked” is a subtraction on the blackboard.
func _on_agent_damaged(_amount: int, source: Entity) -> void:
	if not is_instance_valid(source) or source == agent:
		return
	_last_attacker = source
	_last_attacker_turn = _turn


func configure(_actions: EntityActions, _perception: Perception) -> void:
	actions = _actions
	perception = _perception


## Gives the brain one action opportunity. The action layer enforces that at
## most one world-mutating action happens per call.
func take_turn() -> void:
	if not enabled or not bt_player or not behavior_tree:
		return
	if not actions or not perception:
		push_warning("%s was not configured before its turn." % name)
		return
	if bt_player.get_bt_instance() == null:
		# BTPlayer initializes once the scene root is ready. Falling through
		# makes the turn manager spend a wait action, so this is safe.
		return
	_turn += 1
	var blackboard: Blackboard = bt_player.get_blackboard()
	blackboard.set_var(BrainBlackboard.ACTIONS, actions)
	blackboard.set_var(BrainBlackboard.PERCEPTION, perception)
	var actor_level: Level = Level.of(agent as Node)
	var actor_board: Board = actor_level.board if actor_level else perception.board
	blackboard.set_var(BrainBlackboard.BOARD, actor_board)
	# One sight pass feeds both lists: hostiles are the visible entities the
	# team rules call enemies (see [method Helper.are_hostile]).
	var visible: Array[Entity] = perception.visible_entities(agent)
	var hostiles: Array[Entity] = []
	for seen: Entity in visible:
		if Helper.are_hostile(agent, seen):
			hostiles.append(seen)
	blackboard.set_var(BrainBlackboard.VISIBLE_ENTITIES, visible)
	blackboard.set_var(BrainBlackboard.VISIBLE_HOSTILES, hostiles)
	blackboard.set_var(BrainBlackboard.TURN, _turn)
	if actor_board:
		var self_origin: Vector2i = actor_board.get_origin(agent)
		blackboard.set_var(BrainBlackboard.SELF_ORIGIN, self_origin)
		if not _has_home_origin:
			_home_origin = self_origin
			_has_home_origin = true
		blackboard.set_var(BrainBlackboard.HOME_ORIGIN, _home_origin)
	blackboard.set_var(BrainBlackboard.LAST_ATTACKER,
			_last_attacker if is_instance_valid(_last_attacker) else null)
	blackboard.set_var(BrainBlackboard.LAST_ATTACKER_TURN, _last_attacker_turn)
	bt_player.update(0.0)


func _find_scene_root() -> Node:
	var scene_root: Node = get_tree().current_scene
	if scene_root:
		return scene_root
	var node: Node = self
	while node.get_parent() and node.get_parent() != get_tree().root:
		node = node.get_parent()
	return node
