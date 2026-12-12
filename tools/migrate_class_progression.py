#!/usr/bin/env python3
"""Migrates class HP/mana fields to DiceProgression resources and authors
placeholder progressions on the classless entity kinds.

ClassData used to store base_hit_points / hit_die_count / hit_die_sides and
the mana equivalents as six loose ints. Each class now has hp_progression
and mana_progression DiceProgression sub-resources instead; every existing
number is preserved (a field absent from a .tres meant the ClassData script
default). EntityData gains the same two fields, used only when the entity
has no class; the existing classless kinds get placeholder progressions
(ENTITY_PLACEHOLDERS below — baby dragon and ghost bases reuse their
authored EntityData.hit_points values, and kinds authored with 0 mana keep
a null mana progression).

Uids, ids and every unrelated line are preserved byte-for-byte. Running
the script again is a no-op: already-migrated files are skipped.

Usage:
  migrate_class_progression.py [--dry-run] [--root PATH]

Requires resources/dice_progression.gd.uid to exist (run
`godot --headless --import` once after creating dice_progression.gd).
"""
import argparse
import re
import sys
from pathlib import Path

NEW_SCRIPT_PATH = "res://resources/dice_progression.gd"
FIELD_DEFAULTS = {"base": 1, "dice_count": 1, "dice_sides": 0, "fixed_bonus": 0}
FIELD_ORDER = ["base", "dice_count", "dice_sides", "fixed_bonus"]
OLD_FIELDS = [
    "base_hit_points", "hit_die_count", "hit_die_sides",
    "base_mana_points", "mana_die_count", "mana_die_sides",
]
# ClassData script defaults at migration time, used for fields a .tres
# omits (and as a fallback once class_data.gd no longer declares them).
HISTORICAL_DEFAULTS = {
    "base_hit_points": 1, "hit_die_count": 1, "hit_die_sides": 6,
    "base_mana_points": 1, "mana_die_count": 0, "mana_die_sides": 0,
}

# Placeholder progressions for the classless entity kinds:
# (base, dice_count, dice_sides, fixed_bonus); None means no progression.
ENTITY_PLACEHOLDERS = {
    "resources/entities/dragons/adult_red_dragon.tres":
        {"hp": (200, 4, 10, 0), "mana": (40, 2, 6, 0)},
    "resources/entities/dragons/baby_red_dragon.tres":
        {"hp": (178, 2, 8, 0), "mana": None},
    "resources/entities/demons/basic_demon.tres":
        {"hp": (30, 2, 8, 0), "mana": None},
    "resources/entities/aberrations/beholder.tres":
        {"hp": (120, 3, 8, 0), "mana": (50, 2, 6, 0)},
    "resources/entities/echoes/ghost.tres":
        {"hp": (22, 1, 8, 0), "mana": None},
    "resources/entities/humans/human.tres":
        {"hp": (8, 1, 8, 0), "mana": (2, 1, 4, 0)},
    "resources/entities/fungi/yellow_mold.tres":
        {"hp": (5, 1, 6, 0), "mana": None},
}

EXT_RE = re.compile(
    r'^\[ext_resource type="(?P<type>[^"]+)"'
    r'(?: uid="(?P<uid>[^"]+)")?'
    r' path="(?P<path>[^"]+)" id="(?P<id>[^"]+)"\]$')
INT_PROP_RE = re.compile(r'^(?P<name>\w+) = (?P<value>-?\d+)$')


class MigrationError(Exception):
    pass


def class_field_defaults(root):
    defaults = dict(HISTORICAL_DEFAULTS)
    class_data = root / "resources" / "class_data.gd"
    if class_data.exists():
        text = class_data.read_text(encoding="utf-8")
        for name in OLD_FIELDS:
            match = re.search(
                r"@export var %s: int = (-?\d+)" % name, text)
            if match:
                defaults[name] = int(match.group(1))
    return defaults


