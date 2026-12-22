import XCTest
@testable import FlightCore

/// Flies the pilot's first route in the simulator and changes the route after 1 h and after 2.5 h.
/// The loop does the same steps as the app does for every position.
final class RouteChangeTests: XCTestCase {
    private struct Flight {
        var state: RunningFlight
        var simulator: FlightSimulator
        var start: Date
        let aircraft: Aircraft
        var last: Fix { state.log.points.last! }
        var progress: RouteProgress { RouteProgress(fix: last, plan: state.plan!, navigator: state.navigator)! }
        var flown: TimeInterval { last.time.timeIntervalSince(state.takeoff) }

        mutating func fly(until minute: Double) {
            while flown < minute * 60 - 1 {
                let f = simulator.fix(at: (flown + 5 + state.takeoff.timeIntervalSince(start)) / 60, start: start)!
                state.navigator.update(position: f.coordinate, waypoints: state.plan!.waypoints)
                _ = state.detector.update(f)
                state.fuel?.update(f, performance: aircraft.performance)
                state.log.points.append(f)
            }
        }

        /// The simulator goes on from the present position, as in the app.
        mutating func replan() {
            let rest = state.plan!.remaining(from: last, target: state.navigator.target)
            simulator = FlightSimulator(plan: rest, result: try! PlanCalculator.compute(rest, aircraft: aircraft))
            start = last.time
        }

        mutating func change(_ text: String) -> RunningFlight {
            let before = state, points = RouteParser.parse(text, lookup: RoutePointTests.index, near: last.coordinate).waypoints
            state.change(to: NewRoute(waypoints: points, fix: last)!, position: last.coordinate, at: last.time)
            replan()
            return before
        }
    }

    private func flight() throws -> Flight {
        var a = sampleAircraft()
        a.performance.cruiseTas = 180; a.fuel.usable = 700; a.performance.cruise.flow = 50
        var plan = FlightPlan(departureTime: Date(timeIntervalSince1970: 1_800_000_000))
        plan.waypoints = RouteParser.parse(RoutePointTests.routes[0].0, lookup: RoutePointTests.index).waypoints
        plan.cruiseAltitudeFt = 9000; plan.blockFuel = 650; plan.loads = [160, 0, 20]; plan.windFrom = 300; plan.windSpeed = 12
        let s = FlightSimulator(plan: plan, result: try PlanCalculator.compute(plan, aircraft: a)), f = s.fix(at: 0, start: plan.departureTime)!
        var fuel = FuelEstimator(block: 650, taxi: 4), detector = FlightDetector()
        fuel.update(f, performance: a.performance)
        _ = detector.update(f)
        let log = TrackLog(title: plan.title, aircraft: "D-XMPL", points: [f], departure: "EDDK")
        return Flight(state: RunningFlight(log: log, takeoff: f.time, fuel: fuel, navigator: Navigator(), detector: detector, plan: plan), simulator: s, start: f.time, aircraft: a)
    }

