"""Writes the bundled runway list from the public domain files of OurAirports.

Usage: make_runways.py airports.csv runways.csv
Download both from https://github.com/davidmegginson/ourairports-data
"""
import csv
import math
import pathlib
import re
import sys

WORLD = pathlib.Path("App/Resources/World")
# Surface codes follow openAIP, so the app needs only one list. Codes with more than one meaning stay empty.
SURFACES = [
    (r"ASP|BIT|TARMAC|TAR$", 0), (r"CON|CEMENT", 1), (r"GRS|GRASS|TURF|SOD", 2), (r"SAND", 3), (r"WAT", 4), (r"MAC", 7), (r"COR", 9), (r"CLA", 10), (r"LAT", 11),
    (r"GVL|GRV|GRAV", 12), (r"DIRT|EARTH|SOIL|GRE$", 13), (r"ICE", 14), (r"SNO", 15), (r"MET|STEEL|ALUM", 17), (r"PSP", 19), (r"WOOD", 20),
]


def surface(text):
    text = text.upper().strip()
    return next((code for pattern, code in SURFACES if re.match(pattern, text)), "")


def number(text):
    try:
        return float(text)
    except ValueError:
        return None


def bearing(r):
    """True heading from both thresholds, more exact than the rounded heading column."""
    a, b, c, d = (number(r[k]) for k in ("le_latitude_deg", "le_longitude_deg", "he_latitude_deg", "he_longitude_deg"))
    if None in (a, b, c, d) or (abs(a - c) < 0.001 and abs(b - d) < 0.001):
        return None
    a, c, x = math.radians(a), math.radians(c), math.radians(d - b)
    return math.degrees(math.atan2(math.sin(x) * math.cos(c), math.cos(a) * math.sin(c) - math.sin(a) * math.cos(c) * math.cos(x))) % 360


def show(v):
    return "" if v is None else f"{v:.0f}"


bundled = {f[0]: (float(f[2]), float(f[3])) for f in (line.split("\t") for line in (WORLD / "airports.tsv").read_text().splitlines())}
idents = {}
for r in csv.DictReader(open(sys.argv[1], encoding="utf8")):
    for key in (r["icao_code"], r["gps_code"], r["ident"]):
        place = bundled.get(key)
        if place and abs(place[0] - float(r["latitude_deg"])) < 0.05 and abs(place[1] - float(r["longitude_deg"])) < 0.05:
            idents[r["ident"]] = key
            break

lines, dropped = [], 0
for r in csv.DictReader(open(sys.argv[2], encoding="utf8")):
    ident, low, high = idents.get(r["airport_ident"]), r["le_ident"].strip().upper(), r["he_ident"].strip().upper()
    if not ident or not low or re.match(r"H", low):  # helipads
        continue
    true = bearing(r)
    headings = [number(r["le_heading_degT"]), number(r["he_heading_degT"])]
    if true is not None:
        # The two ends of a few records are swapped. Those headings are unusable.
        wrong = re.match(r"\d+", low) and abs((true - int(re.match(r"\d+", low)[0]) * 10 + 180) % 360 - 180) > 60
        headings = [None, None] if wrong else [true, (true + 180) % 360]
        dropped += bool(wrong)
    lines.append("\t".join([ident, low, high, show(number(r["length_ft"]) or None), show(number(r["width_ft"]) or None), str(surface(r["surface"])), r["lighted"], r["closed"],
                            show(headings[0]), show(headings[1]), show(number(r["le_displaced_threshold_ft"]) or None), show(number(r["he_displaced_threshold_ft"]) or None)]))
(WORLD / "runways.tsv").write_text("\n".join(sorted(lines)) + "\n")
print(len(lines), "runways at", len({x.split("\t")[0] for x in lines}), "of", len(bundled), "airports,", dropped, "headings dropped")
