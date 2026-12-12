#!/usr/bin/env python3
"""Migrates ability data from AbilityScoreData arrays to AbilityScores.

The old model stored every layer (race caps, entity bases, per-instance
modifiers) as an Array[AbilityScoreData]. The new model stores each layer as
one AbilityScores resource with six plain int fields:

  - RaceData.base_abilities_cap (and demon.race's legacy pre-rename
    `base_abilities` property) -> RaceData.ability_caps
  - EntityData.abilities        -> EntityData.base_abilities
  - Entity.abilities_modifier   -> Entity.ability_adjust (level_01.tscn)

Mapping rules:
  - An AbilityScoreData entry without an explicit score meant the old
    script default, 20.
  - A race with no entries gets 30 for all six; a race missing one ability
    also gets 30 for that ability. Duplicate entries: the last one wins.
  - An entity with no entries gets 10 for all six, clamped into
    [1, race cap] (30 when the race cap is <= 0).
  - Fields worth 0 are omitted from the written sub-resource, matching how
    Godot serialises values equal to the script default.
  - human.tres is the exception documented at ENTITY_OVERRIDES below.

Uids, ids and every unrelated line are preserved byte-for-byte; blocks and
ext_resources that become unused because of this migration are removed.
Running the script again is a no-op: already-migrated files are skipped.

Usage:
  migrate_ability_scores.py [--dry-run] [--root PATH]

Requires resources/ability_scores.gd.uid to exist (run
`godot --headless --import` once after creating ability_scores.gd).
"""
import argparse
import re
import sys
from pathlib import Path

OLD_SCRIPT_PATH = "res://resources/ability_score_data.gd"
NEW_SCRIPT_PATH = "res://resources/ability_scores.gd"
OLD_DEFAULT_SCORE = 20
ENTITY_DEFAULT_SCORE = 10
RACE_DEFAULT_SCORE = 30
HARD_MAX = 30

FIELD_BY_CODE = {
    "STR": "strength",
    "DEX": "dexterity",
    "CON": "constitution",
    "INT": "intelligence",
    "WIS": "wisdom",
    "CHA": "charisma",
}
FIELD_ORDER = [FIELD_BY_CODE[code] for code in ("STR", "DEX", "CON", "INT", "WIS", "CHA")]
CODES = list(FIELD_BY_CODE)

# human.tres was polluted by the old accumulation bug: the player adjust
# vector (0, -1, +3, 0, +2, -4) was added into its base scores every time
# the resource was saved from the editor (see git history: 3c7d912 still
# holds the last clean authored set, each later commit adds the vector).
# Migrating the on-disk numbers mechanically would bake the accumulated
# values in and double-count the adjust. Restore the authored set instead.
ENTITY_OVERRIDES = {
    "resources/entities/humans/human.tres": {
        "STR": 10, "DEX": 8, "CON": 16, "INT": 10, "WIS": 14, "CHA": 2,
    },
}

EXT_RE = re.compile(
    r'^\[ext_resource type="(?P<type>[^"]+)"'
    r'(?: uid="(?P<uid>[^"]+)")?'
    r' path="(?P<path>[^"]+)" id="(?P<id>[^"]+)"\]$')
SUB_HEADER_RE = re.compile(r'^\[sub_resource type="Resource" id="(?P<id>[^"]+)"\]$')
EXT_REF_RE = re.compile(r'ExtResource\("(?P<id>[^"]+)"\)')
SUB_REF_RE = re.compile(r'SubResource\("(?P<id>[^"]+)"\)')
PROP_ARRAY_RE = re.compile(
    r'^(?P<name>[A-Za-z_][A-Za-z0-9_]*) = '
    r'Array\[ExtResource\("(?P<script_id>[^"]+)"\)\]'
    r'\((?P<items>[^\]]*)\]\)$')
RESOURCE_LINE_RE = re.compile(r'^\[resource\]$')


class MigrationError(Exception):
    pass


def parse_ext_resources(lines):
    """Maps ext_resource id -> (path, line index)."""
    exts = {}
    for index, line in enumerate(lines):
        match = EXT_RE.match(line)
        if match:
            exts[match.group("id")] = (match.group("path"), index)
    return exts


def parse_sub_resources(lines):
    """Lists (id, start, end) for every sub_resource block; end is exclusive
    and includes the trailing blank separator line when present."""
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


