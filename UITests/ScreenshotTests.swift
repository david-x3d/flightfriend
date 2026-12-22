import XCTest

/// Drives the real app on a simulated flight and saves what it shows.
/// Position is simulated; map, terrain and weather come from the live services.
final class ScreenshotTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() {
        continueAfterFailure = true
        XCUIDevice.shared.orientation = UIDevice.current.userInterfaceIdiom == .pad ? .landscapeLeft : .portrait
    }

    private func launch(_ arguments: [String: String], wait: TimeInterval, language: String = "de", region: String = "de_DE") {
        app.terminate()
        app.launchArguments = ["-demo", "-AppleLanguages", "(\(language))", "-AppleLocale", region] + arguments.flatMap { ["-" + $0.key, $0.value] }
        app.launch()
        Thread.sleep(forTimeInterval: wait)
    }

    /// Elevation tiles come from the network, so wait until the notice is gone.
    private func waitForTerrain() {
        _ = app.descendants(matching: .any)["Geländedaten fehlen, keine Warnung"].firstMatch.waitForNonExistence(timeout: 90)
        Thread.sleep(forTimeInterval: 6)
    }

    /// Slow simulators need far longer than a device to open a sheet.
    private func waitFor(_ text: String) {
        let found = app.descendants(matching: .any)[text].firstMatch.waitForExistence(timeout: 60)
        XCTAssertTrue(found, "\(text) did not appear\n" + (found ? "" : app.debugDescription))
        Thread.sleep(forTimeInterval: 3)
    }

    /// Lists create rows only when they come into view.
    private func scrollTo(_ button: String) -> XCUIElement {
        let e = app.buttons[button].firstMatch
        for _ in 0..<6 where !(e.exists && e.isHittable) { app.swipeUp(velocity: .slow) }
        return e
    }

    private func note(_ name: String, _ text: String) {
        guard let folder = ProcessInfo.processInfo.environment["SHOT_DIR"] else { return }
        try? text.write(toFile: folder + "/note-\(UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone")-\(name).txt", atomically: true, encoding: .utf8)
    }

    private func shot(_ name: String) {
        XCTAssertEqual(app.state, .runningForeground, name)
        guard let folder = ProcessInfo.processInfo.environment["SHOT_DIR"] else { return }
        let prefix = UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone"
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(prefix)-\(name).png"))
    }

    func testFlight() {
        launch(["tab": "map", "minute": "24"], wait: 25)
        waitForTerrain()
        shot("01-map")
        app.descendants(matching: .any)["field-groundSpeed"].firstMatch.tap()
        waitFor("Datenfeld wählen")
        shot("02-field-picker")
        launch(["tab": "vision", "minute": "51"], wait: 25)
        waitForTerrain()
        // The tiles are cached now; start again at the intended position.
        launch(["tab": "vision", "minute": "52"], wait: 15)
        waitForTerrain()
        shot("03-3d")
        launch(["tab": "vision", "minute": "0"], wait: 5)
        shot("04-3d-invalid")
    }

    func testPlanning() {
        launch(["tab": "plan", "page": "route", "route": ""], wait: 8)
        let field = app.descendants(matching: .any)["route-text"].firstMatch
        field.tap()
        field.typeText("edds, kpt qqqqq lowi")
        // Slow simulators still process keys after typeText returns.
        let typed = expectation(for: NSPredicate(format: "value ENDSWITH[c] 'lowi'"), evaluatedWith: field)
        wait(for: [typed], timeout: 20)
        app.buttons["route-apply"].tap()
        Thread.sleep(forTimeInterval: 2)
        shot("05-route")
        launch(["tab": "plan", "page": "legs"], wait: 6)
        shot("06-legs")
        launch(["tab": "plan", "page": "fuel", "fuel": "60"], wait: 6)
        shot("07-fuel")
        launch(["tab": "briefing"], wait: 14)
        shot("08-briefing")
        app.descendants(matching: .any)["airport-LOWI"].firstMatch.tap()
        Thread.sleep(forTimeInterval: 3)
        shot("09-airport")
    }

    /// The second language of the app, on the pages with the most text.
    func testEnglish() {
        for (name, arguments) in [("en-route", ["tab": "plan", "page": "route"]), ("en-fuel", ["tab": "plan", "page": "fuel", "fuel": "60"]), ("en-more", ["tab": "more"])] {
            launch(arguments, wait: 8, language: "en", region: "en_US")
            shot(name)
        }
    }

    /// Sheets opened from wide pages must use their own full width.
    func testSheets() {
        launch(["tab": "plan", "page": "route"], wait: 8)
        scrollTo("Wegpunkt hinzufügen").tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.tap()
        search.typeText("EDDL")
        let name = app.staticTexts["Düsseldorf Airport"].firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 20))
        Thread.sleep(forTimeInterval: 2)
        shot("14-search")
        launch(["tab": "plan", "page": "route"], wait: 6)
        scrollTo("Schreibweisen").tap()
        Thread.sleep(forTimeInterval: 5)
        shot("15-formats")
        launch(["tab": "more", "open": "aircraft"], wait: 6)
        app.descendants(matching: .any)["aircraft-edit"].firstMatch.tap()
        Thread.sleep(forTimeInterval: 5)
        shot("16-aircraft-editor")
    }

    func testMapPanel() {
        launch(["tab": "map", "minute": "24"], wait: 25)
        let map = app.descendants(matching: .any)["map"].firstMatch, panel = app.descendants(matching: .any)["Dieser Punkt"].firstMatch
        let point = app.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.45))
        // A busy simulator can miss a short hold, because the touch ends before the timer runs.
        point.press(forDuration: 4)
        let opened = panel.waitForExistence(timeout: 30)
        if !opened {
            var report = "map \(map.frame) app \(app.frame) point \(point.screenPoint)\n"
            point.tap()
            report += "opened by tap: \(panel.waitForExistence(timeout: 30))\n" + app.debugDescription
            note("map-point", report)
        }
        XCTAssertTrue(opened, "Holding the map opened nothing")
        Thread.sleep(forTimeInterval: 3)
        shot("18-map-point")
        launch(["tab": "more"], wait: 6)
        shot("19-more")
    }

    /// Demo aircraft arrive over UDP on the real receiver port. The chart is a generated MBTiles file.
    func testReceiver() {
        launch(["tab": "map", "minute": "24", "traffic": "YES"], wait: 25)
        waitForTerrain()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Verkehr'")).firstMatch.exists, "No traffic warning")
        shot("20-traffic")
        launch(["tab": "more", "open": "settings", "traffic": "YES"], wait: 8)
        XCTAssertTrue(app.descendants(matching: .any)["Verbunden mit Demo"].firstMatch.exists, "Receiver not connected")
        shot("21-receiver")
        guard let chart = ProcessInfo.processInfo.environment["CHART"] else { return }
        launch(["tab": "map", "minute": "24", "overlay": chart], wait: 25)
        shot("22-overlay")
    }

    func testBalance() {
        launch(["tab": "plan", "page": "balance"], wait: 6)
        shot("23-balance")
        launch(["tab": "plan", "page": "balance", "front": "330"], wait: 6)
        shot("24-balance-over")
    }

    func testMore() {
        for (i, name) in ["aircraft", "downloads", "settings"].enumerated() {
            launch(["tab": "more", "open": name], wait: 6)
            shot("\(10 + i)-\(name)")
        }
        launch(["tab": "more", "open": "logs", "log": "YES"], wait: 6)
        shot("17-logs")
        app.descendants(matching: .any)["log-card"].firstMatch.tap()
        Thread.sleep(forTimeInterval: 12)
        shot("13-log")
    }
}
