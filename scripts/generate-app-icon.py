#!/usr/bin/env python3
"""Pack the transparent master raster into modern ICNS representations.
Maintainer-only tool: requires Pillow. No runtime dependency.
"""
from pathlib import Path
from PIL import Image
import io
import struct

ROOT = Path(__file__).resolve().parent.parent
MASTER = ROOT / 'assets/WheelSeeAppIcon.png'
DEST = ROOT / 'assets/WheelSee.icns'
SIZES = [(b'icp4', 16), (b'icp5', 32), (b'icp6', 64), (b'ic07', 128),
         (b'ic08', 256), (b'ic09', 512), (b'ic10', 1024),
         (b'ic11', 32), (b'ic12', 64), (b'ic13', 256), (b'ic14', 512)]
image = Image.open(MASTER).convert('RGBA')
assert image.size == (1024, 1024)
entries = []
for tag, size in SIZES:
    # Pillow resizes RGBA in premultiplied space; clear invisible RGB pixels
    # explicitly so no opaque or white corner matte can leak into Finder.
    tile = image.resize((size, size), Image.Resampling.LANCZOS)
    for y in (0, size - 1):
        for x in (0, size - 1):
            assert tile.getpixel((x, y))[3] == 0, (tag, x, y)
    tile.putdata([(r, g, b, a) if a else (0, 0, 0, 0) for r, g, b, a in tile.getdata()])
    buffer = io.BytesIO(); tile.save(buffer, format='PNG', optimize=True)
    data = buffer.getvalue(); entries.append(tag + struct.pack('>I', 8 + len(data)) + data)
body = b''.join(entries)
DEST.write_bytes(b'icns' + struct.pack('>I', 8 + len(body)) + body)
print('Generated 11 RGBA icon representations (including 16px @1x).')
