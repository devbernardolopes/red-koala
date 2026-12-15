@tool
extends EntityConditionTask

## Succeeds when the entity has a usable natural ranged attack lined up on
## the current target: a non-empty ranged pool, no ranged item loadout
## (item ranged weapons take over from natural attacks), a visible target
## that melee cannot already reach, a straight eight-direction line at
## distance 2..the pool's longest reach with the diagonal corner rule
## satisfied, and a projectile trace that hits the target first. On
## success the firing direction is stored on the blackboard for the
## natural ranged attack action to reuse.


func _generate_name() -> String:
	return "Target in natural ranged line"


func _tick(_delta: float) -> Status:
	var entity: Entity = _entity()
	var board: Board = _board()
	var perception: Perception = _perception()
	var target: Entity = blackboard.get_var(BrainBlackboard.TARGET, null, false) as Entity
	if not entity or not board or not perception:
		return FAILURE
	if not is_instance_valid(target) or target == entity or target.is_dead:
		return FAILURE
	var ranged_pool: Array[NaturalAttackData] = Combat.natural_attacks_for(
			entity, true)
	if ranged_pool.is_empty():
		return FAILURE
	if Ranged.can_use(entity):
		return FAILURE
	if not perception.can_see(entity, target):
		return FAILURE
	if board.can_reach_adjacent_attack(entity, target):
		return FAILURE
	var origin: Vector2i = board.get_origin(entity)
	var delta: Vector2i = board.get_origin(target) - origin
	if delta == Vector2i.ZERO:
		return FAILURE
	if not (delta.x == 0 or delta.y == 0 or absi(delta.x) == absi(delta.y)):
		return FAILURE
	var max_range: int = 0
	for natural_attack: NaturalAttackData in ranged_pool:
		max_range = maxi(max_range, maxi(
				natural_attack.min_range, natural_attack.max_range))
	var distance: int = maxi(absi(delta.x), absi(delta.y))
	if distance < 2 or distance > max_range:
		return FAILURE
	var dir: Vector2i = Vector2i(signi(delta.x), signi(delta.y))
	if dir.x != 0 and dir.y != 0:
		if (board.is_projectile_solid(origin + Vector2i(dir.x, 0))
				or board.is_projectile_solid(origin + Vector2i(0, dir.y))):
			return FAILURE
	var trace: Dictionary = board.trace_projectile(origin, dir, distance, entity)
	if trace.get("hit") != target:
		return FAILURE
	blackboard.set_var(BrainBlackboard.NATURAL_RANGED_DIRECTION, dir)
	return SUCCESS