def parse_ext_resources(lines):
    exts = {}
    for index, line in enumerate(lines):
        match = EXT_RE.match(line)
        if match:
            exts[match.group("id")] = (match.group("path"), index)
    return exts


def resource_int_props(lines):
    """Maps property name -> (value, line index) inside [resource]."""
    props = {}
    in_resource = False
    for index, line in enumerate(lines):
        if line == "[resource]":
            in_resource = True
            continue
        if in_resource:
            match = INT_PROP_RE.match(line)
            if match:
                props[match.group("name")] = (int(match.group("value")), index)
    return props


def free_ext_id(used_ids):
    number = 1
    while True:
        candidate = "%d_dice%d" % (number, number)
        if candidate not in used_ids:
            return candidate
        number += 1


def build_block(sub_id, ext_id, script_uid, values):
    out = [
        '[sub_resource type="Resource" id="%s"]' % sub_id,
        'script = ExtResource("%s")' % ext_id,
    ]
    for field in FIELD_ORDER:
        if values[field] != FIELD_DEFAULTS[field]:
            out.append("%s = %d" % (field, values[field]))
    out.append('metadata/_custom_type_script = "%s"' % script_uid)
    return out


def values_tuple_to_dict(values):
    return dict(zip(FIELD_ORDER, values))


def format_values(values):
    return "{%s}" % ", ".join("%s=%d" % (field, values[field]) for field in FIELD_ORDER)


def insert_blocks_before_resource(lines, new_blocks):
    if "[resource]" not in lines:
        raise MigrationError("no [resource] section found")
    res_index = lines.index("[resource]")
    head = lines[:res_index]
    while head and head[-1] == "":
        head.pop()
    separator = [""] if head else []
    return head + separator + new_blocks + [""] + lines[res_index:]


def ensure_script_ext(lines, script_uid):
    """Returns (lines, ext_id), adding the DiceProgression ext_resource
    after the last ext_resource line when the file has none yet."""
    exts = parse_ext_resources(lines)
    for ext_id, (path, _) in exts.items():
        if path == NEW_SCRIPT_PATH:
            return lines, ext_id
    ext_id = free_ext_id(set(exts))
    new_line = ('[ext_resource type="Script" uid="%s" path="%s" id="%s"]'
                % (script_uid, NEW_SCRIPT_PATH, ext_id))
    insert_at = 0
    for index, line in enumerate(lines):
        if EXT_RE.match(line):
            insert_at = index + 1
    lines.insert(insert_at, new_line)
    return lines, ext_id


def migrate_class_file(path, rel_label, defaults, script_uid):
    lines = path.read_text(encoding="utf-8").split("\n")
    if lines and lines[-1] == "":
        lines.pop()
    props = resource_int_props(lines)
    has_new = any(line.startswith("hp_progression = ") for line in lines)
    has_old = any(line.startswith("mana_progression = ") for line in lines)
    if has_new or has_old:
        if any(name in props for name in OLD_FIELDS):
            raise MigrationError("%s: has both old and new progression fields" % rel_label)
        print("%s: already migrated, skipping" % rel_label)
        return None

    def value(name):
        return props[name][0] if name in props else defaults[name]

    hp = {"base": value("base_hit_points"), "dice_count": value("hit_die_count"),
          "dice_sides": value("hit_die_sides"), "fixed_bonus": 0}
    mana = {"base": value("base_mana_points"), "dice_count": value("mana_die_count"),
            "dice_sides": value("mana_die_sides"), "fixed_bonus": 0}

    lines, ext_id = ensure_script_ext(lines, script_uid)
    blocks = (build_block("DiceProgression_hp", ext_id, script_uid, hp)
              + [""]
              + build_block("DiceProgression_mana", ext_id, script_uid, mana))

    props = resource_int_props(lines)
    old_indices = sorted(props[name][1] for name in OLD_FIELDS if name in props)
    if not old_indices:
        raise MigrationError("%s: no old progression fields to migrate" % rel_label)
    drop = set()
    for name in OLD_FIELDS:
        if name in props:
            drop.add(props[name][1])
    first = old_indices[0]
    out = []
    for index, line in enumerate(lines):
        if index == first:
            out.append('hp_progression = SubResource("DiceProgression_hp")')
            out.append('mana_progression = SubResource("DiceProgression_mana")')
            continue
        if index in drop:
            continue
        out.append(line)
    out = insert_blocks_before_resource(out, blocks)
    validate(out, "hp_progression", rel_label)
    print("%s: hp=%s mana=%s" % (rel_label, format_values(hp), format_values(mana)))
    return "\n".join(out) + "\n"