def ability_codes_by_path(root):
    codes = {}
    abilities_dir = root / "resources" / "abilities"
    for tres in sorted(abilities_dir.glob("*.tres")):
        match = re.search(r'^code = &"(\w+)"', tres.read_text(encoding="utf-8"), re.M)
        if not match:
            raise MigrationError("No ability code found in %s" % tres)
        codes["res://" + tres.relative_to(root).as_posix()] = match.group(1)
    return codes


def find_prop_lines(lines, exts, old_names):
    """Lines assigning an AbilityScoreData array to an old property name."""
    found = []
    for index, line in enumerate(lines):
        match = PROP_ARRAY_RE.match(line)
        if not match or match.group("name") not in old_names:
            continue
        script_id = match.group("script_id")
        if script_id not in exts or exts[script_id][0] != OLD_SCRIPT_PATH:
            continue
        items = SUB_REF_RE.findall(match.group("items"))
        found.append((match.group("name"), index, items))
    return found


def collect_old_values(lines, exts, blocks, codes_by_path, rel_label, quiet=False):
    """Maps ability code -> score from the AbilityScoreData sub-resources,
    plus the block list, in file order. Last duplicate wins."""
    values = {}
    ability_blocks = []
    block_by_id = {block_id: (start, end) for block_id, start, end in blocks}
    for block_id, start, end in blocks:
        props = block_props(lines, start, end)
        script_ref = EXT_REF_RE.search(props.get("script", ""))
        if not script_ref:
            continue
        script_id = script_ref.group("id")
        if script_id not in exts or exts[script_id][0] != OLD_SCRIPT_PATH:
            continue
        ability_blocks.append((block_id, start, end))
        ability_ref = EXT_REF_RE.search(props.get("ability", ""))
        if not ability_ref:
            raise MigrationError("%s: sub-resource %s has no ability" % (rel_label, block_id))
        ability_id = ability_ref.group("id")
        if ability_id not in exts:
            raise MigrationError("%s: unknown ability ext_resource %s" % (rel_label, ability_id))
        ability_path = exts[ability_id][0]
        if ability_path not in codes_by_path:
            raise MigrationError("%s: no code known for %s" % (rel_label, ability_path))
        code = codes_by_path[ability_path]
        score = int(props["score"]) if "score" in props else OLD_DEFAULT_SCORE
        if code in values and not quiet:
            print("  note: duplicate %s entry, last value wins" % code)
        values[code] = score
    return values, ability_blocks, block_by_id


def race_caps_for(lines, exts, blocks, codes_by_path):
    """Effective caps of a race file, for clamping entity defaults."""
    values, _, _ = collect_old_values(lines, exts, blocks, codes_by_path, "race", quiet=True)
    return {code: values.get(code, RACE_DEFAULT_SCORE) for code in CODES}


def free_ext_id(used_ids):
    number = 1
    while True:
        candidate = "%d_scor%d" % (number, number)
        if candidate not in used_ids:
            return candidate
        number += 1


def build_sub_resource(sub_id, scores_ext_id, scores_uid, values_by_code):
    out = [
        '[sub_resource type="Resource" id="%s"]' % sub_id,
        'script = ExtResource("%s")' % scores_ext_id,
    ]
    for code in CODES:
        value = values_by_code.get(code, 0)
        if value != 0:
            out.append("%s = %d" % (FIELD_BY_CODE[code], value))
    out.append('metadata/_custom_type_script = "%s"' % scores_uid)
    return out


