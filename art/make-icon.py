"""Draws Struo.ico, the dark icon: Sincere's tile and amber, with a stepped tower of blocks ("I build, I arrange").

Use: python art/make-icon.py <dark.ico>, then python art/make-light-icon.py <dark.ico> <light.ico>
"""
import struct
import sys

TILE, CHIP = (0x17, 0x1C, 0x27), (0xE8, 0xA3, 0x3D)  # Sincere's colours, which make-light-icon.py maps
SIZES = (16, 24, 32, 48, 64, 256)
RADIUS = 10  # the tile's corners, in 64ths
BLOCKS = ((10, 44, 54, 52), (17, 32, 47, 40), (24, 20, 40, 28), (29, 10, 35, 16))  # left, top, right, bottom in 64ths
SUB = 8


def tile_cover(s, x, y):
    r, n = RADIUS * s / 64, 0
    for j in range(SUB):
        for i in range(SUB):
            px, py = x + (i + 0.5) / SUB, y + (j + 0.5) / SUB
            cx, cy = min(max(px, r), s - r), min(max(py, r), s - r)
            n += (px - cx) ** 2 + (py - cy) ** 2 <= r * r
    return n / SUB / SUB


def picture(s):
    # Block edges land on whole pixels, so the steps stay sharp at 16 and 24.
    blocks = [tuple(round(v * s / 64) for v in b) for b in BLOCKS]
    rows = []
    for y in range(s):
        row = []
        for x in range(s):
            a = tile_cover(s, x, y)
            colour = CHIP if any(l <= x < r and t <= y < b for l, t, r, b in blocks) else TILE
            row.append((*colour, round(255 * a)))
        rows.append(row)
    return rows


def entry(s):
    head = struct.pack("<IiiHHIIiiII", 40, s, 2 * s, 1, 32, 0, 0, 0, 0, 0, 0)
    pixels = b"".join(bytes((b, g, r, a)) for row in reversed(picture(s)) for r, g, b, a in row)
    mask = bytes(((s + 31) // 32 * 4) * s)
    return head + pixels + mask


images = [entry(s) for s in SIZES]
out = struct.pack("<HHH", 0, 1, len(SIZES))
at = 6 + 16 * len(SIZES)
for s, data in zip(SIZES, images):
    out += struct.pack("<BBBBHHII", s % 256, s % 256, 0, 0, 1, 32, len(data), at)
    at += len(data)
open(sys.argv[1], "wb").write(out + b"".join(images))
