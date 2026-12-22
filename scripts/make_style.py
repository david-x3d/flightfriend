"""Writes the map style. The app replaces __WORLD__ and __TILES__ when it loads the file."""
import json
import pathlib

REG, BOLD = ["Regular"], ["Bold"]
AMBER, RED, CYAN, MAGENTA, BLUE = "#FFB833", "#FF6B63", "#62D4EE", "#FF66F0", "#7FA8FF"


def zoom(*stops):
    return ["interpolate", ["linear"], ["zoom"], *stops]


def line(id, source, color, width, layer=None, **kw):
    out = {"id": id, "type": "line", "source": source, "paint": {"line-color": color, "line-width": width, **kw.pop("paint", {})},
           "layout": {"line-cap": "round", "line-join": "round"}, **kw}
    if layer:
        out["source-layer"] = layer
    return out


def text(id, source, field, size, color, layer=None, font=REG, layout=None, **kw):
    out = {"id": id, "type": "symbol", "source": source,
           "layout": {"text-field": field, "text-font": font, "text-size": size, **(layout or {})},
           "paint": {"text-color": color, "text-halo-color": "#0B0E11", "text-halo-width": 1.6}, **kw}
    if layer:
        out["source-layer"] = layer
    return out


def symbol(id, source, icon, size, color, minzoom, text_size, layout=None, **kw):
    base = {"icon-image": icon, "icon-size": size, "icon-allow-overlap": True, "text-optional": True,
            "text-anchor": "top", "text-offset": [0, 0.9], **(layout or {})}
    return text(id, source, ["get", "label"], text_size, color, font=BOLD, layout=base, minzoom=minzoom, **kw)


name = ["coalesce", ["get", "name:latin"], ["get", "name"]]
kind = lambda *k: ["match", ["get", "class"], list(k), True, False]
tone = ["match", ["get", "style"], "restricted", RED, "controlled", BLUE, "zone", "#8FD3A8", "#8795A1"]
empty = {"type": "geojson", "data": {"type": "FeatureCollection", "features": []}}