    func testTwoChangesKeepTheFlightAndRecomputeTheRest() throws {
        var flown = try flight()
        let plan = flown.state.plan!
        flown.fly(until: 60)
        XCTAssertTrue(flown.state.detector.isFlying)

        for (minute, route) in [(60.0, RoutePointTests.routes[1].0), (150, RoutePointTests.routes[2].0)] {
            flown.fly(until: minute)
            let before = flown, rest = flown.progress.destination.distance
            _ = flown.change(route)
            // Nothing that was flown may change.
            XCTAssertEqual(flown.state.takeoff, before.state.takeoff)
            XCTAssertEqual(flown.flown, before.flown)
            XCTAssertEqual(flown.state.log.points, before.state.log.points)
            XCTAssertEqual(flown.state.log.distance, before.state.log.distance)
            XCTAssertEqual(flown.state.log.id, before.state.log.id)
            XCTAssertEqual(flown.state.fuel, before.state.fuel)
            // Neither may the rest of the plan.
            var p = flown.state.plan!
            p.waypoints = plan.waypoints; p.name = plan.name
            XCTAssertEqual(p, plan)
            // Values to the destination are new and start here, not at the departure.
            let w = flown.state.plan!.waypoints, target = flown.state.navigator.target
            var expected = Geo.distance(flown.last.coordinate, w[target].coordinate)
            for (a, b) in zip(w[target...], w[target...].dropFirst()) { expected += Geo.distance(a.coordinate, b.coordinate) }
            XCTAssertEqual(flown.progress.destination.distance, expected, accuracy: 0.001)
            XCTAssertNotEqual(flown.progress.destination.distance, rest, accuracy: 0.1)
            XCTAssertEqual(flown.progress.next.ident, w[target].ident)
            XCTAssertLessThan(abs(Geo.difference(flown.progress.next.trueBearing, 220)), 60, w[target].ident)
            print("CHANGE at", minute, "next", w[target].ident, "rest", rest.rounded(), "->", expected.rounded(), "fuel", flown.state.fuel!.remaining.rounded())
        }
        let distance = flown.state.log.distance, fuel = flown.state.fuel!.remaining
        flown.fly(until: 240)
        // One record without a gap or a jump: 4 h at the planned pace, fuel burned for all of it.
        XCTAssertEqual(flown.state.log.duration, 4 * 3600, accuracy: 5)
        for (a, b) in zip(flown.state.log.points, flown.state.log.points.dropFirst()) {
            XCTAssertEqual(b.time.timeIntervalSince(a.time), 5, accuracy: 0.01)
            XCTAssertLessThan(Geo.distance(a.coordinate, b.coordinate), 0.4)
        }
        XCTAssertGreaterThan(flown.state.log.distance, distance + 200)
        XCTAssertEqual(fuel - flown.state.fuel!.remaining, 1.5 * 50, accuracy: 0.5)
        XCTAssertEqual(646 - flown.state.fuel!.remaining, 4 * 50, accuracy: 6)
        let changes = flown.state.log.routeChanges!
        XCTAssertEqual(changes.map { $0.time.timeIntervalSince(flown.state.takeoff) / 60 }.map { $0.rounded() }, [60, 150])
        XCTAssertEqual(changes[0].from, RoutePointTests.routes[0].0)
        XCTAssertEqual(changes[0].to, RoutePointTests.routes[1].0)
        XCTAssertEqual(changes[1].from, changes[0].to)
        XCTAssertEqual(changes[1].to, RoutePointTests.routes[2].0)
        XCTAssertEqual(flown.state.log.title, "EDDK – GCLP")
    }

    func testCancelAndUndo() throws {
        var flown = try flight()
        flown.fly(until: 60)
        // A preview alone changes nothing.
        let original = flown.state
        let points = RouteParser.parse(RoutePointTests.routes[1].0, lookup: RoutePointTests.index).waypoints
        XCTAssertNotNil(NewRoute(waypoints: points, fix: flown.last)?.progress(fix: flown.last, plan: flown.state.plan!))
        XCTAssertEqual(flown.state.plan, original.plan)
        XCTAssertEqual(flown.state.navigator, original.navigator)
        XCTAssertNil(flown.state.log.routeChanges)

        let before = flown.change("EDDK NVO LPMA")
        XCTAssertEqual(flown.state.log.title, "EDDK – LPMA")
        flown.fly(until: 61)
        let count = flown.state.log.points.count, fuel = flown.state.fuel
        flown.state.undo(to: before)
        XCTAssertEqual(flown.state.plan, original.plan)
        XCTAssertEqual(flown.state.navigator, original.navigator)
        XCTAssertNil(flown.state.log.routeChanges)
        XCTAssertEqual(flown.state.log.title, "EDDK – GCLP")
        // The minute flown in between is not lost.
        XCTAssertEqual(flown.state.log.points.count, count)
        XCTAssertEqual(flown.state.fuel, fuel)
    }

    func testRestartKeepsFlightAndNewRoute() throws {
        var flown = try flight()
        flown.fly(until: 60)
        _ = flown.change(RoutePointTests.routes[1].0)
        flown.fly(until: 70)
        let stored = try JSONDecoder().decode(RunningFlight.self, from: JSONEncoder().encode(flown.state))
        XCTAssertEqual(stored.plan, flown.state.plan)
        XCTAssertEqual(stored.navigator, flown.state.navigator)
        XCTAssertEqual(stored.log, flown.state.log)
        XCTAssertEqual(stored.fuel, flown.state.fuel)
        XCTAssertEqual(stored.takeoff, flown.state.takeoff)
        XCTAssertTrue(stored.canResume(at: flown.last.time.addingTimeInterval(3600)))
        XCTAssertFalse(stored.canResume(at: flown.last.time.addingTimeInterval(5 * 3600)))
        // Fuel for the time without the app is counted at the first new position.
        var fuel = stored.fuel!, later = flown.last
        later.time.addTimeInterval(3600)
        fuel.update(later, performance: flown.aircraft.performance)
        XCTAssertEqual(stored.fuel!.remaining - fuel.remaining, 50, accuracy: 0.01)
    }

