<img src="App/Resources/Assets.xcassets/AppIcon.appiconset/icon.png" width="96" alt="flightfriend icon">

# flightfriend

A personal electronic flight bag for iPad and iPhone: moving map with ADS-B traffic, 3D terrain view, flight planning with wind, fuel, weight and balance, weather and NOTAM briefing, airport charts, aircraft profiles and track logs. The app follows the system language in German and English. Aviation abbreviations stay English.

![Moving map](docs/images/map.jpg)

| Map and 3D view side by side | 3D view |
|---|---|
| ![Map and 3D view side by side](docs/images/split.jpg) | ![3D view](docs/images/3d.jpg) |
| **Route and terrain profile** | **Legs** |
| ![Route and terrain profile](docs/images/route.jpg) | ![Legs](docs/images/legs.jpg) |
| **Fuel** | **Weight and balance** |
| ![Fuel](docs/images/fuel.jpg) | ![Weight and balance](docs/images/balance.jpg) |
| **Airport** | **Briefing** |
| ![Airport](docs/images/airport.jpg) | ![Briefing](docs/images/briefing.jpg) |
| **Traffic from an ADS-B receiver** | **Track log** |
| ![Traffic from an ADS-B receiver](docs/images/traffic.jpg) | ![Track log](docs/images/log.jpg) |
| **Aircraft** | **Aircraft file format** |
| ![Aircraft](docs/images/aircraft.jpg) | ![Aircraft file format](docs/images/format.jpg) |

The images come from the app on an iPad during a simulated flight, marked SIM. Map, terrain and weather are live data. The aircraft, its loading data and the traffic are made up.

## Features

- **Moving map:** position, track, route and recorded path, north up or track up. Airspaces with lower and upper limits, navaids, reporting points and obstacles. Tap or hold anywhere to see what is there, fly Direct-To or add the point to the route.
- **Data fields:** tap any of the eight fields to choose from 28 values, such as GS, TRK, HDG, ALT, VS, height above ground, distance, bearing, ETE and ETA to the next waypoint or destination, fuel at the destination, UTC, and the local time at the departure and the destination.
- **3D view:** terrain from real elevation data with runways and obstacles. Terrain is drawn in natural colors, and a banner warns when terrain is close. The horizon levels itself, on the ground and in straight flight, so there is nothing to set. The view shows INVALID when GPS is missing or inaccurate, or when attitude is not known yet or disagrees with GPS.
- **Split screen:** map and 3D view side by side on iPad, with the button at the bottom right of the map.
- **Units:** choose speed, distance, altitude, climb rate, wind, visibility, pressure, temperature, runway length, fuel and mass units separately, or switch everything between aviation and metric.
- **ADS-B receiver:** Stratux and other portable receivers that send GDL 90 on UDP port 4000. Traffic appears on the map with relative altitude, turns amber within 3 NM and 1000 ft, and red with a banner within 1 NM and 500 ft. The receiver can also supply GPS for an iPad without its own, and attitude for the 3D view.
- **Flight plan:** type or paste a route, search, or tap the map. Direct-To, save and load, true and magnetic course (World Magnetic Model 2025), wind correction and GS per leg. A vertical profile shows the planned altitude over the real terrain and points out where less than 1000 ft remain or the route runs into terrain.
- **Time and fuel:** ETE, ETA in UTC and local time, taxi, climb, cruise, descent, reserve, fuel remaining and endurance, with a warning when fuel falls below the reserve. In flight, fuel is calculated from the profile, not measured.
- **Weight and balance:** loads per station, zero fuel, takeoff and landing points in the permitted range, and a warning when a limit is exceeded.
- **Airport charts:** approach, departure, arrival and airport charts from the AIP as PDF with an autorouter login, stored on the device. Your own PDF files can be added to any airport. Night colors for the cockpit.
- **Your own map charts:** MBTiles files with chart images lie on the moving map and work offline.
- **Briefing:** METAR and TAF with their age, NOTAMs sorted by importance, and airport notices such as closed runways, PPR, no fuel listed, or your fuel grade not listed. Headwind, tailwind and crosswind for every runway.
- **Airports:** tap one on the map for its runways with length, width, surface, lights and wind components, plus weather, frequencies, charts and NOTAMs. Runways of most airports worldwide are built in, openAIP adds ILS, PAPI and declared distances.
- **Ready for the flight:** one card in the briefing shows whether map, airspaces, terrain along the route, weather, NOTAMs and charts are on the device, how accurate GPS is and how full the battery is. One button loads what is missing.
- **Downloads:** a coarse world map with about 19,000 airports and 11,000 navaids is built in. Detailed data, terrain and maps are downloaded per country and work offline.
- **Worldwide waypoints (2013):** one button under More > Downloads loads the five-letter IFR waypoints from FlightGear. They are marked "FlightGear 2013" everywhere, and points from newer sources come first.
- **Track logs:** recording starts at takeoff and goes on with the screen locked. It is saved every 30 seconds, and the app picks the flight up again after a restart. Replay with altitude and speed charts, export as GPX.
- **Change Route:** swap the route in flight with one button on the map, from a saved plan, a `.fpl` file or typed waypoints, also without internet. A preview shows the old route in gray, the new one in color, the new ETA and the fuel at landing. Flight time, track, distance and fuel used go on, and the track log lists every change. Undo is offered for 15 seconds.
- **Import:** paste waypoints, the contents of a Garmin `.fpl` file or aircraft JSON, choose a file, or put `.fpl` and `.json` files into the flightfriend folder in the Files app or from a computer. Works with any bundle ID and needs no iCloud or app group entitlements.
- **Aircraft profiles:** create, edit, and import or export as JSON, with English or German field names. Import errors name the exact field. The question mark button explains the format and copies it with an example.
- **Battery:** the 3D view draws 60 frames per second while the aircraft turns and 30 when it flies straight. Power saving starts by itself in Low Power Mode, below 20 % battery and when the device gets hot. The screen stays on in flight.
- **Design:** Liquid Glass on iOS 26, a similar material look on iOS 18.
- **Route simulation:** fly any plan on the ground at up to 60 times normal speed.

