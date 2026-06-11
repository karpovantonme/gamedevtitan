#!/usr/bin/env python3
"""Offline cell analyzer for the room rebuild etalon-diff loop.

Splits the room island of both images into a grid and prints the worst
cells with mean colors on each side — turns "the diff image looks off
somewhere upper-left" into "cell (2,1): game #645a46 vs etalon #8a7a52".

Usage:
    python3 tools/room_diff_cells.py <game.png> <etalon.png> [cols rows]

Island detection and masks mirror tests/test_room_diff.gd.
"""

import sys
from PIL import Image

MASKS = [(0.0, 0.0, 1.0, 0.07), (0.85, 0.0, 0.15, 0.10), (0.70, 0.95, 0.30, 0.05)]
BG_EPS = 0.055 * (3 ** 0.5) * 255


def masked(w, h, x, y, is_etalon):
    if not is_etalon:
        return False
    u, v = x / w, y / h
    return any(mx <= u <= mx + mw and my <= v <= my + mh for mx, my, mw, mh in MASKS)


def island_bbox(img, is_etalon):
    w, h = img.size
    px = img.load()
    bg = px[8, h // 2]
    min_x, min_y, max_x, max_y = w, h, -1, -1
    for y in range(0, h, 4):
        for x in range(0, w, 4):
            if masked(w, h, x, y, is_etalon):
                continue
            p = px[x, y]
            if sum((p[i] - bg[i]) ** 2 for i in range(3)) ** 0.5 > BG_EPS:
                min_x, min_y = min(min_x, x), min(min_y, y)
                max_x, max_y = max(max_x, x), max(max_y, y)
    return (min_x, min_y, max_x - min_x + 1, max_y - min_y + 1)


def cell_stats(img, bbox, is_etalon, u0, v0, u1, v1):
    w, h = img.size
    px = img.load()
    bx, by, bw, bh = bbox
    total = [0, 0, 0]
    n = 0
    for iy in range(int(v0 * bh), int(v1 * bh), 2):
        for ix in range(int(u0 * bw), int(u1 * bw), 2):
            x, y = bx + ix, by + iy
            if x >= w or y >= h or masked(w, h, x, y, is_etalon):
                continue
            p = px[x, y]
            for i in range(3):
                total[i] += p[i]
            n += 1
    if n == 0:
        return None
    return tuple(t / n for t in total)


def main():
    game = Image.open(sys.argv[1]).convert("RGB")
    etalon = Image.open(sys.argv[2]).convert("RGB")
    cols = int(sys.argv[3]) if len(sys.argv) > 3 else 8
    rows = int(sys.argv[4]) if len(sys.argv) > 4 else 6
    gb = island_bbox(game, False)
    eb = island_bbox(etalon, True)
    print(f"island game={gb} etalon={eb}")
    cells = []
    for cy in range(rows):
        for cx in range(cols):
            u0, u1 = cx / cols, (cx + 1) / cols
            v0, v1 = cy / rows, (cy + 1) / rows
            mg = cell_stats(game, gb, False, u0, v0, u1, v1)
            me = cell_stats(etalon, eb, True, u0, v0, u1, v1)
            if mg is None or me is None:
                continue
            dist = sum((mg[i] - me[i]) ** 2 for i in range(3)) ** 0.5 / (255 * 3 ** 0.5)
            cells.append((dist, cx, cy, mg, me))
    cells.sort(reverse=True)
    print("worst cells (cx, cy: game vs etalon, mean-color distance):")
    for dist, cx, cy, mg, me in cells[:12]:
        fmt = lambda c: "#%02x%02x%02x" % tuple(int(v) for v in c)
        print(f"  ({cx},{cy}) d={dist:.3f}  game {fmt(mg)}  vs  etalon {fmt(me)}")


if __name__ == "__main__":
    main()
