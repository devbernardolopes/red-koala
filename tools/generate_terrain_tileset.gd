extends SceneTree


func _init() -> void:
	var texture: Texture2D = load("res://assets/tiles/terrain_64.png") as Texture2D
	if not texture:
		push_error("Could not load terrain_64.png")
		quit(1)
		return

	var tileset: TileSet = TileSet.new()
	tileset.tile_size = Vector2i(64, 64)
	tileset.add_custom_data_layer()
	tileset.set_custom_data_layer_name(0, "terrain_id")
	tileset.set_custom_data_layer_type(0, 4)
	tileset.add_occlusion_layer()
	tileset.set_occlusion_layer_light_mask(0, 1)

	var source: TileSetAtlasSource = TileSetAtlasSource.new()
	source.texture = texture
	source.texture_region_size = Vector2i(64, 64)
	source.create_tile(Vector2i(0, 0))
	source.create_tile(Vector2i(1, 0))
	source.create_tile(Vector2i(2, 0))
	source.create_tile(Vector2i(3, 0))
	tileset.add_source(source, 0)

	var wall_tile: TileData = source.get_tile_data(Vector2i(0, 0), 0)
	wall_tile.set_custom_data(&"terrain_id", "wall")
	var occluder: OccluderPolygon2D = OccluderPolygon2D.new()
	occluder.polygon = PackedVector2Array([
			Vector2(-31.0, -31.0), Vector2(31.0, -31.0),
			Vector2(31.0, 31.0), Vector2(-31.0, 31.0)])
	wall_tile.add_occluder_polygon(0)
	wall_tile.set_occluder_polygon(0, 0, occluder)
	var error: Error = ResourceSaver.save(
			tileset, "res://resources/tilesets/terrain.tres")
	if error != OK:
		push_error("Could not save terrain TileSet: %s" % error)
		quit(1)
		return
	print("Generated terrain TileSet.")
	quit()
