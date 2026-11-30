from PIL import Image


SIZE = 64
IMAGE = Image.new("RGB", (SIZE * 4, SIZE))
COLORS = (
    (95, 158, 160),
    (112, 112, 112),
    (82, 122, 62),
    (196, 82, 48),
)

for index, color in enumerate(COLORS):
    for y in range(SIZE):
        for x in range(index * SIZE, (index + 1) * SIZE):
            IMAGE.putpixel((x, y), color)

IMAGE.save("assets/tiles/terrain_64.png")
