#!/usr/bin/env python3
"""Best-effort digitization of the Origin A map from the rules PDF.

The PDF embeds a 2048x1372 map. A square grid of 32.2 px with origin
(42.0125, 42.0125) matches the printed cell lines (61 x 40). Each cell is
classified by majority color. Tree icons, cart paths, and tee markers take
priority. Mixed cells use the most prominent surface.

The rendered map shows two tee colors, bright magenta and dark purple, rather
than a clearly pink marker. Hole export treats bright magenta as pink and dark
purple as purple. See the README assumptions.
"""

from __future__ import annotations

import json
from collections import Counter, deque
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]
MAP_PATH = ROOT / "data" / "source" / "origin_a_map.png"
OUT_JSON = ROOT / "data" / "holes" / "origin_a_hole_1.json"
OUT_PREVIEW = ROOT / "data" / "holes" / "origin_a_hole_1_preview.png"

CELL = 32.2
ORIGIN_X = 42.0125
ORIGIN_Y = 42.0125
COLS = 61
ROWS = 40

PREVIEW = {
    "F": (70, 160, 70),
    "R": (170, 200, 140),
    "T": (20, 70, 30),
    "S": (210, 170, 60),
    "W": (50, 120, 200),
    "K": (120, 120, 120),
    "G": (20, 100, 40),
    "P": (240, 120, 180),
    "U": (150, 40, 210),
    "B": (15, 15, 15),
}


def classify_pixel(rgb):
    r, g, b = rgb
    if r < 28 and g < 28 and b < 28:
        return "B"
    if b > 180 and g < 80 and r > 100 and b > g + 80:
        return "TEE"
    if b > r + 25 and b > g + 10 and b > 110:
        return "W"
    if r > 150 and g > 90 and b < 90 and r > b + 60:
        return "S"
    if abs(r - g) < 18 and abs(g - b) < 18 and 70 < r < 170:
        return "K"
    if g > r + 15 and g > b + 20 and g < 150 and r < 90:
        return "G"
    if g > r + 10 and g > b + 15 and r < 160:
        return "F"
    return "R"


def cell_bounds(col, row):
    x0 = int(round(ORIGIN_X + col * CELL))
    y0 = int(round(ORIGIN_Y + row * CELL))
    x1 = int(round(ORIGIN_X + (col + 1) * CELL))
    y1 = int(round(ORIGIN_Y + (row + 1) * CELL))
    return x0, y0, x1, y1


def find_tees(image: Image.Image):
    pixels = image.load()
    width, height = image.size
    mask = [[False] * width for _ in range(height)]
    for y in range(height):
        for x in range(width):
            r, g, b = pixels[x, y]
            if b > 180 and g < 80 and r > 100 and b > g + 80:
                mask[y][x] = True
    visited = [[False] * width for _ in range(height)]
    tees = []
    for y in range(height):
        for x in range(width):
            if not mask[y][x] or visited[y][x]:
                continue
            queue = deque([(x, y)])
            visited[y][x] = True
            pts = []
            while queue:
                cx, cy = queue.popleft()
                pts.append((cx, cy))
                for ny in (cy - 1, cy, cy + 1):
                    for nx in (cx - 1, cx, cx + 1):
                        if 0 <= nx < width and 0 <= ny < height and mask[ny][nx] and not visited[ny][nx]:
                            visited[ny][nx] = True
                            queue.append((nx, ny))
            if len(pts) < 200:
                continue
            cx = sum(p[0] for p in pts) / len(pts)
            cy = sum(p[1] for p in pts) / len(pts)
            colors = Counter(pixels[px, py] for px, py in pts[::3])
            color = colors.most_common(1)[0][0]
            col = int((cx - ORIGIN_X) / CELL)
            row = int((cy - ORIGIN_Y) / CELL)
            # Bright magenta is exported as pink; dark purple stays purple.
            kind = "P" if color[0] >= 220 else "U"
            tees.append({"cell": (col, row), "kind": kind, "color": color, "pixels": len(pts)})
    return tees


def classify_cell(image: Image.Image, col, row):
    pixels = image.load()
    width, height = image.size
    x0, y0, x1, y1 = cell_bounds(col, row)
    ix0, iy0 = x0 + 3, y0 + 3
    ix1, iy1 = max(ix0 + 1, x1 - 3), max(iy0 + 1, y1 - 3)
    counts = Counter()
    tree_pixels = 0
    dark_green = 0
    total = 0
    for y in range(max(0, iy0), min(height, iy1)):
        for x in range(max(0, ix0), min(width, ix1)):
            rgb = pixels[x, y]
            kind = classify_pixel(rgb)
            counts[kind] += 1
            total += 1
            r, g, b = rgb
            if r < 45 and g < 50 and b < 45:
                tree_pixels += 1
            if g > r + 15 and g > b + 20 and r < 90 and g < 150:
                dark_green += 1
    if total == 0:
        return "B"
    if counts["B"] >= total * 0.55:
        return "B"
    # Tee markers are stamped later from connected components. Do not classify
    # a cell as a tee from stray purple pixels.
    # Hole-number discs sit on greens. If dark green is the land surface, keep green.
    if dark_green >= total * 0.28 and counts["G"] + dark_green >= counts["F"] and counts["G"] + dark_green >= counts["R"]:
        return "G"
    if counts["K"] >= total * 0.28:
        return "K"
    # Tree icons are black silhouettes. Ignore them on cells already dominated by water/sand/green.
    land = counts["R"] + counts["F"] + counts["G"]
    if tree_pixels >= 16 and land >= total * 0.35 and counts["W"] < total * 0.25 and counts["S"] < total * 0.35:
        return "T"
    ranked = []
    for kind, count in counts.items():
        if kind in ("B", "TEE"):
            continue
        ranked.append((count, kind))
    if not ranked:
        return "B" if counts["B"] else "R"
    ranked.sort(reverse=True)
    return ranked[0][1]


