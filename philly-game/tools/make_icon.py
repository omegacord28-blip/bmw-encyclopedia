#!/usr/bin/env python3
"""Generates icon.png (app icon): a dusk street in perspective. Standard library only."""
import struct
import zlib

N = 256


def png(path, w, h, rows):
    raw = b"".join(b"\x00" + bytes(r) for r in rows)
    def chunk(t, d):
        c = struct.pack(">I", len(d)) + t + d
        return c + struct.pack(">I", zlib.crc32(t + d) & 0xFFFFFFFF)
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
                + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))


def mix(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))


def main():
    hor = int(N * 0.48)
    rows = []
    for y in range(N):
        row = bytearray()
        for x in range(N):
            if y < hor:                                          # sky
                px = mix((18, 28, 70), (250, 150, 70), (y / hor) ** 1.6)
            else:
                t = (y - hor) / (N - hor)
                half = 6 + t * 150                               # road half width at this row
                dx = x - N / 2
                if abs(dx) < half:                               # asphalt
                    px = mix((40, 40, 46), (24, 24, 28), t)
                    if abs(dx) < 2 + t * 3.5 and int(t * 16 * (1 + t)) % 2 == 0:
                        px = (240, 200, 40)                      # centre line dashes
                    elif abs(abs(dx) - half * 0.92) < 1.5 + t * 2:
                        px = (225, 225, 220)                     # edge lines
                else:                                            # buildings / sidewalks
                    side = -1 if dx < 0 else 1
                    depth = (abs(dx) - half)
                    top = hor - 8 - min(depth * 0.9, 90) - ((x * 7) % 5) * 3
                    if y > top:
                        px = mix((30, 34, 52), (18, 20, 32), min(1.0, depth / 120))
                        if (int(x / 9) + int(y / 11)) % 3 == 0 and (x % 9) < 4 and (y % 11) < 6:
                            px = (255, 214, 120)                 # lit window
                    else:
                        px = mix((18, 28, 70), (250, 150, 70), (min(y, hor - 1) / hor) ** 1.6)
            row += bytes(px)
        rows.append(row)
    png("icon.png", N, N, rows)


if __name__ == "__main__":
    main()
