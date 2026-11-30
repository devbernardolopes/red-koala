class_name Terrains
extends RefCounted

const TERRAIN_DIR: String = "res://resources/terrain/"

static var _registry: Dictionary[StringName, TerrainData] = {}
static var _scanned: bool = false


static func get_by_id(id: StringName) -> TerrainData:
	_scan()
	if id == &"":
		push_warning("Terrain has no terrain_id.")
		return null
	if not _registry.has(id):
		push_warning("Unknown terrain id '%s'." % id)
		return null
	return _registry[id]


static func _scan() -> void:
	if _scanned:
		return
	_scanned = true
	var directory: DirAccess = DirAccess.open(TERRAIN_DIR)
	if not directory:
		push_warning("Could not scan terrain directory: %s" % TERRAIN_DIR)
		return
	directory.list_dir_begin()
	var filename: String = directory.get_next()
	while not filename.is_empty():
		if not directory.current_is_dir():
			var resource_path: String = _terrain_resource_path(filename)
			if not resource_path.is_empty():
				var data: TerrainData = load(resource_path) as TerrainData
				if data:
					if data.id == &"":
						push_warning("Terrain resource %s has no id." % resource_path)
					elif _registry.has(data.id):
						push_warning(
								"Duplicate terrain id '%s' in %s."
								% [data.id, resource_path])
					else:
						_registry[data.id] = data
		filename = directory.get_next()
	directory.list_dir_end()


static func _terrain_resource_path(filename: String) -> String:
	var canonical_name: String = filename
	if canonical_name.ends_with(".remap"):
		canonical_name = canonical_name.substr(0, canonical_name.length() - 6)
	if not canonical_name.ends_with(".tres"):
		return ""
	return TERRAIN_DIR.path_join(canonical_name)
