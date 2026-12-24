"""Derives the damaged-tree placeholder sheet from assets/tiles/trees.png.

The original sheet is one row of nine 64x64 tree variants. The derived
sheet (assets/tiles/trees_damaged.png) keeps that row and adds six more
rows, in this order:

    row 0: original trees (copied verbatim)
    row 1: chopped 1 (damage stage 1, generic)
    row 2: chopped 2 (damage stage 2, generic)
    row 3: scorched 1 (damage stage 1, fire kind)
    row 4: scorched 2 (damage stage 2, fire kind)
    row 5: stump (destroyed by a non-fire kind)
    row 6: charred stump (destroyed by fire)

Columns stay aligned with the original variants, so a tree's variant
column carries across every row. The art is placeholder derivation
(cropping and darkening the originals); the layout is the contract.
"""

from PIL import Image

SIZE = 64
COLUMNS = 9
SOURCE = "assets/tiles/trees.png"
DESTINATION = "assets/tiles/trees_damaged.png"

# Rows of the derived sheet, top to bottom (see module docstring).
ROW_ORIGINAL = 0
ROW_CHOPPED_1 = 1
ROW_CHOPPED_2 = 2
ROW_SCORCHED_1 = 3
ROW_SCORCHED_2 = 4
ROW_STUMP = 5
ROW_CHARRED_STUMP = 6
ROW_COUNT = 7


def chop(tile, keep_from_y):
    """Returns the tile with everything above keep_from_y cleared."""
    result = tile.copy()
    pixels = result.load()
    for y in range(keep_from_y):
        for x in range(SIZE):
            pixels[x, y] = (0, 0, 0, 0)
    return result


def darken(tile, factor, keep_from_y=0):
    """Returns the tile darkened per channel, optionally cropped on top."""
    result = chop(tile, keep_from_y) if keep_from_y else tile.copy()
    pixels = result.load()
    for y in range(SIZE):
        for x in range(SIZE):
            red, green, blue, alpha = pixels[x, y]
            if alpha:
                # Scorched wood shifts brown-black: red keeps most,
                # green less, blue least.
                pixels[x, y] = (
                    int(red * factor),
                    int(green * factor * 0.8),
                    int(blue * factor * 0.6),
                    alpha,
                )
    return result


def derive(tile):
    """Maps one original variant tile to its seven sheet rows."""
    return [
        tile.copy(),
        chop(tile, 18),
        chop(tile, 34),
        darken(tile, 0.45),
        darken(tile, 0.3, keep_from_y=10),
        chop(tile, 46),
        darken(tile, 0.25, keep_from_y=46),
    ]


def main():
    source = Image.open(SOURCE).convert("RGBA")
    assert source.size == (SIZE * COLUMNS, SIZE), source.size
    sheet = Image.new("RGBA", (SIZE * COLUMNS, SIZE * ROW_COUNT))
    for column in range(COLUMNS):
        tile = source.crop(
            (column * SIZE, 0, (column + 1) * SIZE, SIZE))
        for row, derived in enumerate(derive(tile)):
            sheet.paste(derived, (column * SIZE, row * SIZE))
    sheet.save(DESTINATION)
    print("wrote %s (%dx%d)" % (DESTINATION, sheet.width, sheet.height))


if __name__ == "__main__":
    main()
