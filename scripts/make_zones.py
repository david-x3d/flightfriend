"""Finds the time zone of every bundled airport, so local times also work offline.

Usage: make_zones.py     (needs: pip install timezonefinder)
The zones come from timezone-boundary-builder, which is made from OpenStreetMap data.
"""
import collections
import pathlib

from timezonefinder import TimezoneFinder

WORLD = pathlib.Path(__file__).parent.parent / "App/Resources/World"
finder = TimezoneFinder()
zones, countries = collections.defaultdict(list), collections.defaultdict(collections.Counter)
for line in (WORLD / "airports.tsv").read_text().splitlines():
    f = line.split("\t")
    zone = finder.timezone_at(lat=float(f[2]), lng=float(f[3]))
    if not zone or zone.startswith("Etc/"):
        continue
    zones[zone].append(f[0])
    countries[f[5]][zone] += 1
lines = [f"Z\t{zone}\t{' '.join(sorted(idents))}" for zone, idents in sorted(zones.items())]
# For airfields that are not in the list, but only where the whole country has the same time.
lines += [f"C\t{country}\t{next(iter(c))}" for country, c in sorted(countries.items()) if len(c) == 1 and c.total() >= 5]
(WORLD / "zones.tsv").write_text("\n".join(lines) + "\n")
print(sum(map(len, zones.values())), "airports in", len(zones), "zones,", sum(x[0] == "C" for x in lines), "countries with one zone")
