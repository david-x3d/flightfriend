import FlightCore
import Foundation
import Observation
import UIKit

enum AppTab: String { case map, vision, plan, briefing, more }

struct StoredAircraft: Codable, Identifiable, Hashable {
    var id: UUID
    var aircraft: Aircraft
    init(_ aircraft: Aircraft) { id = aircraft.id; self.aircraft = aircraft }
    var restored: Aircraft { var a = aircraft; a.id = id; return a }
}

struct MapOptions: Codable, Hashable {
    var trackUp = false
    var airspaces = true, navaids = true, reportingPoints = true, obstacles = true, relief = true
    var offlineOnly = false
    var traffic: Bool? // Optional, so options saved by older versions still load.
    var showsTraffic: Bool { traffic ?? true }
}

enum PositionState { case off, denied, searching, stale, poor, good, simulated }

@MainActor @Observable
final class AppModel {
    // MARK: Stored state
    var aircraft: [Aircraft] = [] { didSet { Storage.save(aircraft.map(StoredAircraft.init), "aircraft.json"); recompute() } }
    var selectedAircraftID: UUID? { didSet { defaults.set(selectedAircraftID?.uuidString, forKey: "aircraft"); recompute() } }
    var plan = FlightPlan() { didSet { planChanged(from: oldValue) } }
    var savedPlans: [FlightPlan] = [] { didSet { Storage.save(savedPlans, "plans.json") } }
    var logs: [TrackLog] = []
    var fields: [DataFieldKind] = [] { didSet { defaults.set(fields.map(\.rawValue), forKey: "fields") } }
    var options = MapOptions() { didSet { Storage.save(options, "options.json") } }

    // MARK: Live state
    var tab = AppTab.map
    private(set) var now = Date()
    private(set) var result: PlanResult?
    private(set) var problem: PlanProblem?
    private(set) var navigator = Navigator()
    private(set) var fuel: FuelEstimator?
    private(set) var fix: Fix?
    private(set) var verticalSpeed: Double?
    private(set) var takeoff: Date?
    private(set) var recording: TrackLog?
    /// A route chosen in flight that waits for the pilot's yes. The present route stays active until then.
    var newRoute: NewRoute?
    /// Points of the new route that no data set knows.
    private(set) var unknownPoints: [String] = []
    /// The flight as it was before the last change of route, for a short time.
    private(set) var beforeChange: RunningFlight?
    private(set) var terrainAlert = TerrainAlert.none
    /// No elevation below or ahead: terrain warnings cannot work.
    private(set) var isTerrainMissing = false
    private(set) var isAttitudePlausible = true
    private(set) var world = WorldData()
    private(set) var index = NavIndex()
    /// Changes when airports, airspaces or other map data must be redrawn.
    private(set) var mapDataVersion = 0

    // MARK: Simulation
    private(set) var simulator: FlightSimulator?
    private(set) var simulatedMinute = 0.0
    var simulationSpeed = 1.0
    @ObservationIgnored private var simulationStart = Date()
    @ObservationIgnored private var simulationTick = Date()

    let location = LocationService()
    let power = PowerMonitor()
    let weather = WeatherStore()
    let notams = NotamStore()
    let downloads = DownloadManager()
    let oldFixes = OldFixStore()
    let terrain = TerrainStore()
    let receiver = ReceiverService()
    let charts = ChartStore()
    let overlays = OverlayStore()
    var usesReceiver = false { didSet { defaults.set(usesReceiver, forKey: "receiver"); receiver.set(usesReceiver) } }
    /// Aircraft heard by the receiver, most important first.
    private(set) var traffic: [Traffic] = []
    /// The present position comes from the receiver, not from the device.
    private(set) var isReceiverPosition = false

    @ObservationIgnored private let defaults = Storage.defaults
    @ObservationIgnored private var detector = FlightDetector()
    @ObservationIgnored private var monitor = AttitudeMonitor()
    @ObservationIgnored private var smoother = ViewSmoother()
    @ObservationIgnored private var variationSample: (coordinate: Coordinate, value: Double)?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var flightSaved = Date.distantPast
    @ObservationIgnored private var remembered = Storage.load([Waypoint].self, "points.json") ?? []
    @ObservationIgnored private var alertAirports: [Coordinate] = []
    @ObservationIgnored private var alertCenter: Coordinate?

    static let defaultFields: [DataFieldKind] = [.groundSpeed, .altitude, .nextDistance, .nextEte, .destinationEta, .fuelRemaining, .track, .verticalSpeed]