def migrate_entity_file(path, rel_label, placeholders, script_uid):
    lines = path.read_text(encoding="utf-8").split("\n")
    if lines and lines[-1] == "":
        lines.pop()
    if any(line.startswith("hp_progression = ") for line in lines):
        print("%s: already migrated, skipping" % rel_label)
        return None

    lines, ext_id = ensure_script_ext(lines, script_uid)
    blocks = []
    prop_lines = []
    for kind, prop_name in (("hp", "hp_progression"), ("mana", "mana_progression")):
        values = placeholders[kind]
        if values is None:
            continue
        sub_id = "DiceProgression_%s" % kind
        if blocks:
            blocks.append("")
        blocks.extend(build_block(sub_id, ext_id, script_uid,
                                  values_tuple_to_dict(values)))
        prop_lines.append('%s = SubResource("%s")' % (prop_name, sub_id))

    out = insert_blocks_before_resource(lines, blocks)
    res_index = out.index("[resource]")
    anchor = None
    for index in range(res_index, len(out)):
        if out[index].startswith("base_abilities = "):
            anchor = index
            break
        if anchor is None and out[index].startswith("script = "):
            anchor = index
    if anchor is None:
        raise MigrationError("%s: no anchor line in [resource]" % rel_label)
    for offset, prop_line in enumerate(prop_lines):
        out.insert(anchor + 1 + offset, prop_line)
    validate(out, "hp_progression", rel_label)
    summary = "; ".join(
        "%s=%s" % (kind, format_values(values_tuple_to_dict(placeholders[kind]))
                   if placeholders[kind] else "null")
        for kind in ("hp", "mana"))
    print("%s: placeholders %s" % (rel_label, summary))
    return "\n".join(out) + "\n"


def validate(lines, new_prop, rel_label):
    if "[resource]" not in lines:
        raise MigrationError("%s: no [resource] section after migration" % rel_label)
    res_index = lines.index("[resource]")
    for index, line in enumerate(lines):
        if line.startswith(new_prop + " = ") and index < res_index:
            raise MigrationError("%s: %s landed outside [resource]" % (rel_label, new_prop))
    for name in OLD_FIELDS:
        if any(line.startswith(name + " = ") for line in lines[res_index:]):
            raise MigrationError("%s: old field %s still present" % (rel_label, name))


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--root", default=None,
                        help="Repository root (default: parent of tools/)")
    args = parser.parse_args()

    root = Path(args.root) if args.root else Path(__file__).resolve().parent.parent
    uid_file = root / "resources" / "dice_progression.gd.uid"
    if not uid_file.exists():
        print("Missing %s; run `godot --headless --import` first." % uid_file,
              file=sys.stderr)
        return 1
    script_uid = uid_file.read_text(encoding="utf-8").strip()
    defaults = class_field_defaults(root)

    outputs = []
    try:
        for class_file in sorted((root / "resources" / "classes").glob("*.tres")):
            rel_label = class_file.relative_to(root).as_posix()
            result = migrate_class_file(class_file, rel_label, defaults, script_uid)
            if result is not None:
                outputs.append((class_file, result))
        for rel_posix, placeholders in sorted(ENTITY_PLACEHOLDERS.items()):
            entity_file = root / rel_posix
            result = migrate_entity_file(entity_file, rel_posix, placeholders, script_uid)
            if result is not None:
                outputs.append((entity_file, result))
    except MigrationError as error:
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