def migrate_file(path, rel_label, old_names, new_name, policy, root,
                 codes_by_path, scores_uid, race_caps_by_path):
    text = path.read_text(encoding="utf-8")
    lines = text.split("\n")
    if lines and lines[-1] == "":
        lines.pop()
    exts = parse_ext_resources(lines)
    blocks = parse_sub_resources(lines)

    new_props = [line for line in lines if line.startswith(new_name + " = ")]
    old_props = find_prop_lines(lines, exts, old_names)
    if new_props and old_props:
        raise MigrationError("%s: has both old and new ability properties" % rel_label)
    if new_props:
        print("%s: already migrated, skipping" % rel_label)
        return None

    values, ability_blocks, _ = collect_old_values(
        lines, exts, blocks, codes_by_path, rel_label)
    notes = []
    if old_props:
        referenced = old_props[0][2]
        block_ids = [block_id for block_id, _, _ in ability_blocks]
        if sorted(referenced) != sorted(block_ids):
            raise MigrationError(
                "%s: property references %s but found blocks %s"
                % (rel_label, referenced, block_ids))
        if len(old_props) > 1:
            raise MigrationError("%s: multiple old ability properties" % rel_label)
    elif ability_blocks:
        raise MigrationError("%s: ability blocks without a property line" % rel_label)

    had_entries = bool(ability_blocks)
    rel_posix = path.relative_to(root).as_posix()
    if policy == "race":
        for code in CODES:
            values.setdefault(code, RACE_DEFAULT_SCORE)
        if not had_entries:
            notes.append("no entries, defaults to %d for all six" % RACE_DEFAULT_SCORE)
    elif policy == "entity":
        if rel_posix in ENTITY_OVERRIDES:
            values = dict(ENTITY_OVERRIDES[rel_posix])
            notes.append("restored authored base scores (see ENTITY_OVERRIDES)")
            had_entries = True
        elif not had_entries:
            values = {code: ENTITY_DEFAULT_SCORE for code in CODES}
            race_path = entity_race_path(lines, exts)
            caps = race_caps_by_path.get(race_path, {})
            clamped = []
            for code in CODES:
                cap = caps.get(code, HARD_MAX)
                effective_cap = cap if cap > 0 else HARD_MAX
                clamped_value = max(1, min(values[code], effective_cap))
                if clamped_value != values[code]:
                    clamped.append("%s %d->%d" % (code, values[code], clamped_value))
                values[code] = clamped_value
            notes.append("no entries, defaults to %d for all six" % ENTITY_DEFAULT_SCORE)
            if clamped:
                notes.append("clamped to race caps: %s" % ", ".join(clamped))
    elif policy == "scene":
        for code in CODES:
            values.setdefault(code, 0)
    else:
        raise MigrationError("unknown policy %s" % policy)

    # The ext_resource that provides the AbilityScores script: reuse the old
    # script's id when the file has one, otherwise allocate a fresh id.
    old_script_ids = [ext_id for ext_id, (ext_path, _) in exts.items()
                      if ext_path == OLD_SCRIPT_PATH]
    if old_script_ids:
        scores_ext_id = old_script_ids[0]
        new_ext_line = ('[ext_resource type="Script" uid="%s" path="%s" id="%s"]'
                        % (scores_uid, NEW_SCRIPT_PATH, scores_ext_id))
    else:
        scores_ext_id = free_ext_id(set(exts))
        new_ext_line = ('[ext_resource type="Script" uid="%s" path="%s" id="%s"]'
                        % (scores_uid, NEW_SCRIPT_PATH, scores_ext_id))

    if ability_blocks:
        new_sub_id = ability_blocks[0][0]
    else:
        new_sub_id = "AbilityScores_%s" % new_name
    new_block = build_sub_resource(new_sub_id, scores_ext_id, scores_uid, values)

    removed_ext_ids = set()
    for block_id, start, end in ability_blocks:
        for ext_id in EXT_REF_RE.findall("\n".join(lines[start:end])):
            if ext_id != old_script_ids[0] if old_script_ids else True:
                removed_ext_ids.add(ext_id)

    # Rebuild: drop ability blocks (first replaced in place), swap the
    # property line, swap/add the script ext_resource, drop ext_resources
    # that only the removed blocks referenced.
    skip = set()
    block_starts = {start: (block_id, end) for block_id, start, end in ability_blocks}
    for _, start, end in ability_blocks:
        skip.update(range(start, end))
    _, first_start, first_end = ability_blocks[0] if ability_blocks else (None, None, None)

    out = []
    inserted_block = False
    resource_header_index = None
    ext_insert_index = None
    for index, line in enumerate(lines):
        if RESOURCE_LINE_RE.match(line):
            resource_header_index = len(out)
        if EXT_RE.match(line):
            ext_insert_index = len(out) + 1
        if index == first_start:
            out.extend(new_block)
            out.append("")
            inserted_block = True
            continue
        if index in skip:
            continue
        if old_script_ids and EXT_RE.match(line) \
                and parse_ext_resources([line]).get(old_script_ids[0], (None,))[0] == OLD_SCRIPT_PATH:
            out.append(new_ext_line)
            continue
        if old_props and index == old_props[0][1]:
            out.append('%s = SubResource("%s")' % (new_name, new_sub_id))
            inserted_block = True
            continue
        out.append(line)

    if not inserted_block:
        # No ability blocks existed: insert the new block before [resource],
        # separated by blank lines, then add the property after the script
        # line inside [resource]. Locate [resource] by content, since the
        # block insertion shifts every index recorded during the rebuild.
        if "[resource]" not in out:
            raise MigrationError("%s: no [resource] section to extend" % rel_label)
        res_index = out.index("[resource]")
        head = out[:res_index]
        while head and head[-1] == "":
            head.pop()
        separator = [""] if head else []
        out = head + separator + new_block + [""] + out[res_index:]
        res_index = out.index("[resource]")
        for index in range(res_index, len(out)):
            if out[index].startswith("script = "):
                out.insert(index + 1, '%s = SubResource("%s")' % (new_name, new_sub_id))
                break
        else:
            raise MigrationError("%s: no script line in [resource]" % rel_label)
    elif not old_props:
        raise MigrationError("%s: ability blocks but no property line" % rel_label)

    if not old_script_ids:
        if ext_insert_index is None:
            raise MigrationError("%s: no ext_resource block to extend" % rel_label)
        out.insert(ext_insert_index, new_ext_line)

    # Drop ext_resources that only removed blocks referenced.
    body = "\n".join(out)
    final = []
    for line in out:
        match = EXT_RE.match(line)
        if match and match.group("id") in removed_ext_ids:
            ext_id = match.group("id")
            if 'ExtResource("%s")' % ext_id not in body.split(line, 1)[0] \
                    and body.count('ExtResource("%s")' % ext_id) == 0:
                continue
        final.append(line)
    text_out = "\n".join(final) + "\n"

    if OLD_SCRIPT_PATH in text_out:
        raise MigrationError("%s: old script path still present after migration" % rel_label)
    for old_name in old_names:
        if re.search(r"^%s = " % old_name, text_out, re.M):
            raise MigrationError("%s: old property %s still present" % (rel_label, old_name))
    if policy != "scene":
        prop_line = '%s = SubResource("%s")' % (new_name, new_sub_id)
        if "[resource]" not in final or prop_line not in final \
                or final.index(prop_line) < final.index("[resource]"):
            raise MigrationError("%s: new property not inside [resource]" % rel_label)

    summary_values = ", ".join(
        "%s=%d" % (code, values[code]) for code in CODES)
    print("%s: %s = {%s}%s" % (
        rel_label, new_name, summary_values,
        ("; " + "; ".join(notes)) if notes else ""))
    return text_out


