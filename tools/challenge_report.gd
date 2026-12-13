extends Node

## Prints the challenge rating and XP reward of every authored entity
## kind at levels 1, 5, 10 and 20, plus the benchmark hero at the same
## levels, so the Challenge tunables can be reviewed without playing.
## Run with: godot --headless tools/challenge_report.tscn

const REPORT_LEVELS: Array[int] = [1, 5, 10, 20]
const ROW_FORMAT: String = "%-28s %5d %8d %4d %8.2f %9.2f %8.3f %8.3f %8d %s"


func _ready() -> void:
	call_deferred("_run")


func _run() -> void:
	var paths: Array[String] = []
	_collect_resource_paths("res://resources/entities", paths)
	paths.sort()

	print("%-28s %5s %8s %4s %8s %9s %8s %8s %8s %s" % ["id", "level",
			"exp_hp", "ac", "dpr", "power", "raw_cr", "cr", "xp", ""])
	print("------------------------------------------------------------------------------")

	for bench_level: int in REPORT_LEVELS:
		var bench_values: Dictionary = Challenge.benchmark_breakdown(bench_level)
		var bench_hp: int = roundi(
				Challenge.BENCH_HP_BASE
				+ Challenge.BENCH_HP_PER_LEVEL * float(bench_level - 1))
		print(ROW_FORMAT % [
			"benchmark hero", bench_level, bench_hp,
			roundi(float(bench_values["ac"])), float(bench_values["dpr"]),
			float(bench_values["power"]), float(bench_values["raw_cr"]),
			float(bench_values["cr"]), int(bench_values["xp"]), ""])

	for path: String in paths:
		var entity_data: EntityData = load(path) as EntityData
		if not entity_data or not entity_data.race:
			continue
		var row_id: String = String(entity_data.id)
		if row_id.is_empty():
			row_id = path.get_file().get_basename()
		for report_level: int in REPORT_LEVELS:
			var entity: Entity = Entity.new()
			entity.data = entity_data
			entity.level = report_level
			entity._update_abilities()
			entity._init_values()
			var values: Dictionary = Challenge.breakdown(entity)
			var marker: String = "*" if entity_data.challenge_override >= 0.0 else ""
			print(ROW_FORMAT % [
				row_id, report_level, entity.get_expected_max_hit_points(),
				int(values["ac"]), float(values["dpr"]),
				float(values["power"]), float(values["raw_cr"]),
				float(values["cr"]), int(values["xp"]), marker])
			entity.free()

	var summary: String = (
			"Constants: REFERENCE_SPEED=%0.2f REFERENCE_AC=%d AC_STEP=%0.2f "
			+ "DEFENSE_MIN=%0.1f HIT_MIN=%0.2f HIT_MAX=%0.2f DPR_FLOOR=%0.2f "
			+ "BONUS_MIN=%0.1f BONUS_MAX=%0.1f KILLS_PER_LEVEL=%0.1f "
			+ "BENCH_HP_BASE=%0.1f BENCH_HP_PER_LEVEL=%0.1f BENCH_AC=%d "
			+ "BENCH_ATTACK_ABILITY_MOD=%d BENCH_WEAPON=%dd%d BENCH_SPEED=%0.1f "
			+ "BENCH_DAMAGE_PER_LEVEL=%0.2f BENCH_AC_PER_LEVEL=%0.2f"
			) % [
			Challenge.REFERENCE_SPEED, Challenge.REFERENCE_AC,
			Challenge.AC_STEP, Challenge.DEFENSE_MIN, Challenge.HIT_MIN,
			Challenge.HIT_MAX, Challenge.DPR_FLOOR, Challenge.BONUS_MIN,
			Challenge.BONUS_MAX, Challenge.KILLS_PER_LEVEL,
			Challenge.BENCH_HP_BASE, Challenge.BENCH_HP_PER_LEVEL,
			Challenge.BENCH_AC, Challenge.BENCH_ATTACK_ABILITY_MOD,
			Challenge.BENCH_DICE, Challenge.BENCH_SIDES, Challenge.BENCH_SPEED,
			Challenge.BENCH_DAMAGE_PER_LEVEL, Challenge.BENCH_AC_PER_LEVEL]
	print(summary)
	call_deferred("_finish")


func _finish() -> void:
	await get_tree().process_frame
	get_tree().quit(0)


func _collect_resource_paths(dir_path: String, results: Array[String]) -> void:
	var dir: DirAccess = DirAccess.open(dir_path)
	if not dir:
		return
	dir.list_dir_begin()
	var file_name: String = dir.get_next()
	while file_name != "":
		if not file_name.begins_with("."):
			var child_path: String = dir_path.path_join(file_name)
			if dir.current_is_dir():
				_collect_resource_paths(child_path, results)
			elif file_name.ends_with(".tres"):
				results.append(child_path)
		file_name = dir.get_next()
	dir.list_dir_end()
