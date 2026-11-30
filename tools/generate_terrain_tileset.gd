extends SceneTree


func _init() -> void:
	var lava_shader: Shader = load("res://shaders/lava.gdshader") as Shader
	var lava_noise: FastNoiseLite = FastNoiseLite.new()
	var lava_noise_texture: NoiseTexture2D = NoiseTexture2D.new()
	lava_noise_texture.noise = lava_noise
	var lava_tile_material: ShaderMaterial = ShaderMaterial.new()
	lava_tile_material.shader = lava_shader
	lava_tile_material.set_shader_parameter("timeScaleFactor", 0.04)
	lava_tile_material.set_shader_parameter("noise_texture", lava_noise_texture)
	var material_error: Error = ResourceSaver.save(
			lava_tile_material, "res://resources/materials/lava_tile.tres")
	if material_error != OK:
		push_error("Could not save lava tile material: %s" % material_error)
		quit(1)
		return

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
	source.create_tile(Vector2i(4, 0))
	tileset.add_source(source, 0)

	var wall_tile: TileData = source.get_tile_data(Vector2i(0, 0), 0)
	wall_tile.set_custom_data(&"terrain_id", "wall")
	var occluder: OccluderPolygon2D = OccluderPolygon2D.new()
	occluder.polygon = PackedVector2Array([
			Vector2(-31.0, -31.0), Vector2(31.0, -31.0),
			Vector2(31.0, 31.0), Vector2(-31.0, 31.0)])
	wall_tile.add_occluder_polygon(0)
	wall_tile.set_occluder_polygon(0, 0, occluder)

	var dungeon_floor_tile: TileData = source.get_tile_data(Vector2i(1, 0), 0)
	dungeon_floor_tile.set_custom_data(&"terrain_id", "dungeon_floor")

	var grass_tile: TileData = source.get_tile_data(Vector2i(2, 0), 0)
	grass_tile.set_custom_data(&"terrain_id", "grass")

	var lava_tile: TileData = source.get_tile_data(Vector2i(3, 0), 0)
	lava_tile.set_custom_data(&"terrain_id", "lava")
	var lava_material: ShaderMaterial = load(
			"res://resources/materials/lava_tile.tres") as ShaderMaterial
	if lava_material:
		lava_tile.material = lava_material

	var rubble_tile: TileData = source.get_tile_data(Vector2i(4, 0), 0)
	rubble_tile.set_custom_data(&"terrain_id", "rubble")
	var error: Error = ResourceSaver.save(
			tileset, "res://resources/tilesets/terrain.tres")
	if error != OK:
		push_error("Could not save terrain TileSet: %s" % error)
		quit(1)
		return
	print("Generated terrain TileSet.")
	quit()
