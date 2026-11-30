# Levels

To author a level, duplicate `scenes/levels/level_01.tscn` and edit its
contents. Create a matching `resources/levels/<name>.tres` resource with a
unique `id`, a display `name`, and the level scene's `scene_path`.

To connect two levels, add `Stairs` to each level and set a unique
`stairs_id` within that level, plus `target_level` and `target_stairs_id`
pointing to the matching stairs in the other level. `LevelData` stores the
scene path as a string, so linked levels do not create cyclic resource
dependencies.

## Painting terrain

The `Ground` and `Walls` `TileMapLayer` nodes share
`resources/tilesets/terrain.tres`. Paint terrain tiles from that TileSet:

- `Ground` contains walkable and ground terrain such as floor, grass and
  lava.
- `Walls` contains blocking terrain.
- Keep the layer names `Ground` and `Walls`; fog and level loading use them
  by name.

Each painted tile must have a `terrain_id` custom data value. `Level` reads
that value at load time and resolves it through `Terrains`; the Board stores
the resulting `TerrainData` for movement, sight and later terrain effects.

To add a terrain:

1. Create `resources/terrain/<id>.tres` as a `TerrainData` with a unique
   `id`.
2. Add or reserve an atlas tile in `assets/tiles/terrain_64.png`.
3. Add the tile to `resources/tilesets/terrain.tres` and set
   `terrain_id` to the resource's `id`.
