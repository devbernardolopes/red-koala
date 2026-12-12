#!/usr/bin/env python3
"""Migrates wand/spell effect sub-resources to the explicit Kind enum and
the renamed MysticEffectData script.

Kind is derived with the OLD get_kind() precedence (healing flag ->
HEALING, teleport flags -> TELEPORT, damage type present on the effect or
on the owning spell plus dice/sides > 0 -> DAMAGE, else NONE). Effects
matching more than one kind under the old logic are reported. The
healing_effect line is removed, kind is inserted after the script line
(omitted for NONE, the default), and wand_effect_data.gd references are
pointed at mystic_effect_data.gd (same uid). All other numbers and lines
are preserved byte-for-byte.

Usage:
  migrate_effect_kind.py [--dry-run] [--root PATH]

Running the script again is a no-op.
"""
import argparse
import re
import sys
from pathlib import Path

OLD_SCRIPT_PATH = "res://resources/wand_effect_data.gd"
NEW_SCRIPT_PATH = "res://resources/mystic_effect_data.gd"
EFFECT_SCRIPT_PATHS = {OLD_SCRIPT_PATH, "res://resources/spell_skill_level.gd"}
# MagicEffectData.Kind declaration order.
KIND_VALUES = {"NONE": 0, "HEALING": 1, "TELEPORT": 2, "DAMAGE": 3}

EXT_RE = re.compile(
    r'^\[ext_resource type="(?P<type>[^"]+)"'
    r'(?: uid="(?P<uid>[^"]+)")?'
    r' path="(?P<path>[^"]+)" id="(?P<id>[^"]+)"\]$')
SUB_HEADER_RE = re.compile(r'^\[sub_resource type="(?P<type>[^"]+)" id="(?P<id>[^"]+)"\]$')
EXT_REF_RE = re.compile(r'ExtResource\("(?P<id>[^"]+)"\)')


def parse_ext_resources(lines):
    exts = {}
    for index, line in enumerate(lines):
        match = EXT_RE.match(line)
        if match:
            exts[match.group("id")] = (match.group("path"), index)
    return exts


def parse_sub_resources(lines):
    """(id, start, end) per sub_resource block; end includes the trailing
    blank separator line when present."""
    blocks = []
    index = 0
    while index < len(lines):
        match = SUB_HEADER_RE.match(lines[index])
        if not match:
            index += 1
            continue
        start = index
        index += 1
        while index < len(lines) and lines[index] != "" \
                and not lines[index].startswith("["):
            index += 1
        end = index
        if index < len(lines) and lines[index] == "":
            index += 1
            end = index
        blocks.append((match.group("id"), start, end))
    return blocks


def block_props(lines, start, end):
    props = {}
    for line in lines[start + 1:end]:
        if "=" in line:
            key, value = line.split("=", 1)
            props[key.strip()] = value.strip()
    return props


def int_prop(props, name):
    return int(props[name]) if name in props else 0


def has_damage_type(lines, exts):
    """True when the owning resource ([resource]) sets a damage_type."""
    in_resource = False
    for line in lines:
        if line == "[resource]":
            in_resource = True
            continue
        if in_resource and line.startswith("damage_type = "):
            return True
    return False


def derive_kind(props, fallback_damage):
    healing = props.get("healing_effect") == "true"
    teleport = props.get("teleport_item") == "true" \
        or props.get("teleport_entity") == "true"
    damage = ("damage_type" in props or fallback_damage) \
        and int_prop(props, "dice") > 0 and int_prop(props, "sides") > 0
    matched = [name for name, hit in
               (("HEALING", healing), ("TELEPORT", teleport), ("DAMAGE", damage)) if hit]
    if healing:
        kind = "HEALING"
    elif teleport:
        kind = "TELEPORT"
    elif damage:
        kind = "DAMAGE"
    else:
        kind = "NONE"
    return kind, matched


def migrate_file(path, rel_label):
    lines = path.read_text(encoding="utf-8").split("\n")
    if lines and lines[-1] == "":
        lines.pop()
    exts = parse_ext_resources(lines)
    blocks = parse_sub_resources(lines)
    fallback = has_damage_type(lines, exts)

    effect_blocks = []
    for block_id, start, end in blocks:
        props = block_props(lines, start, end)
        script_ref = EXT_REF_RE.search(props.get("script", ""))
        if not script_ref:
            continue
        script_id = script_ref.group("id")
        if script_id not in exts or exts[script_id][0] not in EFFECT_SCRIPT_PATHS:
            continue
        effect_blocks.append((block_id, start, end, props))

    changed = OLD_SCRIPT_PATH in "\n".join(lines)
    summaries = []
    skip = set()
    replacements = {}
    for block_id, start, end, props in effect_blocks:
        kind, matched = derive_kind(props, fallback)
        if len(matched) > 1:
            print("%s: WARNING effect %s matched multiple kinds %s, using %s"
                  % (rel_label, block_id, matched, kind))
        summaries.append("%s=%s" % (block_id, kind))
        if "kind" in props and "healing_effect" not in props:
            continue
        changed = True
        new_lines = []
        for line in lines[start:end]:
            if line.startswith("healing_effect = "):
                continue
            new_lines.append(line)
            if line.startswith("script = ") and kind != "NONE":
                new_lines.append("kind = %d" % KIND_VALUES[kind])
        replacements[start] = (end, new_lines)

    if not effect_blocks:
        print("%s: no effects found" % rel_label)
        return None
    if not changed:
        print("%s: already migrated, skipping" % rel_label)
        return None

    out = []
    for index, line in enumerate(lines):
        if index in replacements:
            end, new_lines = replacements[index]
            out.extend(new_lines)
            skip.update(range(index + 1, end))
            continue
        if index in skip:
            continue
        out.append(line.replace(OLD_SCRIPT_PATH, NEW_SCRIPT_PATH))

    for old_name in ("healing_effect",):
        if any(line.startswith(old_name + " = ") for line in out):
            # Only effect blocks carried it; other blocks keep theirs.
            remaining = [line for line in out if line.startswith(old_name + " = ")]
            print("%s: note: %d %s line(s) outside effect blocks kept"
                  % (rel_label, len(remaining), old_name))

    print("%s: %s" % (rel_label, ", ".join(summaries)))
    return "\n".join(out) + "\n"


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--root", default=None,
                        help="Repository root (default: parent of tools/)")
    args = parser.parse_args()

    root = Path(args.root) if args.root else Path(__file__).resolve().parent.parent
    files = sorted((root / "resources/items/wands").glob("*.tres")) \
        + sorted((root / "resources/spells").glob("*.tres"))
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
