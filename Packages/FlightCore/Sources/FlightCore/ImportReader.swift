import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

/// What a file or a pasted text turned out to be. The content decides, not the file name.
public enum ImportedContent: Sendable {
    case route(ParsedRoute)
    case aircraft(Aircraft)
}

public enum ImportFailure: Error, Equatable {
    case empty
    /// Neither a flight plan nor an aircraft nor readable text.
    case unreadable
    /// XML with an error in it, or XML that is not a flight plan.
    case notAFlightPlan
    /// A flight plan or text in which not one point could be used.
    case noWaypoints([String])
    case aircraft([ImportIssue])
}

public enum ImportReader {
    public static func read(_ data: Data, lookup: WaypointLookup, date: Date = Date(), near: Coordinate? = nil) throws -> ImportedContent {
        guard let text = text(data) else { throw ImportFailure.unreadable }
        let content = text.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{FEFF}")))
        guard let first = content.first else { throw ImportFailure.empty }
        switch first {
        case "{", "[":
            do { return .aircraft(try AircraftFile.parse(Data(content.utf8))) } catch let e as AircraftImportError { throw ImportFailure.aircraft(e.issues) }
        case "<":
            return .route(try GarminFlightPlan.parse(content, lookup: lookup, near: near))
        default:
            let route = RouteParser.parse(content, lookup: lookup, date: date, near: near)
            guard !route.waypoints.isEmpty else { throw ImportFailure.noWaypoints(route.notes.map(\.token)) }
            return .route(route)
        }
    }

    private static func text(_ data: Data) -> String? {
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) { return String(data: data, encoding: .utf16) }
        guard !data.contains(0) else { return nil }
        return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252)
    }
}

/// Garmin FlightPlan v1 (.fpl), as written by Garmin Pilot, ForeFlight, SkyDemon and others.
enum GarminFlightPlan {
    static func parse(_ text: String, lookup: WaypointLookup, near: Coordinate? = nil) throws -> ParsedRoute {
        // The text is already decoded, so an encoding named in the XML header no longer applies.
        var body = text
        if let end = body.range(of: "?>"), body.hasPrefix("<?xml") { body.removeSubrange(..<end.upperBound) }
        let reader = Reader(), parser = XMLParser(data: Data(body.utf8))
        parser.delegate = reader
        guard parser.parse(), reader.isComplete else { throw ImportFailure.notAFlightPlan }
        var route = ParsedRoute(), candidates: [[Waypoint]] = []
        for point in reader.route.isEmpty ? reader.table : reader.route where !point.ident.isEmpty {
            let match = reader.table.first { $0.key == point.key } ?? reader.table.first { $0.ident == point.ident }
            let known = lookup.waypoints(ident: point.ident)
            if let c = match?.coordinate {
                candidates.append([waypoint(match ?? point, c, known)])
            } else if !known.isEmpty {
                candidates.append(known)
            } else {
                route.notes.append(RouteNote(token: point.ident, kind: .unknown))
            }
        }
        route.waypoints = RouteParser.shortest(candidates, near: near)
        guard !route.waypoints.isEmpty else { throw ImportFailure.noWaypoints(route.notes.map(\.token)) }
        return route
    }

    /// The position in the file counts. Names and elevation come from the app's own data.
    private static func waypoint(_ p: Point, _ c: Coordinate, _ known: [Waypoint]) -> Waypoint {
        let near = known.filter { Geo.distance($0.coordinate, c) < 5 }.min { Geo.distance($0.coordinate, c) < Geo.distance($1.coordinate, c) }
        if let near, near.kind == .airport || Geo.distance(near.coordinate, c) < 0.1 { return near }
        let kind: Waypoint.Kind = switch p.type {
        case "AIRPORT": .airport
        case "VOR", "NDB": .navaid
        case "USER WAYPOINT": .map
        default: .fix
        }
        return Waypoint(kind: near?.kind ?? kind, ident: p.ident, name: near?.name ?? p.comment, coordinate: c)
    }

    struct Point { var ident = "", type = "", country = "", comment = "", latitude = "", longitude = ""
        var key: [String] { [ident, type, country] }
        var coordinate: Coordinate? {
            guard let a = Double(latitude), let b = Double(longitude) else { return nil }
            let c = Coordinate(a, b)
            return c.isValid ? c : nil
        }
    }

    private final class Reader: NSObject, XMLParserDelegate {
        /// Set at the closing tag, so a file that was cut off is refused instead of giving a shorter route.
        var isComplete = false
        var table: [Point] = [], route: [Point] = []
        private var point = Point(), text = "", routes = 0

        private func local(_ name: String) -> String { name.split(separator: ":").last.map(String.init) ?? name }

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
            text = ""
            switch local(name) {
            case "waypoint", "route-point": point = Point()
            case "route": routes += 1
            default: break
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }
        func parser(_ parser: XMLParser, foundCDATA block: Data) { text += String(decoding: block, as: UTF8.self) }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            switch local(name) {
            case "identifier", "waypoint-identifier": point.ident = value.uppercased()
            case "type", "waypoint-type": point.type = value.uppercased()
            case "country-code", "waypoint-country-code": point.country = value.uppercased()
            case "comment": point.comment = value
            case "lat": point.latitude = value
            case "lon": point.longitude = value
            case "flight-plan": isComplete = true
            case "waypoint": table.append(point)
            case "route-point": if routes <= 1 { route.append(point) }
            default: break
            }
            text = ""
        }
    }
}
