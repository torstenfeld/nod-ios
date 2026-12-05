#!/usr/bin/env python3
"""Writes Resources/AppIcon.png: white "N" on system blue, 1024x1024, opaque RGB (no Pillow needed)."""
import struct, sys, zlib

S, BG, FG = 1024, (0x0A, 0x84, 0xFF), (255, 255, 255)
TOP, BOT, L0, L1, R0, R1 = 256, 768, 288, 400, 624, 736
SLOPE = (R0 - L0) / (BOT - TOP)


def inside(x, y):
    if not TOP <= y < BOT:
        return False
    if L0 <= x < L1 or R0 <= x < R1:
        return True
    lo = L0 + (y - TOP) * SLOPE
    return lo <= x < lo + (L1 - L0)


rows = bytearray()
for py in range(S):
    rows.append(0)
    for px in range(S):
        a = sum(inside(px + dx, py + dy) for dx in (0.25, 0.75) for dy in (0.25, 0.75)) / 4
        rows += bytes(round(b + (f - b) * a) for b, f in zip(BG, FG))


def chunk(tag, data):
    return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data))


png = (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", S, S, 8, 2, 0, 0, 0))
       + chunk(b"IDAT", zlib.compress(bytes(rows), 9)) + chunk(b"IEND", b""))
open(sys.argv[1] if len(sys.argv) > 1 else "Resources/AppIcon.png", "wb").write(png)
