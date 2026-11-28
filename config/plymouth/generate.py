#!/usr/bin/env python3
"""Generate the Galaga Plymouth theme assets.

The wordmark is a 5x7 dot-matrix font, drawn dot by dot so the Plymouth
script can light it row by row, top to bottom: word-N.png holds the top
N rows lit (word-7.png is the full word). The loader dots are clusters
of small dots forming one round dot, in white / red / grey / off.

Run:  python3 generate.py            (writes into ./galaga/)
No dependencies beyond Pillow.
"""

from PIL import Image, ImageDraw
import os

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "galaga")

WHITE = (255, 255, 255, 255)
RED = (215, 25, 33, 255)        # Nothing red #D71921
GREY = (90, 90, 90, 255)
OFF = (28, 28, 28, 255)

FONT = {
    "G": [
        ".XXX.",
        "X...X",
        "X....",
        "X.XXX",
        "X...X",
        "X...X",
        ".XXX.",
    ],
    "A": [
        ".XXX.",
        "X...X",
        "X...X",
        "XXXXX",
        "X...X",
        "X...X",
        "X...X",
    ],
    "L": [
        "X....",
        "X....",
        "X....",
        "X....",
        "X....",
        "X....",
        "XXXXX",
    ],
}
WORD = "GALAGA"
ROWS = 7
COLS = len(WORD) * 5 + (len(WORD) - 1)  # 5 per letter + 1 gap column

CELL = 30           # px per dot cell in the wordmark
RADIUS = 11         # px, wordmark dot radius


def word_grid():
    """The full word as a ROWS x COLS boolean grid."""
    grid = [[False] * COLS for _ in range(ROWS)]
    for i, ch in enumerate(WORD):
        glyph = FONT[ch]
        x0 = i * 6
        for y in range(ROWS):
            for x in range(5):
                if glyph[y][x] == "X":
                    grid[y][x0 + x] = True
    return grid


def draw_word(rows_lit, path):
    grid = word_grid()
    img = Image.new("RGBA", (COLS * CELL, ROWS * CELL), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    for y in range(rows_lit):
        for x in range(COLS):
            if grid[y][x]:
                cx, cy = x * CELL + CELL // 2, y * CELL + CELL // 2
                d.ellipse([cx - RADIUS, cy - RADIUS, cx + RADIUS, cy + RADIUS],
                          fill=WHITE)
    img.save(path)


# One loader dot: a 7x7 cluster of small dots in a circle.
CLUSTER = [
    "..XXX..",
    ".XXXXX.",
    "XXXXXXX",
    "XXXXXXX",
    "XXXXXXX",
    ".XXXXX.",
    "..XXX..",
]
DCELL = 12
DRADIUS = 4


def draw_dot(colour, path):
    img = Image.new("RGBA", (7 * DCELL, 7 * DCELL), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    for y in range(7):
        for x in range(7):
            if CLUSTER[y][x] == "X":
                cx, cy = x * DCELL + DCELL // 2, y * DCELL + DCELL // 2
                d.ellipse([cx - DRADIUS, cy - DRADIUS, cx + DRADIUS, cy + DRADIUS],
                          fill=colour)
    img.save(path)


def main():
    os.makedirs(OUT, exist_ok=True)
    for n in range(1, ROWS + 1):
        draw_word(n, os.path.join(OUT, "word-%d.png" % n))
    draw_dot(WHITE, os.path.join(OUT, "dot-white.png"))
    draw_dot(RED, os.path.join(OUT, "dot-red.png"))
    draw_dot(GREY, os.path.join(OUT, "dot-grey.png"))
    draw_dot(OFF, os.path.join(OUT, "dot-off.png"))
    print("wrote", sorted(os.listdir(OUT)))


if __name__ == "__main__":
    main()
