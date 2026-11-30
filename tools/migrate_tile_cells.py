#!/usr/bin/env python3
"""Rewrites the painted cells of one TileMapLayer inside a .tscn file.

Godot stores TileMapLayer cells as a base64 PackedByteArray: a 2-byte format
header followed by 12 bytes per cell (six little-endian int16 values: x, y,
source_id, atlas_x, atlas_y, alternative_tile). Scene-collection tiles keep
the scene id in the alternative_tile field, which is why the old data reads
as (source 0, atlas 0,0, alternative N).

Usage:
  migrate_tile_cells.py SCENE LAYER_NAME --map OLD_ALT=SRC:AX:AY [...] [--dry-run]

Example (walls: old scene id 1 becomes atlas tile 0,0 of source 0):
  migrate_tile_cells.py scenes/levels/level_01.tscn Walls --map 1=0:0:0

Cells whose old alternative id has no mapping abort the run, so nothing is
silently dropped. The layer's tile_set line is NOT changed; point it at the
new TileSet yourself (or with a separate edit) in the same commit.
"""
import argparse
import base64
import re
import struct
import sys


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("scene")
    parser.add_argument("layer")
    parser.add_argument("--map", nargs="+", required=True,
                        help="OLD_ALT=SOURCE:ATLAS_X:ATLAS_Y")
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()

    mapping = {}
    for item in args.map:
        old, new = item.split("=")
        source, ax, ay = (int(v) for v in new.split(":"))
        mapping[int(old)] = (source, ax, ay)

    with open(args.scene, encoding="utf-8") as handle:
        text = handle.read()

    node = re.search(
        r'\[node name="%s" type="TileMapLayer"[^\n]*\n' % re.escape(args.layer),
        text)
    if not node:
        print("Layer not found: %s" % args.layer, file=sys.stderr)
        return 1
    data = re.compile(r'tile_map_data = PackedByteArray\("([^"]+)"\)')
    found = data.search(text, node.end())
    next_node = text.find("\n[node ", node.end())
    if not found or (next_node != -1 and found.start() > next_node):
        print("Layer %s has no painted cells." % args.layer)
        return 0

    raw = base64.b64decode(found.group(1))
    header, body = raw[:2], raw[2:]
    if len(body) % 12 != 0:
        print("Unexpected data length.", file=sys.stderr)
        return 1
    out = bytearray(header)
    counts = {}
    for offset in range(0, len(body), 12):
        x, y, source, ax, ay, alt = struct.unpack_from("<6h", body, offset)
        if alt not in mapping:
            print("No mapping for alternative id %d at cell (%d, %d)."
                  % (alt, x, y), file=sys.stderr)
            return 1
        new_source, new_ax, new_ay = mapping[alt]
        counts[alt] = counts.get(alt, 0) + 1
        out += struct.pack("<6h", x, y, new_source, new_ax, new_ay, 0)

    print("%s/%s: %d cells; per old alt id: %s"
          % (args.scene, args.layer, len(body) // 12, counts))
    if args.dry_run:
        return 0
    encoded = base64.b64encode(bytes(out)).decode("ascii")
    new_text = (text[:found.start()]
                + 'tile_map_data = PackedByteArray("%s")' % encoded
                + text[found.end():])
    with open(args.scene, "w", encoding="utf-8", newline="") as handle:
        handle.write(new_text)
    return 0


if __name__ == "__main__":
    sys.exit(main())
