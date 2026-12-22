/// Describes the aircraft file for people who write one by hand. Names are German here, `AircraftLanguage` translates them. Tests keep it in step with `AircraftFile.parse`.
public enum AircraftFormat {
    public enum Need: Sendable { case always, withBlock, optional }

    public struct Field: Hashable, Sendable {
        public let key: String
        /// Key in the string catalog of the app.
        public let label: String
        public let type: ImportIssue.Expected
        public let need: Need
        public let range: ClosedRange<Double>?
        public let options: [String]
        public let unit: String

        init(_ key: String, _ label: String, _ type: ImportIssue.Expected, _ need: Need = .optional, range: ClosedRange<Double>? = nil, options: [String] = [], unit: String = "") {
            self.key = key; self.label = label; self.type = type; self.need = need; self.range = range; self.options = options; self.unit = unit
        }

        /// Written like in JSON, without grouping, so nobody copies "1.000" into a file.
        public var limits: String? {
            func plain(_ v: Double) -> String { v.rounded() == v ? String(Int(v)) : String(v) }
            return range.map { "\(plain($0.lowerBound)) … \(plain($0.upperBound))" }
        }
    }

    /// Lists end in "[]".
    public struct Block: Hashable, Sendable {
        public let path, label: String
        public let fields: [Field]
    }

