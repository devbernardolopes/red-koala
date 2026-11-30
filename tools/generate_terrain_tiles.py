from PIL import Image


SIZE = 64
IMAGE = Image.new("RGB", (SIZE * 5, SIZE))
from PIL import ImageDraw


WALL = (95, 158, 160)
DUNGEON_FLOOR = (46, 49, 82)
GRASS = (46, 225, 82)
GRASS_ACCENT = (45, 209, 29)
LAVA = (240, 60, 52)

TILES = (
    (WALL, None),
    (DUNGEON_FLOOR, None),
    (GRASS, "grass"),
    (LAVA, None),
    ((120, 100, 82), None),
)

draw = ImageDraw.Draw(IMAGE)
for index, (color, variant) in enumerate(TILES):
    left = index * SIZE
    draw.rectangle((left, 0, left + SIZE - 1, SIZE - 1), fill=color)
    if variant == "grass":
        draw.polygon([
            (left + 8, 48),
            (left + 16, 40),
            (left + 24, 48),
            (left + 16, 48),
        ], fill=GRASS_ACCENT)
        draw.polygon([
            (left + 40, 24),
            (left + 40, 40),
            (left + 48, 40),
        ], fill=GRASS_ACCENT)

IMAGE.save("assets/tiles/terrain_64.png")