def entity_race_path(lines, exts):
    for line in lines:
        match = re.match(r'^race = ExtResource\("(?P<id>[^"]+)"\)$', line)
        if match and match.group("id") in exts:
            return exts[match.group("id")][0]
    return None


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--root", default=None,
                        help="Repository root (default: parent of tools/)")
    args = parser.parse_args()

    root = Path(args.root) if args.root else Path(__file__).resolve().parent.parent
    uid_file = root / "resources" / "ability_scores.gd.uid"
    if not uid_file.exists():
        print("Missing %s; run `godot --headless --import` first." % uid_file,
              file=sys.stderr)
        return 1
    scores_uid = uid_file.read_text(encoding="utf-8").strip()
    codes_by_path = ability_codes_by_path(root)

    race_files = sorted((root / "resources" / "races").glob("*.tres"))
    entity_files = sorted((root / "resources" / "entities").rglob("*.tres"))
    scene_file = root / "scenes" / "levels" / "level_01.tscn"

    race_caps_by_path = {}
    for race_file in race_files:
        lines = race_file.read_text(encoding="utf-8").split("\n")
        exts = parse_ext_resources(lines)
        blocks = parse_sub_resources(lines)
        key = "res://" + race_file.relative_to(root).as_posix()
        race_caps_by_path[key] = race_caps_for(lines, exts, blocks, codes_by_path)

    jobs = []
    for race_file in race_files:
        jobs.append((race_file, {"base_abilities_cap", "base_abilities"},
                     "ability_caps", "race"))
    for entity_file in entity_files:
        jobs.append((entity_file, {"abilities"}, "base_abilities", "entity"))
    jobs.append((scene_file, {"abilities_modifier"}, "ability_adjust", "scene"))

    outputs = []
    try:
        for path, old_names, new_name, policy in jobs:
            rel_label = path.relative_to(root).as_posix()
            result = migrate_file(path, rel_label, old_names, new_name, policy,
                                  root, codes_by_path, scores_uid,
                                  race_caps_by_path)
            if result is not None:
                outputs.append((path, result))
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