style = {
    "version": 8, "name": "flightfriend",
    "glyphs": "__WORLD__glyphs/{fontstack}/{range}.pbf",
    "sources": {
        "countries": {"type": "geojson", "data": "__WORLD__countries.geojson"},
        "lakes": {"type": "geojson", "data": "__WORLD__lakes.geojson"},
        "base": {"type": "vector", "tiles": ["__TILES__"], "maxzoom": 14,
                 "attribution": "<a href=\"https://openfreemap.org\">OpenFreeMap</a> <a href=\"https://www.openstreetmap.org/copyright\">© OpenStreetMap</a>"},
        "relief": {"type": "raster-dem", "encoding": "terrarium", "tileSize": 256, "maxzoom": 11,
                   "tiles": ["https://s3.amazonaws.com/elevation-tiles-prod/terrarium/{z}/{x}/{y}.png"]},
        **{s: empty for s in ["airspaces", "world", "airports", "navaids", "points", "obstacles", "track", "route", "stops", "ownship"]},
    },
    "layers": [
        {"id": "sea", "type": "background", "paint": {"background-color": "#0A1A26"}},
        {"id": "land", "type": "fill", "source": "countries", "paint": {"fill-color": "#1A2024"}},
        {"id": "lakes", "type": "fill", "source": "lakes", "maxzoom": 7, "paint": {"fill-color": "#0A1A26"}},
        {"id": "forest", "type": "fill", "source": "base", "source-layer": "landcover", "filter": kind("wood"), "minzoom": 6,
         "paint": {"fill-color": "#1B2A22", "fill-opacity": 0.8}},
        {"id": "towns", "type": "fill", "source": "base", "source-layer": "landuse", "minzoom": 6,
         "filter": kind("residential", "suburb", "neighbourhood", "industrial", "commercial"), "paint": {"fill-color": "#33383D", "fill-opacity": 0.8}},
        {"id": "relief", "type": "hillshade", "source": "relief", "minzoom": 4,
         "paint": {"hillshade-exaggeration": 0.55, "hillshade-shadow-color": "#05080A", "hillshade-highlight-color": "#64727C", "hillshade-accent-color": "#101518"}},
        {"id": "water", "type": "fill", "source": "base", "source-layer": "water", "paint": {"fill-color": "#0F2C3F"}},
        line("rivers", "base", "#1B4560", zoom(7, 0.6, 12, 2.5), "waterway", filter=kind("river", "canal"), minzoom=7),
        line("roads", "base", "#4A5259", zoom(6, 0.5, 12, 3), "transportation", filter=kind("motorway", "trunk"), minzoom=6),
        line("roads-minor", "base", "#3A4147", zoom(9, 0.5, 13, 2), "transportation", filter=kind("primary", "secondary"), minzoom=9),
        line("rail", "base", "#59524A", 1, "transportation", filter=kind("rail"), minzoom=9, paint={"line-dasharray": [4, 3]}),
        line("apron", "base", "#5C666E", zoom(10, 0.6, 14, 6), "aeroway", filter=kind("taxiway"), minzoom=11),
        line("runways", "base", "#D5DDE3", zoom(9, 1.2, 14, 14), "aeroway", filter=kind("runway"), minzoom=9),
        line("borders-coarse", "countries", "#5A6670", zoom(1, 0.5, 6, 1), maxzoom=6),
        line("borders", "base", "#77848E", zoom(6, 1, 10, 2), "boundary", minzoom=6,
             filter=["all", ["==", ["get", "admin_level"], 2], ["!=", ["get", "maritime"], 1]]),
        {"id": "airspace-fill", "type": "fill", "source": "airspaces", "paint": {"fill-color": tone, "fill-opacity": 0.07}},
        line("airspace-line", "airspaces", tone, zoom(5, 0.6, 9, 1.8)),
        text("airspace-label", "airspaces", ["get", "label"], 11, tone, minzoom=8, font=BOLD, layout={"symbol-placement": "line", "symbol-spacing": 320, "text-max-angle": 40}),
        text("country-names", "base", name, zoom(1, 10, 5, 15), "#8D99A3", "place", maxzoom=6, filter=kind("country"),
             layout={"symbol-sort-key": ["coalesce", ["get", "rank"], 99]}),
        text("places", "base", name, zoom(5, 11, 12, 15), "#A9B4BC", "place", minzoom=5, filter=kind("city", "town"),
             layout={"symbol-sort-key": ["coalesce", ["get", "rank"], 99]}),
        symbol("obstacles", "obstacles", "obstacle", 0.9, AMBER, 10, 10),
        symbol("points", "points", "point", 0.9, "#C9D3DA", 9, 11),
        symbol("navaids", "navaids", "navaid", 0.9, "#B9A6FF", 7, 11),
        symbol("world-small", "world", "airport-small", 0.8, "#A3B0BB", 8.5, 11, filter=["==", ["get", "size"], "S"]),
        symbol("world-medium", "world", "airport", 0.85, CYAN, 6.5, 12, filter=["==", ["get", "size"], "M"]),
        symbol("world-large", "world", "airport", 1, CYAN, 5.5, 13, filter=["==", ["get", "size"], "L"]),
        symbol("airports", "airports", ["get", "icon"], zoom(6, 0.7, 10, 1), CYAN, 6, 12),
        line("track", "track", "#F3F6F8", 2.5, paint={"line-opacity": 0.75}),
        line("route-case", "route", "#0B0E11", 8, paint={"line-opacity": 0.7}),
        line("route", "route", ["match", ["get", "state"], "active", MAGENTA, "old", "#8A949C", "#F3F6F8"], 4.5),
        symbol("stops", "stops", "stop", 1, "#FFFFFF", 0, 14, {"text-allow-overlap": True}),
        {"id": "ownship", "type": "symbol", "source": "ownship",
         "layout": {"icon-image": "ownship", "icon-rotate": ["get", "track"], "icon-rotation-alignment": "map",
                    "icon-allow-overlap": True, "icon-ignore-placement": True}},
    ],
}
pathlib.Path("App/Resources/World/style.json").write_text(json.dumps(style, separators=(",", ":"), ensure_ascii=False))
