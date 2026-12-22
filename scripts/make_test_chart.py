"""Write a small MBTiles file with plain grid tiles, used to test chart overlays."""
import math
import sqlite3
import struct
import sys
import zlib

SIZE = 256


def png(line, fill):
    rows = b"".join(b"\0" + b"".join(bytes(line if x < 3 or y < 3 else fill) for x in range(SIZE)) for y in range(SIZE))

    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))

    header = struct.pack(">IIBBBBB", SIZE, SIZE, 8, 6, 0, 0, 0)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b"")


def tile(lat, lon, z):
    n, r = 2**z, math.radians(lat)
    return int((lon + 180) / 360 * n), int((1 - math.asinh(math.tan(r)) / math.pi) / 2 * n)


db = sqlite3.connect(sys.argv[1])
db.executescript("DROP TABLE IF EXISTS metadata; DROP TABLE IF EXISTS tiles; CREATE TABLE metadata (name TEXT, value TEXT);"
                 "CREATE TABLE tiles (zoom_level INTEGER, tile_column INTEGER, tile_row INTEGER, tile_data BLOB)")
db.executemany("INSERT INTO metadata VALUES (?, ?)", [("name", "Test chart"), ("format", "png"), ("bounds", "9,47,11,48.5"), ("minzoom", "7"), ("maxzoom", "10")])
image = png((60, 60, 60, 255), (235, 225, 190, 170))
for z in range(7, 11):
    (x0, y0), (x1, y1) = tile(48.5, 9, z), tile(47, 11, z)
    # MBTiles counts rows from the south.
    db.executemany("INSERT INTO tiles VALUES (?, ?, ?, ?)", [(z, x, 2**z - 1 - y, image) for x in range(x0, x1 + 1) for y in range(y0, y1 + 1)])
db.commit()
