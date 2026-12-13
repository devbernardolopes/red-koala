# AGENTS.md

This is a 2D game being developed in Godot 4 that will be a mix between a sokoban-like game and a turn-based fantasy adventure inspired by retro dungeon crawlers.

## Requirements

- Godot 4.8 using GDScript and following Godot's own code style guidelines.

## Testing

All **gameplay** testing is manual by the human after every iteration: do not run the main game scene.
The testing device is:

1. Samsung Odyssey laptop running Omarchy Quattro in 1920 x 1080 @ 60 Hz.

The automated suite lives in `tests/`: every `tests/<name>_test.tscn` is a headless scene that prints its result and exits non-zero on failure. Run it with:

```sh
tools/run_tests.sh          # whole suite
tools/run_tests.sh wand     # scenes whose name matches "wand"
```

The runner bounds each scene with a timeout, treats engine-level errors as failures (shutdown leak noise excepted) and prints a summary. Run it before every commit that touches gameplay code.

Tests should derive expectations from authored resources (`level_01.tscn`, `resources/**`) instead of hardcoding content values, so retuning content does not break the suite.

## Agent Workflow Notes

- Godot 4 API differs from Godot 3. When unsure about a property or method, check the Godot 4.8 docs instead of guessing.
- Avoid local variables or parameters that shadow existing member variables (GDScript warns on shadowing). If a local/parameter name would collide with a member (e.g. a method parameter named `scale` when the class is a Node2D that already has `scale` ), rename the local/parameter with a `_` prefix (e.g. `_scale`).
- Don't bother reading the contents of `res://addons` because they're just third-party plug-ins and their code isn't relevant to this development.
- Don't use backslash to break long lines, instead use parenthesised multi-line.

## Commit Convention

When there are changes to commit, AI agents should suggest an one-line commit message at the end of their response following conventional commit format: `type(scope): description`. Use types like `feat`, `fix`, `refactor`, `docs`, `chore` and keep descriptions concise but descriptive — focus on the "why" rather than the "what". This message must be in own line to facilitate copying.
