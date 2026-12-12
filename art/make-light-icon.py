"""Makes Struo-light.ico from Struo.ico: the same drawing at every size, in the colours for a light Windows.

Use: python art/make-light-icon.py <dark.ico> <light.ico>
"""
import struct
import sys

TILE, CHIP = (0x17, 0x1C, 0x27), (0xE8, 0xA3, 0x3D)             # the dark icon's colours
NEW_TILE, NEW_CHIP, EDGE = (255, 255, 255), (0xB3, 0x6F, 0x0B), (0xB9, 0xBE, 0xC7)

data = bytearray(open(sys.argv[1], "rb").read())
axis = [c - t for c, t in zip(CHIP, TILE)]
for n in range(struct.unpack_from("<H", data, 4)[0]):
    at = struct.unpack_from("<I", data, 6 + 16 * n + 12)[0]
    header, w = struct.unpack_from("<Ii", data, at)
    assert struct.unpack_from("<H", data, at + 14)[0] == 32, "only 32-bit pictures"
    px = at + header
    alpha = [data[px + 4 * i + 3] for i in range(w * w)]
    clear = lambda x, y: not (0 <= x < w and 0 <= y < w) or alpha[y * w + x] < 128
    for y in range(w):
        for x in range(w):
            i = px + 4 * (y * w + x)
            b, g, r, a = data[i:i + 4]
            if a == 0:
                continue
            t = sum((v - t0) * d for v, t0, d in zip((r, g, b), TILE, axis)) / sum(d * d for d in axis)
            t = max(0.0, min(1.0, t))
            edge = any(clear(x + dx, y + dy) for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)))
            new = EDGE if edge else [round(p + (q - p) * t) for p, q in zip(NEW_TILE, NEW_CHIP)]
            data[i:i + 3] = bytes(reversed(new))
open(sys.argv[2], "wb").write(data)