    init() {
        aircraft = (Storage.load([StoredAircraft].self, "aircraft.json") ?? []).map(\.restored)
        selectedAircraftID = defaults.string(forKey: "aircraft").flatMap(UUID.init(uuidString:)) ?? aircraft.first?.id
        plan = Storage.load(FlightPlan.self, "plan.json") ?? FlightPlan(departureTime: Self.nextQuarterHour)
        savedPlans = Storage.load([FlightPlan].self, "plans.json") ?? []
        options = Storage.load(MapOptions.self, "options.json") ?? MapOptions()
        let stored = (defaults.stringArray(forKey: "fields") ?? []).compactMap(DataFieldKind.init(rawValue:))
        fields = stored.count == Self.defaultFields.count ? stored : Self.defaultFields
        recompute()
        location.onFix = { [weak self] in self?.receive($0) }
        receiver.onFix = { [weak self] in self?.receiveExternal($0) }
        usesReceiver = defaults.bool(forKey: "receiver")
        receiver.set(usesReceiver)
        downloads.onChange = { [weak self] in self?.rebuildIndex() }
        oldFixes.onChange = { [weak self] in self?.rebuildIndex() }
    }

    static var nextQuarterHour: Date { Date(timeIntervalSince1970: (Date().timeIntervalSince1970 / 900).rounded(.up) * 900 + 1800) }

