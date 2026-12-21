import XCTest

/// Renders every design state to a PNG. The output folder comes from SHOT_DIR.
final class ScreenshotTests: XCTestCase {
    private struct Shot {
        let name: String, screen: String, phase: String
        var state = "", language = "de"
    }

    private let shots = [
        Shot(name: "01-aircraft-list", screen: "aircraft", phase: "unplanned"),
        Shot(name: "02-aircraft-add", screen: "aircraft", phase: "unplanned", state: "data"),
        Shot(name: "03-aircraft-safety-import", screen: "aircraft", phase: "unplanned", state: "safety"),
        Shot(name: "04-plan-empty-search", screen: "plan", phase: "unplanned"),
        Shot(name: "05-plan-finished", screen: "plan", phase: "planned"),
        Shot(name: "06-fuel-reserve-warning", screen: "fuel", phase: "planned", state: "low"),
        Shot(name: "07-weather", screen: "weather", phase: "planned"),
        Shot(name: "08-map-ground", screen: "map", phase: "planned"),
        Shot(name: "09-map-flight", screen: "map", phase: "airborne"),
        Shot(name: "10-map-flight-track-up", screen: "map", phase: "airborne", state: "trackup"),
        Shot(name: "11-vision-normal", screen: "vision", phase: "airborne"),
        Shot(name: "12-vision-terrain-warning", screen: "vision", phase: "airborne", state: "terrain"),
        Shot(name: "13-track-log", screen: "log", phase: "landed"),
        Shot(name: "14-settings", screen: "settings", phase: "planned"),
        Shot(name: "15-vision-invalid-en", screen: "vision", phase: "airborne", state: "invalid", language: "en"),
    ]

    // Split by flight phase so CI can set a matching status bar clock before each run.
    func testBeforeDeparture() throws { try render { $0.phase == "unplanned" || $0.phase == "planned" } }
    func testInFlight() throws { try render { $0.phase == "airborne" } }
    func testAfterLanding() throws { try render { $0.phase == "landed" } }

    private func render(_ include: (Shot) -> Bool) throws {
        let path = try XCTUnwrap(ProcessInfo.processInfo.environment["SHOT_DIR"])
        let folder = URL(fileURLWithPath: path)
        XCUIDevice.shared.orientation = .landscapeLeft
        for shot in shots where include(shot) {
            let app = XCUIApplication()
            app.launchArguments = [
                "-AppleLanguages", "(\(shot.language))",
                "-AppleLocale", shot.language == "de" ? "de_DE" : "en_US",
                "-screen", shot.screen, "-phase", shot.phase, "-state", shot.state,
            ]
            app.launchEnvironment["TZ"] = "Europe/Berlin"
            app.launch()
            XCTAssertTrue(app.wait(for: .runningForeground, timeout: 30))
            Thread.sleep(forTimeInterval: 3)
            let png = XCUIScreen.main.screenshot().pngRepresentation
            try png.write(to: folder.appendingPathComponent(shot.name + ".png"))
            app.terminate()
        }
    }
}
