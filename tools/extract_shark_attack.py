"""Crop the Shark Attack pieces from assets/source/sharks.png.

The sheet is already transparent. This script copies pixels. It does not
resize, recolor, or redraw. Each saved PNG is trimmed to the painted bounds.

Requires Pillow: py -3 tools/extract_shark_attack.py
"""

from __future__ import annotations

import os

from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "assets", "source", "sharks.png")
OUT = os.path.join(ROOT, "assets", "shark_attack")

# Inclusive painted bounds measured from the connected components on the sheet.
PIECES = {
    "shark_purple.png": (20, 5, 713, 404),
    "shark_blue.png": (729, 5, 1425, 404),
    "shark_orange.png": (1442, 5, 2152, 406),
    "warning.png": (14, 408, 374, 707),
}


def _trim(image: Image.Image) -> Image.Image:
    px = image.load()
    width, height = image.size
    min_x, min_y, max_x, max_y = width, height, -1, -1
    for y in range(height):
        for x in range(width):
            if px[x, y][3] > 8:
                if x < min_x:
                    min_x = x
                if y < min_y:
                    min_y = y
                if x > max_x:
                    max_x = x
                if y > max_y:
                    max_y = y
    if max_x < min_x:
        return image
    return image.crop((min_x, min_y, max_x + 1, max_y + 1))


def _solid_box(image: Image.Image, threshold: int = 160) -> tuple[int, int, int, int]:
    px = image.load()
    width, height = image.size
    min_x, min_y, max_x, max_y = width, height, -1, -1
    for y in range(height):
        for x in range(width):
            if px[x, y][3] >= threshold:
                if x < min_x:
                    min_x = x
                if y < min_y:
                    min_y = y
                if x > max_x:
                    max_x = x
                if y > max_y:
                    max_y = y
    return min_x, min_y, max_x, max_y


def main() -> None:
    sheet = Image.open(SRC).convert("RGBA")
    os.makedirs(OUT, exist_ok=True)
    print("sheet", sheet.size, sheet.mode)
    for name, box in PIECES.items():
        piece = _trim(sheet.crop(box))
        path = os.path.join(OUT, name)
        piece.save(path)
        solid = _solid_box(piece)
        print(name, piece.size, "solid", solid)


if __name__ == "__main__":
    main()