    func start() async {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                // GPS comes once per second. Only the simulation moves more often.
                guard let self, self.simulator != nil || Date().timeIntervalSince(self.now) > 0.8 else { return }
                self.tick()
            }
        }
        timer?.tolerance = 0.1
        if !Demo.isOn { location.start() }
        Task.detached(priority: .utility) { _ = VisionPipeline.shared }
        world = await Task.detached { WorldData.load() }.value
        logs = await Task.detached { Self.loadLogs() }.value
        if !Demo.isOn { resumeFlight(); fillStandardLoads() }
        await downloads.loadCountries()
        await oldFixes.load()
        await buildIndex()
        if Demo.isOn { Demo.apply(to: self) }
    }

    // MARK: Aircraft

    var currentAircraft: Aircraft? { aircraft.first { $0.id == selectedAircraftID } ?? aircraft.first }

    func save(_ a: Aircraft) {
        if let i = aircraft.firstIndex(where: { $0.id == a.id }) { aircraft[i] = a } else { aircraft.append(a) }
        if selectedAircraftID == nil || currentAircraft == nil { selectedAircraftID = a.id }
    }

    // MARK: Plan

    private func planChanged(from old: FlightPlan) {
        guard plan != old else { return }
        // A new plan starts with the usual loads of its aircraft.
        if old.waypoints.isEmpty, !plan.waypoints.isEmpty, let a = currentAircraft {
            let filled = StandardLoads.fill(plan, for: a)
            if filled != plan { plan = filled }
        }
        Storage.save(plan, "plan.json")
        if plan.waypoints.map(\.id) != old.waypoints.map(\.id) {
            navigator.reset()
            beforeChange = nil
            storeFlight()
        }
        recompute()
    }

    /// Runs once. Later the pilot can also set all loads to zero.
    private func fillStandardLoads() {
        let done = "standardLoadsFilled"
        guard !defaults.bool(forKey: done), let a = currentAircraft, StandardLoads.loads(for: a) != nil else { return }
        let filled = StandardLoads.fill(plan, for: a), saved = savedPlans.map { StandardLoads.fill($0, for: a) }
        if filled != plan { plan = filled }
        if saved != savedPlans { savedPlans = saved }
        defaults.set(true, forKey: done)
    }

    private func recompute() {
        result = nil
        problem = nil
        do { result = try PlanCalculator.compute(plan, aircraft: currentAircraft ?? Aircraft()) } catch { problem = error as? PlanProblem }
    }

    /// Replaces the route with typed text. Unknown points are returned as notes and left out.
    func applyRoute(_ text: String) -> ParsedRoute {
        let parsed = RouteParser.parse(text, lookup: index, date: plan.departureTime, near: isRecording ? lastFix?.coordinate : nil)
        apply(parsed)
        return parsed
    }

    /// Keeps the present route when nothing was recognized. In flight the pilot sees a preview first.
    func apply(_ parsed: ParsedRoute) {
        guard !parsed.waypoints.isEmpty else { return }
        remember(parsed.waypoints)
        if isRecording { return preview(parsed.waypoints, unknown: parsed.notes.filter { $0.kind == .unknown || $0.kind == .invalidRadial }.map(\.token)) }
        var p = plan
        p.waypoints = parsed.waypoints
        if let v = parsed.cruiseTas { p.cruiseTas = v.rounded() }
        if let v = parsed.altitudeFt { p.cruiseAltitudeFt = v.rounded() }
        plan = p
    }

    /// Points from files and saved plans can be typed later on, also without a connection.
    func remember(_ waypoints: [Waypoint]) {
        let new = waypoints.filter { w in
            (w.kind == .fix || w.kind == .navaid) && w.name != OldFixes.label && !index.waypoints(ident: w.ident).contains { $0.name != OldFixes.label && Geo.distance($0.coordinate, w.coordinate) < 3 }
        }
        guard !new.isEmpty else { return }
        remembered += new
        index.remember(new)
        Storage.save(remembered, "points.json")
    }

    func append(_ w: Waypoint) {
        var w = w
        w.id = UUID()
        plan.waypoints.append(w)
    }

    /// Flies straight to a point. Points outside the plan become the active leg from here on.
    func directTo(_ w: Waypoint) {
        if let i = plan.waypoints.firstIndex(where: { $0.id == w.id || ($0.ident == w.ident && Geo.distance($0.coordinate, w.coordinate) < 1) }) {
            navigator.direct(to: i, from: fix?.coordinate)
        } else {
            var target = w
            target.id = UUID()
            if plan.waypoints.isEmpty || !plan.isFlyable {
                if let c = fix?.coordinate, plan.waypoints.isEmpty {
                    plan.waypoints = [Waypoint(kind: .map, ident: "PPOS", coordinate: c), target]
                } else { plan.waypoints.append(target) }
                navigator.direct(to: plan.waypoints.count - 1, from: fix?.coordinate)
            } else {
                let i = min(navigator.target, plan.waypoints.count - 1)
                plan.waypoints.insert(target, at: i)
                navigator.direct(to: i, from: fix?.coordinate)
            }
        }
        storeFlight()
        tab = .map
    }

    var progress: RouteProgress? { fix.flatMap { RouteProgress(fix: $0, plan: plan, navigator: navigator) } }

    // MARK: Change of route in flight

    var isRecording: Bool { recording != nil }

    /// The present position, or the last one known when GPS is lost.
    var lastFix: Fix? { fix ?? recording?.points.last }

    func preview(_ waypoints: [Waypoint], name: String = "", unknown: [String] = []) {
        guard let route = NewRoute(name: name, waypoints: waypoints, fix: lastFix) else { return }
        unknownPoints = unknown
        newRoute = route
        tab = .map
    }

    /// Values to the destination, for the new route while one is shown, else for the present one.
    func values(for route: NewRoute?) -> FlightSnapshot {
        var s = snapshot
        guard let f = lastFix else { return s }
        s.fix = f
        s.progress = route.map { $0.progress(fix: f, plan: plan) } ?? RouteProgress(fix: f, plan: plan, navigator: navigator)
        return s
    }

    private var flight: RunningFlight? {
        guard let recording, let takeoff else { return nil }
        return RunningFlight(log: recording, takeoff: takeoff, fuel: fuel, navigator: navigator, detector: detector, plan: plan)
    }

    func useNewRoute() {
        guard let route = newRoute, var changed = flight else { return newRoute = nil }
        let before = changed
        changed.change(to: route, position: lastFix?.coordinate, at: simulator == nil ? Date() : lastFix?.time ?? Date())
        newRoute = nil
        use(changed)
        beforeChange = before
        Task {
            try? await Task.sleep(for: .seconds(15))
            if beforeChange?.log.routeChanges == before.log.routeChanges { beforeChange = nil }
        }
    }

    func undoRouteChange() {
        guard let before = beforeChange, var changed = flight else { return beforeChange = nil }
        changed.undo(to: before)
        use(changed)
        beforeChange = nil
    }

    private func use(_ changed: RunningFlight) {
        if let p = changed.plan { plan = p }
        navigator = changed.navigator
        recording = changed.log
        storeFlight()
        guard simulator != nil, let f = fix else { return }
        let rest = plan.remaining(from: f, target: navigator.target)
        guard let r = try? PlanCalculator.compute(rest, aircraft: currentAircraft ?? Aircraft()) else { return }
        simulator = FlightSimulator(plan: rest, result: r)
        simulationStart = f.time
        simulatedMinute = 0
        simulationTick = Date()
    }

    // MARK: Position

    var positionState: PositionState {
        if simulator != nil { return .simulated }
        if !isReceiverPosition, location.authorization == .denied || location.authorization == .restricted { return .denied }
        guard let fix else { return location.authorization == .notDetermined ? .off : .searching }
        if now.timeIntervalSince(fix.time) > 5 { return .stale }
        return fix.horizontalAccuracyM > 50 || fix.verticalAccuracyM < 0 || fix.verticalAccuracyM > 50 ? .poor : .good
    }

    /// The last position came from Wi-Fi, as on an iPad without GPS. That is a gap in equipment, not a lost signal.
    var hasOnlyRoughPosition: Bool { fix.map { $0.horizontalAccuracyM > 50 || $0.verticalAccuracyM < 0 } ?? false }

    var isPositionUsable: Bool { positionState == .good || positionState == .simulated }

    var snapshot: FlightSnapshot {
        var s = FlightSnapshot(now: simulator == nil ? now : fix?.time ?? now)
        if positionState != .stale {
            s.fix = fix
            s.progress = progress
            s.verticalSpeed = verticalSpeed
            s.terrainFt = fix.flatMap { terrain.elevationFt($0.coordinate) }
        }
        s.magneticHeading = simulator == nil ? location.magneticHeading : nil
        s.fuelRemaining = fuel?.remaining ?? (plan.blockFuel > 0 ? plan.blockFuel : nil)
        s.fuelUnit = currentAircraft?.fuel.unit ?? .liters
        s.cruiseFlow = currentAircraft?.performance.cruise.flow ?? 0
        s.takeoff = takeoff
        s.departureZone = plan.waypoints.first.flatMap(zone)
        s.destinationZone = plan.waypoints.last.flatMap(zone)
        return s
    }

    @ObservationIgnored private var zones: [Waypoint: TimeZone?] = [:]
    /// Looking up the country takes a while, so every point is only looked up once.
    private func zone(_ w: Waypoint) -> TimeZone? {
        if let known = zones[w] { return known }
        guard !world.countries.isEmpty else { return nil }
        let zone = world.zones.zone(ident: w.kind == .airport ? w.ident : nil, country: country(at: w.coordinate)?.id)
        zones[w] = .some(zone)
        return zone
    }

    /// Fuel at the destination would be below the reserve.
    var isFuelLow: Bool {
        guard let a = currentAircraft else { return false }
        if takeoff != nil, case .fuel(let left, _)? = snapshot.value(.fuelAtDestination) {
            return left < a.fuel.reserveMinutes / 60 * a.performance.cruise.flow
        }
        return plan.blockFuel > 0 && result.map { !$0.isFuelSufficient } == true
    }

    private func tick() {
        now = Date()
        if (fix?.groundSpeed ?? 0) > 3 { power.noteUse() }
        power.update()
        power.keepScreenOn(isFlying: takeoff != nil || simulator != nil)
        if let simulator {
            simulatedMinute = min(simulator.duration, simulatedMinute + now.timeIntervalSince(simulationTick) / 60 * simulationSpeed)
            simulationTick = now
            if let f = simulator.fix(at: simulatedMinute, start: simulationStart) { process(f) }
        }
        updateTraffic()
        if positionState == .stale { terrainAlert = .none; isTerrainMissing = false; verticalSpeed = nil }
    }

    private func receive(_ f: Fix) {
        guard simulator == nil else { return }
        // A Wi-Fi iPad has no GPS and only knows its rough position. The receiver is better then.
        if isReceiverPosition, !Self.isPrecise(f), let fix, now.timeIntervalSince(fix.time) < 5 { return }
        isReceiverPosition = false
        process(f)
    }

    private func receiveExternal(_ f: Fix) {
        guard simulator == nil else { return }
        if let own = location.fix, Self.isPrecise(own), now.timeIntervalSince(own.time) < 5 { return }
        isReceiverPosition = true
        process(f)
    }

    private static func isPrecise(_ f: Fix) -> Bool { f.horizontalAccuracyM <= 50 && (0...50).contains(f.verticalAccuracyM) }

    private func updateTraffic() {
        // Real traffic has nothing to do with a simulated position.
        guard receiver.isOn, simulator == nil || Demo.isOn else {
            if !traffic.isEmpty { traffic = [] }
            return
        }
        let before = traffic.first?.threat ?? Traffic.Threat.none
        traffic = receiver.traffic(around: isPositionUsable ? fix?.coordinate : nil, ownAddress: currentAircraft?.identity.modeSAddress, now: now)
        if let top = traffic.first?.threat, top == .close, before < .close { UINotificationFeedbackGenerator().notificationOccurred(.error) }
    }

    /// Traffic was shown before and is missing now.
    var isReceiverLost: Bool { receiver.isOn && receiver.lastMessage != nil && !receiver.isConnected(now) }

    /// Attitude from the receiver, else from the device sensors.
    var attitude: Attitude? { receiver.attitude(Date()) ?? location.attitude }
    var hasReceiverAttitude: Bool { receiver.attitude(now) != nil }

    private func process(_ f: Fix) {
        if let last = fix {
            let dt = f.time.timeIntervalSince(last.time)
            if dt > 0, dt < 30 {
                let raw = (f.altitudeFt - last.altitudeFt) / dt * 60
                verticalSpeed = verticalSpeed.map { $0 + (raw - $0) * min(1, dt * 0.3) } ?? raw
            } else if dt != 0 { verticalSpeed = nil }
        }
        fix = f
        navigator.update(f, waypoints: plan.waypoints)
        if simulator == nil {
            location.updateLevel(f, verticalSpeed: verticalSpeed)
            smoother.update(fix: f, verticalSpeed: verticalSpeed, at: Date())
        }
        if let bank = simulator == nil ? attitude?.bank : nil { isAttitudePlausible = monitor.isPlausible(fix: f, bank: bank) }
        switch detector.update(f) {
        case .takeoff:
            navigator.depart(from: f.coordinate, waypoints: plan.waypoints)
            beginFlight(f)
        case .landing: endFlight()
        case nil: break
        }
        if let a = currentAircraft { fuel?.update(f, performance: a.performance) }
        if recording != nil, recording?.points.last.map({ f.time.timeIntervalSince($0.time) >= 2 }) ?? true { recording?.points.append(f) }
        saveFlight(f)
        updateTerrainAlert(f)
    }

    private func updateTerrainAlert(_ f: Fix) {
        guard isPositionUsable else { terrainAlert = .none; isTerrainMissing = false; return }
        if alertCenter.map({ Geo.distance($0, f.coordinate) > 5 }) ?? true {
            alertCenter = f.coordinate
            let box = BoundingBox(around: f.coordinate, radiusNM: 12)
            alertAirports = (downloads.countries.flatMap { $0.airports.map(\.coordinate) }
                + world.waypoints.lazy.filter { $0.kind == .airport }.map(\.coordinate)).filter(box.contains)
            terrain.prefetch(around: f.coordinate, radiusNM: 25)
        }
        let new = TerrainAlert.evaluate(fix: f, verticalSpeed: verticalSpeed ?? 0, airports: alertAirports) { terrain.elevationFt($0) }
        if new > terrainAlert { UINotificationFeedbackGenerator().notificationOccurred(new == .warning ? .error : .warning) }
        terrainAlert = new
        let ahead = [0, 1, 2.5].map { Geo.destination(f.coordinate, bearing: f.track ?? 0, distance: $0) }
        let missing = ahead.contains { terrain.elevationFt($0) == nil }
        if missing != isTerrainMissing { isTerrainMissing = missing }
    }

    // MARK: Flight and log

    private func beginFlight(_ f: Fix) {
        takeoff = f.time
        fuel = plan.blockFuel > 0 ? FuelEstimator(block: plan.blockFuel, taxi: currentAircraft?.fuel.taxi ?? 0) : nil
        recording = TrackLog(title: plan.title, aircraft: currentAircraft?.identity.registration ?? "", points: [f], departure: plan.waypoints.first?.ident)
        if simulator == nil { location.setBackground(true) }
    }

    private nonisolated static let runningFile = "flight.json"
    /// Writes one after the other, so an older state never replaces a newer one.
    private nonisolated static let writer = DispatchQueue(label: "flight", qos: .utility)

    /// An empty battery or a crash must not cost more than half a minute of the record.
    private func saveFlight(_ f: Fix) {
        guard f.time.timeIntervalSince(flightSaved) > 30 else { return }
        flightSaved = f.time
        storeFlight()
    }

    private func storeFlight() {
        guard simulator == nil, !Demo.isOn, let flight else { return }
        Self.writer.async { Storage.save(flight, Self.runningFile) }
    }

    /// Goes on with a flight that was interrupted a short time ago. An older one moves to the log.
    private func resumeFlight() {
        guard recording == nil, let flight = Storage.load(RunningFlight.self, Self.runningFile) else { return }
        if flight.canResume(at: Date()) {
            if let p = flight.plan, p.waypoints != plan.waypoints { plan = p }
            recording = flight.log
            takeoff = flight.takeoff
            fuel = flight.fuel
            navigator = flight.navigator
            if let end = flight.log.end, Date().timeIntervalSince(end) > 600 { navigator.rejoin() }
            detector = flight.detector
            location.setBackground(true)
        } else {
            if flight.log.duration > 60 {
                logs.insert(flight.log, at: 0)
                Storage.save(flight.log, "logs/\(flight.log.id.uuidString).json")
            }
            Storage.delete(Self.runningFile)
        }
    }

    /// Simulated flights are never saved to the log.
    private func endFlight() {
        newRoute = nil
        beforeChange = nil
        if simulator == nil, !Demo.isOn { Self.writer.async { Storage.delete(Self.runningFile) } }
        recording?.trimAfterGap()
        if simulator == nil, let log = recording, log.duration > 60 {
            logs.insert(log, at: 0)
            Task.detached { Storage.save(log, "logs/\(log.id.uuidString).json") }
        }
        recording = nil
        location.setBackground(false)
    }

    func stopRecording() {
        endFlight()
        takeoff = nil
        fuel = nil
        detector = FlightDetector()
    }

    func deleteLogs(_ ids: Set<UUID>) {
        logs.removeAll { ids.contains($0.id) }
        ids.forEach { Storage.delete("logs/\($0.uuidString).json") }
    }

    nonisolated private static func loadLogs() -> [TrackLog] {
        let files = (try? FileManager.default.contentsOfDirectory(at: Storage.folder("logs"), includingPropertiesForKeys: nil)) ?? []
        return files.compactMap { Storage.load(TrackLog.self, "logs/" + $0.lastPathComponent) }
            .sorted { ($0.start ?? .distantPast) > ($1.start ?? .distantPast) }
    }

    // MARK: Simulation

    func startSimulation(at minute: Double = 0) {
        guard let result else { return }
        if simulator == nil { stopRecording() }
        fix = nil
        verticalSpeed = nil
        navigator.reset()
        simulator = FlightSimulator(plan: plan, result: result)
        simulatedMinute = 0
        simulationStart = Date().addingTimeInterval(-minute * 60)
        // Replay the part before `minute` so fuel, log and sequencing match.
        var m = 0.0
        while m < minute, let f = simulator?.fix(at: m, start: simulationStart) {
            process(f)
            m += 1 / 12
        }
        simulatedMinute = minute
        simulationTick = Date()
        tick()
    }

    /// Sends the simulated flight once per second like a GPS, late and with errors. Only for tests with `-live YES`.
    fileprivate func replayAsGPS() {
        guard let source = simulator else { return }
        let begin = Date(), first = simulatedMinute
        stopSimulation()
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                let now = Date(), late = Double.random(in: 0.1...0.4)
                guard let self, var f = source.fix(at: first + (now.timeIntervalSince(begin) - late) / 60, start: begin) else { return }
                f.time = now.addingTimeInterval(-late)
                f.coordinate = Geo.destination(f.coordinate, bearing: .random(in: 0..<360), distance: 0.002)
                f.altitudeFt += .random(in: -6...6)
                self.receive(f)
            }
        }
    }

    func stopSimulation() {
        newRoute = nil
        beforeChange = nil
        simulator = nil
        recording = nil
        takeoff = nil
        fuel = nil
        detector = FlightDetector()
        smoother = ViewSmoother()
        fix = location.fix
        if let fix { smoother.update(fix: fix, verticalSpeed: nil, at: Date()) }
        verticalSpeed = nil
        terrainAlert = .none
        isTerrainMissing = false
        navigator.reset()
    }

    /// Smooth viewpoint for the 3D display between position updates.
    struct Viewpoint {
        var fix: Fix
        var attitude: Attitude?
        /// Degrees true. The track while moving, else the direction in which the device looks.
        var direction: Double?
        var isTrack: Bool
        var variation: Double
    }

    func viewpoint(at date: Date) -> Viewpoint? {
        if let simulator {
            let minute = min(simulator.duration, simulatedMinute + date.timeIntervalSince(simulationTick) / 60 * simulationSpeed)
            guard let f = simulator.fix(at: minute, start: simulationStart) else { return nil }
            return Viewpoint(fix: f, attitude: simulator.attitude(at: minute), direction: f.track, isTrack: true, variation: variation(at: f))
        }
        guard fix != nil, let f = smoother.fix(at: date) else { return nil }
        let variation = variation(at: f), look = location.look.map { Geo.normalize($0 + variation) }
        return Viewpoint(fix: f, attitude: attitude, direction: f.track ?? look, isTrack: f.track != nil, variation: variation)
    }

    /// The magnetic model is too slow for every frame and hardly changes within a few miles.
    private func variation(at f: Fix) -> Double {
        if let v = variationSample, Geo.distance(v.coordinate, f.coordinate) < 5 { return v.value }
        let value = MagneticModel.declination(at: f.coordinate, date: f.time)
        variationSample = (f.coordinate, value)
        return value
    }

    // MARK: Navigation data

    func rebuildIndex() { Task { await buildIndex() } }

    private func buildIndex() async {
        let waypoints = world.waypoints, countries = downloads.countries, points = remembered, old = oldFixes.fixes
        index = await Task.detached { NavIndex(world: waypoints, countries: countries, remembered: points, old: old) }.value
        for p in savedPlans { remember(p.waypoints) }
        alertCenter = nil
        mapDataVersion += 1
    }

    func airport(_ w: Waypoint) -> Airport? {
        downloads.countries.lazy.flatMap(\.airports).first { $0.icao == w.ident || ($0.name == w.ident && Geo.distance($0.coordinate, w.coordinate) < 1) }
    }

    /// Runways from openAIP, else from the bundled list.
    func runways(_ w: Waypoint) -> (list: [Runway], source: String) {
        if let list = airport(w)?.runways, !list.isEmpty { return (list, "openAIP") }
        return ((world.runwayLines[Substring(w.ident)] ?? []).flatMap(RunwayStrip.bundled), "OurAirports")
    }

    func country(at c: Coordinate) -> WorldData.Country? { world.countries.first { $0.contains(c) } }

    /// Countries along the route without a downloaded map.
    var missingCountries: [WorldData.Country] { routeCountries.filter { downloads.records[$0.id]?.hasMap != true } }

    private var routeCountries: [WorldData.Country] {
        var out: [WorldData.Country] = []
        for (a, b) in zip(plan.waypoints, plan.waypoints.dropFirst()) {
            for c in Geo.path(a.coordinate, b.coordinate, stepNM: 40) {
                if let country = country(at: c), !out.contains(where: { $0.id == country.id }) { out.append(country) }
            }
        }
        return out
    }

    var briefingAirports: [Waypoint] {
        var seen = Set<String>()
        return plan.waypoints.filter { $0.kind == .airport && seen.insert($0.ident).inserted }
    }

    /// Period NOTAMs are checked for: two hours around the planned flight.
    var briefingWindow: (from: Date, to: Date) {
        let start = max(plan.departureTime, Date().addingTimeInterval(-7200))
        return (start.addingTimeInterval(-3600), start.addingTimeInterval((result?.minutes ?? 0) * 60 + 7200))
    }

    // MARK: Offline

    /// What is on the device for this flight.
    struct OfflineState {
        var missingCountries: [WorldData.Country] = []
        var isLoadingCountries = false
        /// Airspaces, frequencies and navaids of every country on the route.
        var hasNavData = false
        /// Oldest weather and NOTAM lookup over all airports, nil when one was never loaded.
        var weather: Date?, notams: Date?
        var charts = false
    }

    var offlineState: OfflineState {
        let airports = briefingAirports.map(\.ident)
        func oldest(_ dates: [Date?]) -> Date? { dates.contains { $0 == nil } ? nil : dates.compactMap { $0 }.min() }
        return OfflineState(missingCountries: missingCountries, isLoadingCountries: !downloads.jobs.isEmpty,
                            hasNavData: routeCountries.allSatisfy { downloads.records[$0.id]?.hasNavData == true },
                            weather: airports.allSatisfy { weather.report(for: $0) != nil } ? weather.updated : nil,
                            notams: oldest(airports.map { notams.entries[$0]?.updated }), charts: airports.allSatisfy(charts.isComplete))
    }

    /// Elevation tiles within 15 NM of the route that are not on the device, nil before the first check.
    private(set) var missingTerrain: [TileID]?

    func checkTerrain() async {
        let route = plan.waypoints.map(\.coordinate)
        missingTerrain = await Task.detached {
            Terrain.tiles(along: route, radiusNM: 15).filter { !FileManager.default.fileExists(atPath: TerrainStore.file($0, in: TerrainStore.folder).path) }
        }.value
    }

    /// Loads everything this flight needs, so the briefing works in the air.
    func prepareOffline() async {
        for c in missingCountries where downloads.jobs[c.id] == nil { downloads.start(c) }
        await checkTerrain()
        try? await DownloadManager.loadTerrain(missingTerrain ?? [])
        await checkTerrain()
        await refreshBriefing()
        guard notams.hasLogin else { return }
        for a in briefingAirports { await charts.downloadAll(a.ident, login: notams) }
    }

    func refreshBriefing(_ extra: [Waypoint] = []) async {
        let airports = briefingAirports + extra, window = briefingWindow
        async let w: Void = weather.refresh(airports)
        async let n: Void = notams.refresh(airports.map(\.ident), from: window.from, to: window.to)
        _ = await (w, n)
    }
}

