import FlightCore
import MapLibre
import SwiftUI

/// What the pilot touched on the map.
struct MapSelection: Identifiable {
    let id = UUID()
    let coordinate: Coordinate
    var waypoints: [Waypoint]
    var airspaces: [Airspace]
}

/// Moving map. All layers live in style.json; this view only feeds the sources.
struct MapView: UIViewRepresentable {
    @Environment(AppModel.self) private var model
    @Binding var isFollowing: Bool
    var onSelect: (MapSelection) -> Void
    /// Space covered by controls, so the aircraft stays in the visible part.
    var insets: UIEdgeInsets
    var recordedTrack: [Fix]?
    var recordedPosition: Fix?

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> MLNMapView {
        let map = MLNMapView(frame: UIScreen.main.bounds, styleURL: MapStyle.write(template: model.downloads.pinnedTiles))
        map.delegate = context.coordinator
        map.backgroundColor = UIColor(Color(hex: 0x0A1A26))
        map.logoView.isHidden = true
        map.compassView.isHidden = true
        map.attributionButtonPosition = .bottomLeft
        map.allowsTilting = false
        map.maximumZoomLevel = 16
        map.isAccessibilityElement = true
        map.accessibilityIdentifier = "map"
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tapped))
        for case let other as UITapGestureRecognizer in map.gestureRecognizers ?? [] where other.numberOfTapsRequired == 2 { tap.require(toFail: other) }
        map.addGestureRecognizer(tap)
        // Holding a finger on the map opens the same panel for that point.
        map.addGestureRecognizer(UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.held)))
        context.coordinator.map = map
        context.coordinator.startCamera()
        context.coordinator.loadTiles()
        return map
    }

    func updateUIView(_ map: MLNMapView, context: Context) {
        context.coordinator.parent = self
        // Reading these here makes SwiftUI call this method when they change.
        _ = (model.fix, model.plan, model.navigator, model.options, model.mapDataVersion, model.positionState, model.traffic, model.overlays.overlays, Units.now)
        let speed: MLNMapViewPreferredFramesPerSecond = model.power.isSaving ? .lowPower : .default
        if map.preferredFramesPerSecond != speed { map.preferredFramesPerSecond = speed }
        context.coordinator.update()
    }

    @MainActor
    final class Coordinator: NSObject, @preconcurrency MLNMapViewDelegate {
        var parent: MapView
        weak var map: MLNMapView?
        private var style: MLNStyle?
        private var template: String?
        private var drawnVersion = -1
        private var drawnAltitude: UnitSettings.Altitude?
        private var drawnRoute: [AnyHashable] = []
        private var drawnOptions: MapOptions?
        /// The preview that the camera already shows. The pilot may move the map afterwards.
        private var shown: UUID?
        private var drawnTrack = -1
        private var drawnTraffic: [Traffic]?
        private var drawnOverlays: [OverlayStore.Overlay] = []
        private var wasFollowing = false
        private var drawnOwnship: Fix??
        private var followed: [AnyHashable] = []
        private var model: AppModel { parent.model }

        init(_ parent: MapView) { self.parent = parent }

        func startCamera() {
            guard let map else { return }
            if let track = parent.recordedTrack, let box = BoundingBox(track.map(\.coordinate)) { show(box) }
            else if let c = model.fix?.coordinate ?? model.plan.waypoints.first?.coordinate { map.setCenter(c.cl, zoomLevel: 8.5, animated: false) }
            else { map.setCenter(CLLocationCoordinate2D(latitude: 48, longitude: 10), zoomLevel: 4, animated: false) }
        }

        /// Looks up the current tile build and reloads the style only when it differs.
        func loadTiles() {
            template = model.downloads.pinnedTiles
            guard !model.options.offlineOnly else { return }
            Task {
                guard let fresh = await MapStyle.fetchTemplate(), fresh != template else { return }
                template = fresh
                style = nil
                map?.styleURL = MapStyle.write(template: fresh)
            }
        }

        func mapView(_ mapView: MLNMapView, didFinishLoading style: MLNStyle) {
            for (name, image) in MapIcons.all() { style.setImage(image, forName: name) }
            self.style = style
            drawnVersion = -1
            drawnRoute = []
            drawnOptions = nil
            drawnTrack = -1
            drawnTraffic = nil
            drawnOverlays = []
            drawnOwnship = nil
            update()
        }

        func mapView(_ mapView: MLNMapView, regionWillChangeWith reason: MLNCameraChangeReason, animated: Bool) {
            let gestures: MLNCameraChangeReason = [.gesturePan, .gesturePinch, .gestureRotate, .gestureZoomIn, .gestureZoomOut, .gestureOneFingerZoom]
            guard !reason.intersection(gestures).isEmpty, parent.isFollowing, !reason.contains(.gesturePinch) else { return }
            DispatchQueue.main.async { self.parent.isFollowing = false }
        }

        private func set(_ source: String, _ data: Data) {
            guard let s = style?.source(withIdentifier: source) as? MLNShapeSource else { return }
            s.shape = try? MLNShape(data: data, encoding: String.Encoding.utf8.rawValue)
        }

        func update() {
            guard style != nil, let map else { return }
            if parent.recordedTrack != nil {
                if drawnTrack < 0 {
                    drawnTrack = 0
                    hideForReplay()
                    // The view has its final size only after the first layout pass.
                    DispatchQueue.main.async { self.startCamera() }
                }
            } else {
                drawData()
                drawRoute()
                drawRecording()
                drawTraffic()
            }
            drawOverlays()
            drawOwnship()
            applyOptions()
            follow(map)
        }

        private func hideForReplay() {
            set("track", GeoJSON.collection([GeoJSON.line((parent.recordedTrack ?? []).map(\.coordinate))]))
        }

        private func drawOwnship() {
            let fix = parent.recordedTrack == nil ? (model.positionState == .stale ? nil : model.fix) : parent.recordedPosition
            guard drawnOwnship != .some(fix) else { return }
            drawnOwnship = .some(fix)
            set("ownship", GeoJSON.collection(fix.map { [GeoJSON.point($0.coordinate, ["track": $0.track ?? 0])] } ?? []))
        }

        private func drawTraffic() {
            let list = model.options.showsTraffic ? model.traffic : []
            guard list != drawnTraffic else { return }
            drawnTraffic = list
            // The most important aircraft comes last, so it is drawn on top.
            set("traffic", GeoJSON.collection(list.reversed().map { t in
                GeoJSON.point(t.target.coordinate, ["icon": "traffic-\(t.threat.rawValue)" + (t.target.track == nil ? "-still" : ""), "track": t.target.track ?? 0, "threat": t.threat.rawValue,
                                                    "label": [t.altitudeLabel, t.target.callsign].filter { !$0.isEmpty }.joined(separator: "\n")])
            }))
        }

        /// Raster charts of the user lie over the base map and under airspaces and route.
        private func drawOverlays() {
            let list = model.overlays.overlays.filter(\.isOn)
            guard list != drawnOverlays, let style else { return }
            for o in drawnOverlays {
                if let l = style.layer(withIdentifier: "overlay-" + o.file) { style.removeLayer(l) }
                if let s = style.source(withIdentifier: "overlay-" + o.file) { style.removeSource(s) }
            }
            drawnOverlays = list
            let above = style.layer(withIdentifier: "airspace-fill")
            for o in list {
                guard let url = URL(string: model.overlays.url(o).absoluteString.replacingOccurrences(of: "file://", with: "mbtiles://")) else { continue }
                let source = MLNRasterTileSource(identifier: "overlay-" + o.file, configurationURL: url, tileSize: 256)
                let layer = MLNRasterStyleLayer(identifier: "overlay-" + o.file, source: source)
                style.addSource(source)
                if let above { style.insertLayer(layer, below: above) } else { style.addLayer(layer) }
            }
        }

        private func drawData() {
            let unit = Units.now.altitude
            guard drawnVersion != model.mapDataVersion || drawnAltitude != unit else { return }
            drawnVersion = model.mapDataVersion
            drawnAltitude = unit
            let countries = model.downloads.countries, version = drawnVersion
            Task {
                let layers = await Task.detached { () -> [(String, Data)] in
                    [("world", WorldData.airportFeatures(excluding: Set(countries.filter { !$0.airports.isEmpty }.map(\.country)))),
                     ("airports", GeoJSON.collection(countries.flatMap(\.airports).map {
                         GeoJSON.point($0.coordinate, ["label": $0.ident, "icon": MapIcons.icon(for: $0)]) })),
                     ("airspaces", GeoJSON.collection(countries.flatMap(\.airspaces).filter(\.isShownOnMap).map { a in
                         GeoJSON.feature("Polygon", a.rings.map { $0.map(GeoJSON.position) },
                                         ["style": a.style.rawValue, "label": "\(a.typeLabel) \(a.name)  \(a.lower.label(in: unit))–\(a.upper.label(in: unit))"]) })),
                     ("navaids", GeoJSON.collection(countries.flatMap(\.navaids).map { GeoJSON.point($0.coordinate, ["label": $0.ident]) })),
                     ("points", GeoJSON.collection(countries.flatMap(\.reportingPoints).map { GeoJSON.point($0.coordinate, ["label": $0.name]) })),
                     ("obstacles", GeoJSON.collection(countries.flatMap(\.obstacles).map {
                         GeoJSON.point($0.coordinate, ["label": $0.elevationFt.map { e in "" + String(Int(unit.scale.show(e))) + (unit == .meters ? " m" : "") } ?? ""]) }))]
                }.value
                guard version == drawnVersion, unit == drawnAltitude else { return }
                for (name, data) in layers { set(name, data) }
            }
        }

        private func drawRoute() {
            let points = model.plan.waypoints, n = model.navigator
            let new = model.newRoute, key: [AnyHashable] = [points, n, new]
            guard key != drawnRoute else { return }
            drawnRoute = key
            if let new { return draw(new, over: points) }
            var lines: [[String: Any]] = []
            for i in points.indices.dropFirst() where i != n.target {
                lines.append(GeoJSON.line(Geo.path(points[i - 1].coordinate, points[i].coordinate), ["state": "planned"]))
            }
            if points.indices.contains(n.target), let start = n.legStart(points) {
                lines.append(GeoJSON.line(Geo.path(start, points[n.target].coordinate), ["state": "active"]))
            }
            set("route", GeoJSON.collection(lines))
            set("stops", GeoJSON.collection(points.map { GeoJSON.point($0.coordinate, ["label": $0.ident]) }))
        }

        /// Preview in flight: the present route in grey, the new one in color from the aircraft on.
        private func draw(_ new: NewRoute, over old: [Waypoint]) {
            func line(_ c: [Coordinate], _ state: String) -> [[String: Any]] { zip(c, c.dropFirst()).map { GeoJSON.line(Geo.path($0, $1), ["state": state]) } }
            let rest = Array(new.waypoints[new.target...]), start = model.lastFix.map { [$0.coordinate] } ?? []
            let coordinates = start + rest.map(\.coordinate)
            set("route", GeoJSON.collection(line(old.map(\.coordinate), "old") + line(coordinates, "active")))
            set("stops", GeoJSON.collection(rest.map { GeoJSON.point($0.coordinate, ["label": $0.ident]) }))
            guard shown != new.waypoints.first?.id, let map, let box = BoundingBox(coordinates) else { return }
            shown = new.waypoints.first?.id
            map.setContentInset(.zero, animated: false, completionHandler: nil)
            map.setDirection(0, animated: false)
            show(box, padding: UIEdgeInsets(top: parent.insets.top + 40, left: 60, bottom: min(400, map.bounds.height * 0.45), right: 60))
        }

        private func drawRecording() {
            let count = model.recording?.points.count ?? 0
            guard count != drawnTrack else { return }
            drawnTrack = count
            set("track", GeoJSON.collection(count > 1 ? [GeoJSON.line(Self.thinned(model.recording!.points))] : []))
        }

        /// The recent part in full, older parts with fewer points. Drawn every two seconds, also after hours.
        private static func thinned(_ points: [Fix]) -> [Coordinate] {
            let old = max(0, points.count - 300), step = max(1, old / 700)
            return stride(from: 0, to: old, by: step).map { points[$0].coordinate } + points[old...].map(\.coordinate)
        }

        private func applyOptions() {
            guard drawnOptions != model.options, let style else { return }
            if let old = drawnOptions, old.offlineOnly != model.options.offlineOnly { loadTiles() }
            drawnOptions = model.options
            let o = model.options
            for (prefix, on) in [("airspace-", o.airspaces), ("navaids", o.navaids), ("points", o.reportingPoints), ("obstacles", o.obstacles), ("relief", o.relief)] {
                for layer in style.layers where layer.identifier.hasPrefix(prefix) { layer.isVisible = on }
            }
        }

        private func follow(_ map: MLNMapView) {
            guard parent.recordedTrack == nil else { return }
            guard parent.isFollowing, model.newRoute == nil, let fix = model.fix else {
                wasFollowing = false
                if !model.options.trackUp, map.direction != 0 { map.setDirection(0, animated: true) }
                return
            }
            // The same position again would only keep the map drawing.
            let key: [AnyHashable] = [fix, model.options.trackUp, parent.insets.top, map.bounds.width, map.bounds.height]
            guard !wasFollowing || key != followed else { return }
            // Moving the camera now would cancel a pinch that is in progress.
            if map.gestureRecognizers?.contains(where: { $0.state == .began || $0.state == .changed }) == true { return }
            followed = key
            let direction = model.options.trackUp ? fix.track ?? map.direction : 0
            // Track-up shows more of what lies ahead.
            var insets = parent.insets
            if model.options.trackUp { insets.top += (map.bounds.height - insets.top - insets.bottom) * 0.4 }
            if map.contentInset != insets { map.setContentInset(insets, animated: false, completionHandler: nil) }
            // The first step jumps: the next position would cut an animated zoom short.
            let zoom = wasFollowing ? map.zoomLevel : max(map.zoomLevel, 8.5)
            map.setCenter(fix.coordinate.cl, zoomLevel: zoom, direction: direction, animated: wasFollowing)
            wasFollowing = true
        }

        func show(_ box: BoundingBox, padding: UIEdgeInsets = UIEdgeInsets(top: 50, left: 50, bottom: 50, right: 50)) {
            let bounds = MLNCoordinateBounds(sw: CLLocationCoordinate2D(latitude: box.south, longitude: box.west),
                                             ne: CLLocationCoordinate2D(latitude: box.north, longitude: box.east))
            map?.setVisibleCoordinateBounds(bounds, edgePadding: padding, animated: false, completionHandler: nil)
        }

        @objc func held(_ gesture: UILongPressGestureRecognizer) {
            guard gesture.state == .began, let map else { return }
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            select(at: gesture.location(in: map))
        }

        @objc func tapped(_ gesture: UITapGestureRecognizer) {
            if let map { select(at: gesture.location(in: map)) }
        }

        /// Searches the data itself, not the drawn symbols, so hidden labels are found too.
        private func select(at p: CGPoint) {
            guard let map, parent.recordedTrack == nil else { return }
            let c = Coordinate(map.convert(p, toCoordinateFrom: map)), edge = Coordinate(map.convert(CGPoint(x: p.x + 28, y: p.y), toCoordinateFrom: map))
            let radius = Geo.distance(c, edge), box = BoundingBox(around: c, radiusNM: radius)
            var found: [Waypoint] = model.plan.waypoints.filter { box.contains($0.coordinate) }
            for country in model.downloads.countries {
                found += country.airports.lazy.filter { box.contains($0.coordinate) }.map(\.waypoint)
                if model.options.navaids { found += country.navaids.lazy.filter { box.contains($0.coordinate) }.map(\.waypoint) }
                if model.options.reportingPoints { found += country.reportingPoints.lazy.filter { box.contains($0.coordinate) }.map(\.waypoint) }
            }
            found += model.world.waypoints.lazy.filter { box.contains($0.coordinate) }.map { $0 }
            var unique: [Waypoint] = []
            for w in found.sorted(by: { Geo.distance($0.coordinate, c) < Geo.distance($1.coordinate, c) }) where unique.count < 8 {
                if !unique.contains(where: { $0.ident == w.ident && Geo.distance($0.coordinate, w.coordinate) < 3 }) { unique.append(w) }
            }
            let airspaces = model.options.airspaces ? model.downloads.countries.flatMap(\.airspaces).filter { $0.isShownOnMap && $0.contains(c) } : []
            parent.onSelect(MapSelection(coordinate: c, waypoints: unique, airspaces: airspaces.sorted { $0.lowerFt < $1.lowerFt }))
        }
    }
}

extension Coordinate {
    var cl: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
    init(_ c: CLLocationCoordinate2D) { self.init(c.latitude, c.longitude) }
}