    func testFilesFromOlderVersionsStillOpen() throws {
        let old = #"{"id":"6F9619FF-8B86-D011-B42D-00C04FC964FF","title":"A – B","aircraft":"D-XMPL","points":[]}"#
        XCTAssertNil(try JSONDecoder().decode(TrackLog.self, from: Data(old.utf8)).routeChanges)
        var state = try flight().state
        state.plan = nil
        XCTAssertNil(try JSONDecoder().decode(RunningFlight.self, from: JSONEncoder().encode(state)).plan)
    }

    func testLandingBeforeAReopenIsCutOff() throws {
        var log = try flight().state.log
        for i in 1...10 { var f = log.points[0]; f.time.addTimeInterval(Double(i) * 60); log.points.append(f) }
        var parked = log.points[0]
        parked.time.addTimeInterval(7200); parked.groundSpeed = 0
        log.points.append(parked)
        log.trimAfterGap()
        XCTAssertEqual(log.duration, 600)
    }

    func testNextWaypointSkipsWhatLiesBehind() {
        func point(_ name: String, _ lat: Double, _ lon: Double) -> Waypoint { Waypoint(kind: .fix, ident: name, coordinate: Coordinate(lat, lon)) }
        func fix(_ lat: Double, _ lon: Double, _ track: Double?) -> Fix {
            Fix(time: Date(), coordinate: Coordinate(lat, lon), altitudeFt: 5000, groundSpeed: 120, track: track, horizontalAccuracyM: 5, verticalAccuracyM: 5)
        }
        let south = [point("A", 52, 7), point("B", 51, 7), point("C", 50, 7), point("D", 49, 7)]
        func next(_ w: [Waypoint], _ f: Fix) -> String { let r = NewRoute(waypoints: w, fix: f)!; return r.waypoints[r.target].ident }
        XCTAssertEqual(next(south, fix(50.5, 7.1, 180)), "C")
        XCTAssertEqual(next(south, fix(50.05, 8.5, 180)), "D") // Nearly abeam C and far to the side.
        XCTAssertEqual(next(south, fix(49.5, 6.5, 180)), "D")
        XCTAssertEqual(next(south, fix(48.5, 7, 180)), "D") // Past the last one.
        XCTAssertEqual(next(south, fix(53, 7, 180)), "A") // The new route starts ahead.
        XCTAssertEqual(next(south, fix(52.02, 7, 180)), "B") // Just airborne.
        // Out and back over the same points: the direction of flight decides.
        let round = [point("A", 52, 7), point("B", 50, 7), point("A", 52, 7)]
        XCTAssertEqual(next(round, fix(51, 7, 180)), "B")
        XCTAssertEqual(next(round, fix(51, 7, 0)), "A")
        // A destination alone is flown direct.
        let direct = NewRoute(waypoints: [point("X", 40, 0)], fix: fix(50, 7, 180))!
        XCTAssertEqual(direct.waypoints.map(\.ident), ["PPOS", "X"])
        XCTAssertEqual(direct.target, 1)
        XCTAssertNil(NewRoute(waypoints: [point("X", 40, 0)], fix: nil))
        XCTAssertEqual(NewRoute(waypoints: south, fix: nil)?.target, 1)
    }

    func testSameNameNearestToTheAircraft() {
        // BAN exists in Spain, Syria, Tunisia and Congo.
        let r = RouteParser.parse("BAN", lookup: RoutePointTests.index, near: Coordinate(42, -2))
        XCTAssertEqual(r.waypoints[0].coordinate.latitude, 41.324, accuracy: 0.001)
        XCTAssertEqual(RouteParser.parse("BAN", lookup: RoutePointTests.index, near: Coordinate(35, 9)).waypoints[0].coordinate.latitude, 34.86, accuracy: 0.01)
    }
}