def main() -> None:
    image = Image.open(MAP_PATH).convert("RGB")
    tees = find_tees(image)
    if len(tees) != 12:
        raise SystemExit(f"Expected 12 tee markers, found {len(tees)}: {tees}")

    grid = [[classify_cell(image, col, row) for col in range(COLS)] for row in range(ROWS)]
    for tee in tees:
        col, row = tee["cell"]
        grid[row][col] = tee["kind"]

    # Hole-number discs can punch a black cell into a green. Restore those.
    for row in range(ROWS):
        for col in range(COLS):
            if grid[row][col] not in ("B", "T"):
                continue
            neighbors = []
            for dc in (-1, 0, 1):
                for dr in (-1, 0, 1):
                    if dc == 0 and dr == 0:
                        continue
                    nc, nr = col + dc, row + dr
                    if 0 <= nc < COLS and 0 <= nr < ROWS:
                        neighbors.append(grid[nr][nc])
            if neighbors and neighbors.count("G") >= 4:
                grid[row][col] = "G"

    # The printed map border is black. Keep true edge cells that are mostly frame as boundary.
    for col in range(COLS):
        if grid[0][col] == "T" and col in (0, COLS - 1):
            grid[0][col] = "B"
        if grid[ROWS - 1][col] == "T" and col in (0, COLS - 1):
            grid[ROWS - 1][col] = "B"

    hole1_tees = [tee for tee in tees if tee["cell"][1] >= 33]
    pink = [tee["cell"] for tee in hole1_tees if tee["kind"] == "P"]
    purple = [tee["cell"] for tee in hole1_tees if tee["kind"] == "U"]
    if len(pink) != 1 or len(purple) != 1:
        raise SystemExit(f"Hole 1 tees not unique: pink={pink} purple={purple} all={hole1_tees}")

    green_cells = [
        (col, row)
        for row in range(ROWS)
        for col in range(COLS)
        if grid[row][col] == "G" and col <= 16 and row >= 30
    ]
    if len(green_cells) < 6:
        raise SystemExit(f"Hole 1 green too small: {green_cells}")

    rows = ["".join(line) for line in grid]
    payload = {
        "id": "origin_a_hole_1",
        "name": "Origin A Hole 1",
        "course": "Origins",
        "map": "Origin A",
        "hole": 1,
        "par": 5,
        "width": COLS,
        "height": ROWS,
        "cell_yards": 10,
        "coordinates": "x east, y south, origin at the north-west cell",
        "legend": {
            "F": "fairway",
            "R": "rough",
            "T": "tree",
            "S": "sand",
            "W": "water",
            "K": "rock",
            "G": "green",
            "P": "pink tee",
            "U": "purple tee",
            "B": "boundary",
        },
        "rows": rows,
        "tees": {"pink": [list(pink[0])], "purple": [list(purple[0])]},
        "green_cells": [list(cell) for cell in green_cells],
        "all_tees": [
            {"cell": list(tee["cell"]), "kind": tee["kind"], "color": list(tee["color"])}
            for tee in tees
        ],
        "digitization": {
            "method": "majority-color classification of the rules PDF Origin A map",
            "grid_px": CELL,
            "origin_px": [ORIGIN_X, ORIGIN_Y],
            "quality": "best-effort; mixed cells follow the most prominent surface, and small features can be off by a cell",
            "tee_colors": "PDF markers are bright magenta and dark purple; bright magenta is exported as pink",
        },
    }
    OUT_JSON.write_text(json.dumps(payload, indent=2) + "\n", encoding="utf-8")

    preview = Image.new("RGB", (COLS * 10, ROWS * 10))
    draw = ImageDraw.Draw(preview)
    for r, line in enumerate(grid):
        for c, kind in enumerate(line):
            draw.rectangle((c * 10, r * 10, c * 10 + 9, r * 10 + 9), fill=PREVIEW[kind])
    preview.save(OUT_PREVIEW)
    print(f"Wrote {OUT_JSON}")
    print("tees", payload["tees"])
    print("green", len(green_cells), green_cells)
    print("counts", Counter(ch for line in rows for ch in line))


if __name__ == "__main__":
    main()