/// Launch arguments used by the UI tests. They fly a simulated route over real terrain.
@MainActor
enum Demo {
    static let isOn = Storage.isDemo
    /// Sheet to open right away, because a screenshot taken over USB cannot tap.
    static var sheet: String? { isOn ? UserDefaults.standard.string(forKey: "sheet") : nil }

    /// Stops the split screen animation half way for a picture.
    static var splitProgress: Double? { isOn && UserDefaults.standard.object(forKey: "splitAt") != nil ? UserDefaults.standard.double(forKey: "splitAt") : nil }

    static func apply(to model: AppModel) {
        var a = Aircraft()
        a.identity.registration = "D-XMPL"
        a.identity.icaoType = "C172"
        a.identity.model = "Demo"
        a.identity.colors = "White, blue stripe"
        a.identity.homeBase = "EDDS"
        a.equipment.comNav = "SDFG"
        a.equipment.transponder = "S"
        a.performance.cruiseTas = 115
        a.performance.ceilingFt = 14000
        a.performance.climb.iasKt = 78
        a.performance.climb.rateFpm = 600
        a.performance.climb.flow = 48
        a.performance.cruise.flow = 34
        a.performance.descent.rateFpm = 500
        a.performance.descent.flow = 24
        a.fuel.usable = 201
        a.fuel.taxi = 4
        a.fuel.reserveMinutes = 45
        a.safety.radio.elt = true
        // Round example numbers, not those of a real aircraft.
        var b = WeightBalance()
        b.emptyMass = 760; b.emptyArm = 1.0
        b.maxTakeoffMass = 1110
        b.fuelArm = 1.2
        b.stations = [.init(name: L("wb_demo_front"), arm: 0.95), .init(name: L("wb_demo_rear"), arm: 1.85), .init(name: L("wb_demo_bags"), arm: 2.4, maximum: 54)]
        b.envelope = [.init(arm: 0.89, mass: 700), .init(arm: 0.89, mass: 890), .init(arm: 1.0, mass: 1110), .init(arm: 1.2, mass: 1110), .init(arm: 1.2, mass: 700)]
        a.balance = b
        a.safety.other.extinguisher = true
        model.aircraft = [a]
        model.selectedAircraftID = a.id
        model.savedPlans = []
        model.fields = AppModel.defaultFields
        var p = FlightPlan(departureTime: AppModel.nextQuarterHour)
        p.cruiseAltitudeFt = 9500
        p.windFrom = 280
        p.windSpeed = 14
        p.blockFuel = UserDefaults.standard.object(forKey: "fuel") == nil ? 120 : UserDefaults.standard.double(forKey: "fuel")
        p.loads = [UserDefaults.standard.object(forKey: "front") == nil ? 155 : UserDefaults.standard.double(forKey: "front"), 0, 12]
        model.plan = p
        if UserDefaults.standard.string(forKey: "route") != "" { _ = model.applyRoute(UserDefaults.standard.string(forKey: "route") ?? "EDDS KPT LOWI") }
        if let tab = UserDefaults.standard.string(forKey: "tab").flatMap(AppTab.init(rawValue:)) { model.tab = tab }
        let minute = UserDefaults.standard.double(forKey: "minute")
        if minute > 0 { model.startSimulation(at: minute) }
        if UserDefaults.standard.bool(forKey: "live") { model.replayAsGPS() }
        model.usesReceiver = UserDefaults.standard.bool(forKey: "traffic")
        model.overlays.overlays.forEach(model.overlays.delete)
        if let chart = UserDefaults.standard.string(forKey: "overlay") { Task { await model.overlays.add(URL(fileURLWithPath: chart)) } }
        if model.usesReceiver { DemoReceiver.start(around: model) }
        model.logs = UserDefaults.standard.bool(forKey: "log") ? [demoLog(model)] : []
    }

