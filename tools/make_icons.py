#!/usr/bin/env python3
"""Generate MuseAccounts app icons: blue rounded square + white blocky 'M'.
Pure stdlib (zlib/struct) PNG writer with alpha. No fonts needed."""
import zlib, struct, os

OUT = os.path.expanduser("~/workspace/muse-accounts/ios/Assets.xcassets/AppIcon.appiconset")
SIZES = [1024, 180, 167, 152, 120, 87, 80, 76, 60, 58, 40]

# Brand blue close to Muse's blue
BG = (18, 92, 235, 255)      # #125CEB
FG = (255, 255, 255, 255)    # white M


def in_m(u, v):
    """u,v in [0,1] within the M bounding box. v grows downward."""
    # left / right stems
    if 0.16 <= u <= 0.30 or 0.70 <= u <= 0.84:
        return True
    # diagonals: from top-outer down to centre (v ~ 0.62 at u = 0.5)
    if 0.16 <= u <= 0.50:
        c = 0.14 + (u - 0.16) * 1.35
        if abs(v - c) <= 0.075:
            return True
    if 0.50 <= u <= 0.84:
        c = 0.14 + (0.84 - u) * 1.35
        if abs(v - c) <= 0.075:
            return True
    return False


def png_bytes(size):
    # rounded-rect mask: corner radius 22.5% of size (iOS squircle approx)
    r = size * 0.225
    raw = bytearray()
    # M bounding box in pixel space
    bx0, by0 = size * 0.18, size * 0.20
    bw, bh = size * 0.64, size * 0.60
    for y in range(size):
        raw.append(0)  # filter: none
        for x in range(size):
            # rounded corner test
            cx = min(max(x, r), size - r)
            cy = min(max(y, r), size - r)
            if (x - cx) ** 2 + (y - cy) ** 2 > r * r:
                raw.extend((0, 0, 0, 0))
                continue
            u = (x - bx0) / bw
            v = (y - by0) / bh
            if 0.0 <= u <= 1.0 and 0.0 <= v <= 1.0 and in_m(u, v):
                raw.extend(FG)
            else:
                raw.extend(BG)
    def chunk(typ, data):
        c = struct.pack(">I", len(data)) + typ + data
        return c + struct.pack(">I", zlib.crc32(typ + data) & 0xFFFFFFFF)
    ihdr = struct.pack(">IIBBBBB", size, size, 8, 6, 0, 0, 0)
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", ihdr)
            + chunk(b"IDAT", zlib.compress(bytes(raw), 9))
            + chunk(b"IEND", b""))


os.makedirs(OUT, exist_ok=True)
for s in SIZES:
    with open(os.path.join(OUT, f"icon-{s}.png"), "wb") as f:
        f.write(png_bytes(s))
    print("wrote", s)
print("done")