### Route formats

| Format | Example |
|---|---|
| Waypoints | `EDDL DKB MUN KFT LTAI` |
| With DCT | `EDDL DCT DKB DCT MUN DCT EDDL` |
| Airways (flown direct, with a note) | `EDDL DKB UL607 MUN LTAI` |
| Decimal coordinates | `EDDL N51.35/E8.65 N50.25/E11.0 EDDL` |
| ICAO coordinates | `EDDL 5121N00839E 50N011E EDDL` |
| Radial and distance | `EDDL DKB090025 EDDL` |
| Speed and altitude | `N0110A045 EDDL DKB MUN` |
| Runways | `EDDL/23L DKB LTAI/36C` |
| Commas, line breaks, lowercase | `eddl, dkb, mun, ltai` |

Idents that exist more than once resolve to the combination with the shortest route. Points that cannot be found are listed and left out.

## Setup

The app needs iOS or iPadOS 18.

1. **openAIP key:** create a free account at [openaip.net](https://www.openaip.net), create an API client and enter its key under More > Settings. It provides airport details, airspaces, navaids and obstacles.
2. **NOTAMs and AIP charts (optional):** create an [autorouter](https://www.autorouter.aero) account, ask their support for API access, then enter the login under More > Settings.
3. **Downloads:** under More > Downloads, choose the countries you fly in.

Keys and passwords are stored in the device keychain. METAR, TAF and the world map work without an account.

## Build the IPA

1. Fork the repository, or push to `main`.
2. To set your own bundle ID, add a repository variable named `BUNDLE_ID` under Settings > Secrets and variables > Actions. The default is `com.example.flightfriend`.
3. Open Actions > Build, choose the latest run and download `flightfriend-unsigned-ipa`.
4. Unzip it and sign `flightfriend-unsigned.ipa` with your own certificate, for example with Sideloadly, AltStore or `codesign` and your provisioning profile. The bundle ID must match your profile.

To build locally with Xcode 26:

```sh
brew install xcodegen
xcodegen generate
open Flightfriend.xcodeproj
```

Set `BUNDLE_ID` in `Config/App.xcconfig`. The calculations are a separate Swift package and also run on Linux:

```sh
swift test --package-path Packages/FlightCore
```

The Screenshots workflow is started by hand and renders the app in the iPad simulator.

### Build on Linux

[xtool](https://github.com/xtool-org/xtool) builds the same unsigned IPA on Linux in under a minute. You need podman, python3, zip and an Xcode 27 `.xip` from [Apple](https://developer.apple.com/download/all/?q=Xcode).

1. Create a tools folder with the subfolders `xtool` and `home`. Put `xtool-x86_64.AppImage` into `xtool` and unpack it there with `--appimage-extract`.
2. Install the iOS SDK into `home` once:

   ```bash
   podman run --rm --ulimit nofile=65536:65536 -v "$PWD/xtool:/xtool" -v "$PWD/home:/root" -v /path/to/Xcode.xip:/Xcode.xip:ro \
     docker.io/library/swift:6.4.4-noble /xtool/squashfs-root/AppRun sdk install /Xcode.xip --slim
   ```

3. Run `scripts/build_linux.sh /path/to/tools`. The result is `build/flightfriend-unsigned.ipa`.

The bundle ID for this build is set in `xtool.yml`. String catalogs, Info.plist and the icon are converted by `scripts/prepare_linux.py`, and the terrain shaders are compiled on the device.

## Aircraft JSON

Field names can be English or German. The app recognizes the language on import, reports errors with the names used in the file, and lets you choose the language on export. The question mark button in the aircraft list shows every field in both languages.

- `registration`, `performance` and `fuel` are required, the other groups are optional.
- Fuel values use the unit in `fuel.unit`, either `L` or `USG`.
- In `weight_balance`, `mass_unit` is `KG` or `LB` and `arm_unit` is `M`, `CM`, `MM` or `IN`. `max_landing_mass` and the `max` of a station can be left out. `envelope` lists the corners of the permitted range in order.

### English

```json
{
  "schema_version": 1,
  "aircraft": {
    "registration": "D-XMPL",
    "icao_type": "C172",
    "manufacturer_model": "Example 172",
    "color_markings": "White, blue stripe",
    "wake_category": "L",
    "home_base": "EDDS",
    "owner": "Example Flying Club",
    "mode_s_hex": "3C0000"
  },
  "equipment": {
    "com_nav_icao_10a": "SDFG",
    "transponder_icao_10b": "S",
    "pbn": "",
    "remarks_item_18": ""
  },
  "performance": {
    "tas_cruise_kt": 115,
    "service_ceiling_ft": 14000,
    "climb": { "ias_kt": 78, "rate_fpm": 600, "fuel_flow_h": 48 },
    "cruise": { "fuel_flow_h": 34 },
    "descent": { "rate_fpm": 500, "fuel_flow_h": 24 }
  },
  "fuel": {
    "grade": "AVGAS 100LL",
    "unit": "L",
    "usable": 201,
    "taxi": 4,
    "reserve_min": 45
  },
  "safety_item_19": {
    "emergency_radio": { "uhf_243": false, "vhf_121_5": true, "elt": true },
    "survival": { "polar": false, "desert": false, "maritime": false, "jungle": false },
    "life_jackets": { "carried": true, "light": true, "fluorescein": false, "uhf": false, "vhf": false },
    "dinghies": { "count": 0, "seats": 0, "covered": false, "color": "" },
    "other": { "fire_extinguisher": true, "first_aid": true, "oxygen": false, "parachute": false }
  },
  "weight_balance": {
    "mass_unit": "KG",
    "arm_unit": "M",
    "empty_mass": 760,
    "empty_mass_arm": 1.0,
    "max_takeoff_mass": 1110,
    "max_landing_mass": 1110,
    "fuel_arm": 1.2,
    "fuel_density_kg_l": 0.72,
    "stations": [
      { "name": "Front seats", "arm": 0.95 },
      { "name": "Baggage", "arm": 2.4, "max": 54 }
    ],
    "envelope": [
      { "arm": 0.89, "mass": 700 },
      { "arm": 0.89, "mass": 890 },
      { "arm": 1.0, "mass": 1110 },
      { "arm": 1.2, "mass": 1110 },
      { "arm": 1.2, "mass": 700 }
    ]
  }
}
```

### German

<details>
<summary>The same aircraft with German field names</summary>

```json
{
  "schema_version": 1,
  "flugzeug": {
    "kennung": "D-XMPL",
    "icao_typ": "C172",
    "hersteller_modell": "Example 172",
    "farbe_markierungen": "White, blue stripe",
    "wake_category": "L",
    "heimatplatz": "EDDS",
    "halter": "Example Flying Club",
    "mode_s_hex": "3C0000"
  },
  "ausruestung": {
    "com_nav_icao_10a": "SDFG",
    "transponder_icao_10b": "S",
    "pbn": "",
    "bemerkungen_item_18": ""
  },
  "leistung": {
    "tas_reise_kt": 115,
    "dienstgipfelhoehe_ft": 14000,
    "steigen": { "ias_kt": 78, "rate_fpm": 600, "verbrauch_h": 48 },
    "reise": { "verbrauch_h": 34 },
    "sinken": { "rate_fpm": 500, "verbrauch_h": 24 }
  },
  "fuel": {
    "sorte": "AVGAS 100LL",
    "einheit": "L",
    "nutzbar": 201,
    "taxi": 4,
    "reserve_min": 45
  },
  "sicherheit_item_19": {
    "notfunk": { "uhf_243": false, "vhf_121_5": true, "elt": true },
    "survival": { "polar": false, "desert": false, "maritime": false, "jungle": false },
    "schwimmwesten": { "vorhanden": true, "licht": true, "fluorescein": false, "uhf": false, "vhf": false },
    "dinghies": { "anzahl": 0, "plaetze": 0, "abgedeckt": false, "farbe": "" },
    "weitere": { "feuerloescher": true, "erste_hilfe": true, "sauerstoff": false, "rettungsschirm": false }
  },
  "masse_schwerpunkt": {
    "einheit_masse": "KG",
    "einheit_hebel": "M",
    "leermasse": 760,
    "leermasse_hebel": 1.0,
    "max_startmasse": 1110,
    "max_landemasse": 1110,
    "fuel_hebel": 1.2,
    "fuel_dichte_kg_l": 0.72,
    "stationen": [
      { "name": "Front seats", "hebel": 0.95 },
      { "name": "Baggage", "hebel": 2.4, "max": 54 }
    ],
    "grenzen": [
      { "hebel": 0.89, "masse": 700 },
      { "hebel": 0.89, "masse": 890 },
      { "hebel": 1.0, "masse": 1110 },
      { "hebel": 1.2, "masse": 1110 },
      { "hebel": 1.2, "masse": 700 }
    ]
  }
}
```

</details>

## Data sources

| Data | Source | License |
|---|---|---|
| Airports, airspaces, navaids, obstacles | [openAIP](https://www.openaip.net) | CC BY-NC 4.0 |
| Built-in airports, runways and navaids | [OurAirports](https://ourairports.com/data/) | Public domain |
| Worldwide waypoints from 2013, loaded by the app on request and not part of this repository or the IPA | [FlightGear](https://gitlab.com/flightgear/fgdata), © 2013 Robin A. Peel | GPL 2.0 or later |
| Built-in airport time zones | [timezone-boundary-builder](https://github.com/evansiroky/timezone-boundary-builder), made from OpenStreetMap | ODbL 1.0 |
| Built-in world map | [Natural Earth](https://www.naturalearthdata.com) | Public domain |
| Detailed map | [OpenStreetMap](https://www.openstreetmap.org/copyright) through [OpenFreeMap](https://openfreemap.org) and OpenMapTiles | ODbL 1.0, CC BY 4.0 |
| Elevation | [AWS Terrain Tiles](https://registry.opendata.aws/terrain-tiles/) | [Per source](https://github.com/tilezen/joerd/blob/master/docs/attribution.md) |
| METAR, TAF | [NOAA Aviation Weather Center](https://aviationweather.gov) | Public domain |
| NOTAM, AIP airport charts | [autorouter](https://www.autorouter.aero), EUROCONTROL EAD | Provider terms |
| Magnetic variation | [World Magnetic Model 2025](https://www.ncei.noaa.gov/products/world-magnetic-model) | Public domain |
| Map renderer | [MapLibre Native](https://maplibre.org) | BSD 2-Clause |
| Map font | [Noto Sans](https://fonts.google.com/noto) | SIL OFL 1.1 |