    private static func demoLog(_ model: AppModel) -> TrackLog {
        var log = TrackLog(title: "SIM " + model.plan.title, aircraft: "D-XMPL")
        guard let r = model.result else { return log }
        let s = FlightSimulator(plan: model.plan, result: r), start = Date().addingTimeInterval(-7200)
        log.points = stride(from: 0, to: s.duration, by: 0.1).compactMap { s.fix(at: $0, start: start) }
        return log
    }
}

/// Sends made-up aircraft through the network port, like a real receiver would. Only used by the UI tests.
@MainActor
private enum DemoReceiver {
    static func start(around model: AppModel) {
        let fd = socket(AF_INET, SOCK_DGRAM, 0)
        guard fd >= 0 else { return }
        var to = sockaddr_in()
        to.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        to.sin_family = sa_family_t(AF_INET)
        to.sin_port = GDL90.port.bigEndian
        to.sin_addr.s_addr = inet_addr("127.0.0.1")
        let address = to
        // Bearing from the own track, distance, height difference, track, climb.
        let others: [(Double, Double, Double, Double?, Double)] = [(35, 0.8, 300, 300, 0), (-50, 2.6, -700, 60, 640), (-15, 9, 2200, 180, 0), (80, 14, -3000, nil, -700)]
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            MainActor.assumeIsolated {
                guard let own = model.fix else { return }
                let track = own.track ?? 0
                var messages: [GDL90.Message] = [.heartbeat(gpsValid: true), .device(name: "Demo", altitudeIsMSL: true),
                    .ownship(.init(address: 0xF00000, coordinate: own.coordinate, pressureAltitudeFt: own.altitudeFt, track: track, groundSpeed: own.groundSpeed))]
                for (i, o) in others.enumerated() {
                    messages.append(.traffic(.init(address: 0xF00001 + UInt32(i), coordinate: Geo.destination(own.coordinate, bearing: Geo.normalize(track + o.0), distance: o.1),
                                                   pressureAltitudeFt: own.altitudeFt + o.2, track: o.3, groundSpeed: 110, verticalSpeed: o.4, callsign: "DEMO\(i + 1)")))
                }
                for m in messages {
                    let data = GDL90.encode(m)
                    _ = data.withUnsafeBytes { bytes in
                        withUnsafePointer(to: address) { p in
                            p.withMemoryRebound(to: sockaddr.self, capacity: 1) { sendto(fd, bytes.baseAddress, bytes.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
                        }
                    }
                }
            }
        }
    }
}