    public static let blocks = [
        Block(path: "flugzeug", label: "ac_identity", fields: [
            Field("kennung", "ac_registration", .text, .always),
            Field("icao_typ", "ac_icao_type", .text),
            Field("hersteller_modell", "ac_model", .text),
            Field("farbe_markierungen", "ac_colors", .text),
            Field("wake_category", "ac_wake", .text, options: ["L", "M", "H", "J"]),
            Field("heimatplatz", "ac_home", .text),
            Field("halter", "ac_owner", .text),
            Field("mode_s_hex", "ac_mode_s", .text),
        ]),
        Block(path: "ausruestung", label: "ac_equipment", fields: [
            Field("com_nav_icao_10a", "ac_comnav", .text),
            Field("transponder_icao_10b", "ac_transponder", .text),
            Field("pbn", "ac_pbn", .text),
            Field("bemerkungen_item_18", "ac_remarks", .text),
        ]),
        Block(path: "leistung", label: "ac_performance", fields: [
            Field("tas_reise_kt", "ac_tas", .number, .always, range: 20...1000, unit: "kt"),
            Field("dienstgipfelhoehe_ft", "ac_ceiling", .number, .always, range: 1000...60000, unit: "ft"),
            Field("steigen.ias_kt", "ac_climb_ias", .number, .always, range: 20...500, unit: "kt"),
            Field("steigen.rate_fpm", "ac_climb_rate", .number, .always, range: 50...10000, unit: "fpm"),
            Field("steigen.verbrauch_h", "ac_climb_flow", .number, .always, range: 0...20000, unit: "L/h, USG/h"),
            Field("reise.verbrauch_h", "ac_cruise_flow", .number, .always, range: 0.1...20000, unit: "L/h, USG/h"),
            Field("sinken.rate_fpm", "ac_descent_rate", .number, .always, range: 50...10000, unit: "fpm"),
            Field("sinken.verbrauch_h", "ac_descent_flow", .number, .always, range: 0...20000, unit: "L/h, USG/h"),
        ]),
        Block(path: "fuel", label: "ac_fuel", fields: [
            Field("sorte", "ac_fuel_grade", .text),
            Field("einheit", "ac_fuel_unit", .text, .always, options: FuelUnit.allCases.map(\.rawValue)),
            Field("nutzbar", "ac_fuel_usable", .number, .always, range: 1...500000, unit: "L, USG"),
            Field("taxi", "ac_fuel_taxi", .number, .always, range: 0...10000, unit: "L, USG"),
            Field("reserve_min", "ac_fuel_reserve", .number, .always, range: 0...600, unit: "min"),
        ]),
        Block(path: "sicherheit_item_19.notfunk", label: "ac_radio", fields: [
            Field("uhf_243", "ac_uhf", .yesNo),
            Field("vhf_121_5", "ac_vhf", .yesNo),
            Field("elt", "ac_elt", .yesNo),
        ]),
        Block(path: "sicherheit_item_19.survival", label: "ac_survival", fields: [
            Field("polar", "ac_polar", .yesNo),
            Field("desert", "ac_desert", .yesNo),
            Field("maritime", "ac_maritime", .yesNo),
            Field("jungle", "ac_jungle", .yesNo),
        ]),
        Block(path: "sicherheit_item_19.schwimmwesten", label: "ac_jackets", fields: [
            Field("vorhanden", "ac_carried", .yesNo),
            Field("licht", "ac_light", .yesNo),
            Field("fluorescein", "ac_fluorescein", .yesNo),
            Field("uhf", "ac_uhf", .yesNo),
            Field("vhf", "ac_vhf", .yesNo),
        ]),
        Block(path: "sicherheit_item_19.dinghies", label: "ac_dinghies", fields: [
            Field("anzahl", "ac_count", .wholeNumber, range: 0...999),
            Field("plaetze", "ac_seats", .wholeNumber, range: 0...999),
            Field("abgedeckt", "ac_covered", .yesNo),
            Field("farbe", "ac_color", .text),
        ]),
        Block(path: "sicherheit_item_19.weitere", label: "ac_other", fields: [
            Field("feuerloescher", "ac_extinguisher", .yesNo),
            Field("erste_hilfe", "ac_first_aid", .yesNo),
            Field("sauerstoff", "ac_oxygen", .yesNo),
            Field("rettungsschirm", "ac_parachute", .yesNo),
        ]),
        Block(path: "masse_schwerpunkt", label: "wb_title", fields: [
            Field("einheit_masse", "wb_mass_unit", .text, .withBlock, options: MassUnit.allCases.map(\.rawValue)),
            Field("einheit_hebel", "wb_arm_unit", .text, .withBlock, options: WeightBalance.armUnits),
            Field("leermasse", "wb_empty_mass", .number, .withBlock, range: 1...1_000_000, unit: "KG, LB"),
            Field("leermasse_hebel", "wb_empty_arm", .number, .withBlock, range: -100_000...100_000, unit: "M, MM, CM, IN"),
            Field("max_startmasse", "wb_max_takeoff", .number, .withBlock, range: 1...1_000_000, unit: "KG, LB"),
            Field("max_landemasse", "wb_max_landing", .number, range: 0...1_000_000, unit: "KG, LB"),
            Field("fuel_hebel", "wb_fuel_arm", .number, .withBlock, range: -100_000...100_000, unit: "M, MM, CM, IN"),
            Field("fuel_dichte_kg_l", "wb_density", .number, .withBlock, range: 0.5...1.1, unit: "kg/L"),
        ]),
        Block(path: "masse_schwerpunkt.stationen[]", label: "wb_stations", fields: [
            Field("name", "common_name", .text, .withBlock),
            Field("hebel", "wb_arm", .number, .withBlock, range: -100_000...100_000, unit: "M, MM, CM, IN"),
            Field("max", "wb_maximum", .number, range: 0...1_000_000, unit: "KG, LB"),
        ]),
        Block(path: "masse_schwerpunkt.grenzen[]", label: "wb_envelope", fields: [
            Field("hebel", "wb_arm", .number, .withBlock, range: -100_000...100_000, unit: "M, MM, CM, IN"),
            Field("masse", "wb_mass", .number, .withBlock, range: 0...1_000_000, unit: "KG, LB"),
        ]),
    ]

    /// The same example as in the README.
    public static func example(_ language: AircraftLanguage) -> String { language.translate(german) }

    private static let german = """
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
    """
}
