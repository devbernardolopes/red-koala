# Levels

To author a level, duplicate `scenes/levels/level_01.tscn` and edit its
contents. Create a matching `resources/levels/<name>.tres` resource with a
unique `id`, a display `name`, and the level scene's `scene_path`.

To connect two levels, add `Stairs` to each level and set a unique
`stairs_id` within that level, plus `target_level` and `target_stairs_id`
pointing to the matching stairs in the other level. `LevelData` stores the
scene path as a string, so linked levels do not create cyclic resource
dependencies.
