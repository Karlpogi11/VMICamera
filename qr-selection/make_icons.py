#!/usr/bin/env python3
"""Generate QR-from-Selection extension icons. Pure stdlib, no dependencies."""
import os
import struct
import zlib

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "icons")

BG = (22, 24, 29)
FG = (255, 255, 255)

SS = 4  # supersample factor


def blank(size):
    return [[(0, 0, 0, 0) for _ in range(size)] for _ in range(size)]


def fill_rounded(px, size, radius, color):
    for y in range(size):
        for x in range(size):
            cx = min(x, size - 1 - x)
            cy = min(y, size - 1 - y)
            if cx < radius and cy < radius:
                dx = radius - cx
                dy = radius - cy
                if dx * dx + dy * dy > radius * radius:
                    continue
            px[y][x] = color


def fill_rect(px, x0, y0, x1, y1, color):
    if len(color) == 3:
        color = color + (255,)
    for y in range(max(0, y0), min(len(px), y1)):
        for x in range(max(0, x0), min(len(px[0]), x1)):
            px[y][x] = color


def finder(px, ox, oy, module):
    """7x7 QR finder pattern: white ring, dark gap, white core."""
    fill_rect(px, ox, oy, ox + 7 * module, oy + 7 * module, FG)
    fill_rect(px, ox + module, oy + module, ox + 6 * module, oy + 6 * module, BG)
    fill_rect(px, ox + 2 * module, oy + 2 * module, ox + 5 * module, oy + 5 * module, FG)


def downsample(px, factor):
    size = len(px) // factor
    out = blank(size)
    area = factor * factor
    for y in range(size):
        for x in range(size):
            r = g = b = a = 0
            for sy in range(factor):
                for sx in range(factor):
                    pr, pg, pb, pa = px[y * factor + sy][x * factor + sx]
                    r += pr * pa
                    g += pg * pa
                    b += pb * pa
                    a += pa
            if a == 0:
                out[y][x] = (0, 0, 0, 0)
            else:
                out[y][x] = (r // a, g // a, b // a, a // area)
    return out


def write_png(path, px):
    size = len(px)
    raw = bytearray()
    for row in px:
        raw.append(0)
        for r, g, b, a in row:
            raw += bytes((r, g, b, a))

    def chunk(tag, data):
        body = tag + data
        return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body))

    png = b"\x89PNG\r\n\x1a\n"
    png += chunk(b"IHDR", struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(bytes(raw), 9))
    png += chunk(b"IEND", b"")
    with open(path, "wb") as fh:
        fh.write(png)


def build(size):
    big = size * SS
    px = blank(big)
    fill_rounded(px, big, max(2, big // 5), BG + (255,))

    pad = big // 8
    inner = big - 2 * pad
    module = max(1, inner // 9)

    finder(px, pad, pad, module)
    finder(px, pad + inner - 7 * module, pad, module)
    finder(px, pad, pad + inner - 7 * module, module)

    # a few data modules for texture in the remaining quadrant
    for gx, gy in ((0, 0), (2, 1), (0, 2), (3, 3), (1, 3)):
        x = pad + 8 * module + gx * module
        y = pad + 8 * module + gy * module
        if x + module <= pad + inner and y + module <= pad + inner:
            fill_rect(px, x, y, x + module, y + module, FG)

    return downsample(px, SS)


def main():
    os.makedirs(OUT, exist_ok=True)
    for size in (16, 32, 48, 128):
        path = os.path.join(OUT, "icon%d.png" % size)
        write_png(path, build(size))
        print("wrote", path)


if __name__ == "__main__":
    main()
