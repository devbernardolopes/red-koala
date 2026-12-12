#!/usr/bin/env python3
"""Removes dead stat fields from entity/race resources (Phase 4 cleanup).

EntityData loses playable, level, attack, defense, hit_points and
mana_points (per-instance Entity properties and the DiceProgression fields
own those stats now); explicit speed values are kept, since EntityData.speed
is now an override that only applies when > 0. RaceData loses body_old
(along with ext_resources only it referenced) and base_defense: an explicit
non-default base_defense carries over as natural_armor, the default 10 just
disappears (natural_armor defaults to 0).

Usage:
  migrate_stat_ownership.py [--dry-run] [--root PATH]

Running the script again is a no-op.
"""
import argparse
import re
import sys
from pathlib import Path

REMOVED_ENTITY_FIELDS = ["playable", "level", "attack", "defense",
                         "hit_points", "mana_points"]
OLD_RACE_DEFENSE_DEFAULT = 10

EXT_RE = re.compile(
    r'^\[ext_resource type="(?P<type>[^"]+)"'
    r'(?: uid="(?P<uid>[^"]+)")?'
    r' path="(?P<path>[^"]+)" id="(?P<id>[^"]+)"\]$')
EXT_REF_RE = re.compile(r'ExtResource\("(?P<id>[^"]+)"\)')
FIELD_LINE_RE = re.compile(r'^(?P<name>\w+) = (?P<value>.*)$')


def resource_section_lines(lines):
    """(start, end) indexes of the [resource] section; end exclusive."""
    start = None
    for index, line in enumerate(lines):
        if line == "[resource]":
            start = index
        elif start is not None and line.startswith("["):
            return start, index
    return start, len(lines)


def migrate_entity_file(path, rel_label):
    lines = path.read_text(encoding="utf-8").split("\n")
    if lines and lines[-1] == "":
        lines.pop()
    start, end = resource_section_lines(lines)
    if start is None:
        raise ValueError("%s: no [resource] section" % rel_label)
    dropped = []
    out = []
    for index, line in enumerate(lines):
        match = FIELD_LINE_RE.match(line) if start <= index < end else None
        if match and match.group("name") in REMOVED_ENTITY_FIELDS:
            dropped.append("%s=%s" % (match.group("name"), match.group("value")))
            continue
        out.append(line)
    speed = next((line for line in out[start:end]
                  if line.startswith("speed = ")), None)
    if not dropped:
        return None
    notes = ["dropped %s" % ", ".join(dropped)]
    if speed:
        notes.append("kept %s" % speed)
    print("%s: %s" % (rel_label, "; ".join(notes)))
    return "\n".join(out) + "\n"


def migrate_race_file(path, rel_label):
    lines = path.read_text(encoding="utf-8").split("\n")
    if lines and lines[-1] == "":
        lines.pop()
    start, end = resource_section_lines(lines)
    if start is None:
        raise ValueError("%s: no [resource] section" % rel_label)

    notes = []
    body_old_refs = set()
    out = []
    for index, line in enumerate(lines):
        match = FIELD_LINE_RE.match(line) if start <= index < end else None
        if match and match.group("name") == "body_old":
            body_old_refs.update(EXT_REF_RE.findall(line))
            notes.append("dropped body_old")
            continue
        if match and match.group("name") == "base_defense":
            value = match.group("value").strip()
            if value == str(OLD_RACE_DEFENSE_DEFAULT):
                notes.append("dropped base_defense=%s (default)" % value)
                continue
            out.append("natural_armor = %s" % value)
            notes.append("base_defense=%s -> natural_armor" % value)
            continue
        out.append(line)

    if body_old_refs:
        body = "\n".join(out)
        pruned = []
        for line in out:
            match = EXT_RE.match(line)
            if match and match.group("id") in body_old_refs \
                    and body.count('ExtResource("%s")' % match.group("id")) == 0:
                continue
            pruned.append(line)
        removed_count = len(out) - len(pruned)
        out = pruned
        if removed_count:
            notes.append("removed %d unused ext_resource(s)" % removed_count)

    if not notes:
        return None
    print("%s: %s" % (rel_label, "; ".join(notes)))
    return "\n".join(out) + "\n"


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--root", default=None,
                        help="Repository root (default: parent of tools/)")
    args = parser.parse_args()

    root = Path(args.root) if args.root else Path(__file__).resolve().parent.parent
    outputs = []
    try:
        for entity_file in sorted((root / "resources/entities").rglob("*.tres")):
            rel = entity_file.relative_to(root).as_posix()
            result = migrate_entity_file(entity_file, rel)
            if result is not None:
                outputs.append((entity_file, result))
        for race_file in sorted((root / "resources/races").glob("*.tres")):
            rel = race_file.relative_to(root).as_posix()
            result = migrate_race_file(race_file, rel)
            if result is not None:
                outputs.append((race_file, result))
    except ValueError as error:
        print("Migration aborted: %s" % error, file=sys.stderr)
        return 1

    if args.dry_run:
        print("Dry run: %d file(s) would change; nothing written." % len(outputs))
        return 0
    for path, result in outputs:
        path.write_text(result, encoding="utf-8")
    print("Migrated %d file(s)." % len(outputs))
    return 0


if __name__ == "__main__":
    sys.exit(main())
