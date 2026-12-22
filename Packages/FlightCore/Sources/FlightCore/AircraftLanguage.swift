/// Language of the field names in an aircraft file. Values are the same in both.
public enum AircraftLanguage: String, CaseIterable, Sendable {
    case german = "de", english = "en"

    /// German name first. Names that are the same in both languages are not listed.
    static let names: KeyValuePairs = [
        "flugzeug": "aircraft", "kennung": "registration", "icao_typ": "icao_type", "hersteller_modell": "manufacturer_model",
        "farbe_markierungen": "color_markings", "heimatplatz": "home_base", "halter": "owner",
        "ausruestung": "equipment", "bemerkungen_item_18": "remarks_item_18",
        "leistung": "performance", "tas_reise_kt": "tas_cruise_kt", "dienstgipfelhoehe_ft": "service_ceiling_ft",
        "steigen": "climb", "reise": "cruise", "sinken": "descent", "verbrauch_h": "fuel_flow_h",
        "sorte": "grade", "einheit": "unit", "nutzbar": "usable",
        "sicherheit_item_19": "safety_item_19", "notfunk": "emergency_radio", "schwimmwesten": "life_jackets", "vorhanden": "carried", "licht": "light",
        "anzahl": "count", "plaetze": "seats", "abgedeckt": "covered", "farbe": "color",
        "weitere": "other", "feuerloescher": "fire_extinguisher", "erste_hilfe": "first_aid", "sauerstoff": "oxygen", "rettungsschirm": "parachute",
        "masse_schwerpunkt": "weight_balance", "einheit_masse": "mass_unit", "einheit_hebel": "arm_unit", "leermasse": "empty_mass", "leermasse_hebel": "empty_mass_arm",
        "max_startmasse": "max_takeoff_mass", "max_landemasse": "max_landing_mass", "fuel_hebel": "fuel_arm", "fuel_dichte_kg_l": "fuel_density_kg_l",
        "stationen": "stations", "hebel": "arm", "grenzen": "envelope", "masse": "mass",
    ]
    private static let toEnglish = Dictionary(uniqueKeysWithValues: names.map { ($0.key, $0.value) })
    private static let toGerman = Dictionary(uniqueKeysWithValues: names.map { ($0.value, $0.key) })

    /// The name in this language of a field with a German name.
    func name(_ german: String) -> String { self == .german ? german : Self.toEnglish[german] ?? german }

    /// Translates a path such as "masse_schwerpunkt.stationen[2].hebel".
    public func path(_ german: String) -> String {
        german.split(separator: ".", omittingEmptySubsequences: false).map { part in
            let key = part.prefix { $0 != "[" }
            return name(String(key)) + part.dropFirst(key.count)
        }.joined(separator: ".")
    }

    /// Translates the field names in JSON text. Quotes inside values are escaped, so only names match.
    func translate(_ json: String) -> String {
        self == .german ? json : json.replacing(#/"(\w+)"(\s*:)/#) { "\"\(name(String($0.1)))\"\($0.2)" }
    }

    /// The language most field names are in.
    static func detect(_ value: Any) -> AircraftLanguage {
        func score(_ v: Any) -> Int {
            if let list = v as? [Any] { return list.reduce(0) { $0 + score($1) } }
            guard let group = v as? [String: Any] else { return 0 }
            return group.reduce(0) { $0 + (toEnglish[$1.key] != nil ? 1 : toGerman[$1.key] != nil ? -1 : 0) + score($1.value) }
        }
        return score(value) < 0 ? .english : .german
    }

    /// The same content with German names. A file may mix both languages.
    static func normalized(_ value: Any) -> Any {
        if let list = value as? [Any] { return list.map(normalized) }
        guard let group = value as? [String: Any] else { return value }
        var out: [String: Any] = [:]
        for (key, v) in group {
            let name = toGerman[key] ?? key
            // The German name wins when a group has the same field twice.
            if name == key || group[name] == nil { out[name] = normalized(v) }
        }
        return out
    }
}
