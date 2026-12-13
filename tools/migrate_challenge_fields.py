#!/usr/bin/env python3
"""Removes the retired EntityData fields challenge, difficulty and
xp_reward from authored resources and scenes.

Challenge rating and XP reward are computed from entity stats (see
scripts/combat/challenge.gd), so the old authored numbers -- which came
from 5e or another game, on a different scale -- are deliberately
discarded. Every removed value is printed per file so the owner can see
what went. Only files that use the entity data script are touched, and
every other byte is preserved.

Usage:
  migrate_challenge_fields.py [--dry-run] [--root PATH]

Running the script again is a no-op.
"""
import argparse
import re
import sys
from pathlib import Path

ENTITY_DATA_SCRIPT_PATH = "res://resources/entity_data.gd"
FIELD_NAMES = ("challenge", "difficulty", "xp_reward")
FIELD_RE = re.compile(r"^(?P<field>%s) = (?P<value>.+)$"
                      % "|".join(FIELD_NAMES))


def migrate_file(path, rel_label):
    lines = path.read_text(encoding="utf-8").split("\n")
    if lines and lines[-1] == "":
        lines.pop()
    if ENTITY_DATA_SCRIPT_PATH not in "\n".join(lines):
        return None

    removed = []
    kept = []
    for line in lines:
        match = FIELD_RE.match(line)
        if match:
            removed.append("%s = %s" % (match.group("field"),
                                        match.group("value")))
        else:
            kept.append(line)
    if not removed:
        return None

    print("%s: removed %s" % (rel_label, ", ".join(removed)))
    return "\n".join(kept) + "\n"


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--root", default=None,
                        help="Repository root (default: parent of tools/)")
    args = parser.parse_args()

    root = Path(args.root) if args.root else Path(__file__).resolve().parent.parent
    files = []
    for subdir in ("resources", "scenes"):
        base = root / subdir
        files += sorted(base.rglob("*.tres")) + sorted(base.rglob("*.tscn"))
    outputs = []
    for path in files:
        rel = path.relative_to(root).as_posix()
        result = migrate_file(path, rel)
        if result is not None:
            outputs.append((path, result))

    if args.dry_run:
        print("Dry run: %d file(s) would change; nothing written." % len(outputs))
        return 0
    for path, result in outputs:
        path.write_text(result, encoding="utf-8")
    print("Migrated %d file(s)." % len(outputs))
    return 0


if __name__ == "__main__":
    sys.exit(main())
