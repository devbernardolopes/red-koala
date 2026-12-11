class_name EntityBars
extends Node2D

## World-space hit point and mana bars drawn beside an [Entity].
##
## The health bar sits to the right of the entity's footprint and the mana bar
## to the left. Both are as tall as the entity's visual ([code]tile_size[/code]
## tiles) and fill from the bottom up over a black empty area. A pool at its
## maximum hides its bar, so a full-health entity shows none.
##
## Created at runtime by [method Entity._create_bars], never in the editor.

## Bar width one tile wide; larger footprints get proportionally wider bars.
const WIDTH_PER_TILE: int = 4
## Distance between the footprint edge and the bar.
const GAP: int = 3
const HEALTH_COLOR: Color = Color(0.8, 0.1, 0.1)
const MANA_COLOR: Color = Color(0.2, 0.4, 1.0)
const EMPTY_COLOR: Color = Color.BLACK

var entity: Entity = null


## Binds the bars to [param owner_entity], draws them above the world and starts
## following that entity's stats.
func setup(owner_entity: Entity) -> void:
	entity = owner_entity
	z_index = 10
	if not entity.stats_changed.is_connected(refresh):
		entity.stats_changed.connect(refresh)
	refresh()


## Recomputes whether either bar is needed and redraws them. Safe to call at
## any time, including before the entity's stats are initialised.
func refresh() -> void:
	visible = _should_show_health() or _should_show_mana()
	queue_redraw()


func _draw() -> void:
	if not is_instance_valid(entity):
		return
	var _tile: int = maxi(entity.tile_size, 1)
	var bar_height: float = float(_tile * Helper.LENGTH)
	var bar_width: float = float(WIDTH_PER_TILE * _tile)
	var top: float = -bar_height * 0.5
	var right_x: float = float(_tile * Helper.HALF_LENGTH) + GAP
	var left_x: float = -(float(_tile * Helper.HALF_LENGTH) + GAP + bar_width)
	if _should_show_health():
		_draw_bar(
				Rect2(right_x, top, bar_width, bar_height),
				_health_ratio(),
				HEALTH_COLOR)
	if _should_show_mana():
		_draw_bar(
				Rect2(left_x, top, bar_width, bar_height),
				_mana_ratio(),
				MANA_COLOR)


## Draws one bar: a black background with the coloured fill anchored to the
## bottom, so it empties from the top down.
func _draw_bar(rect: Rect2, ratio: float, fill_color: Color) -> void:
	draw_rect(rect, EMPTY_COLOR, true)
	var filled_height: float = rect.size.y * clampf(ratio, 0.0, 1.0)
	if filled_height <= 0.0:
		return
	draw_rect(
			Rect2(
					rect.position.x,
					rect.end.y - filled_height,
					rect.size.x,
					filled_height),
			fill_color,
			true)


func _should_show_health() -> bool:
	return (is_instance_valid(entity) and not entity.is_dead
			and entity.hit_points < entity.max_hit_points)


func _should_show_mana() -> bool:
	return (is_instance_valid(entity) and not entity.is_dead
			and entity.is_playable and entity.max_mana_points > 0
			and entity.mana_points < entity.max_mana_points)


func _health_ratio() -> float:
	if entity.max_hit_points <= 0:
		return 0.0
	return float(entity.hit_points) / float(entity.max_hit_points)


func _mana_ratio() -> float:
	if entity.max_mana_points <= 0:
		return 0.0
	return float(entity.mana_points) / float(entity.max_mana_points)
