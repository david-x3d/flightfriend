import Foundation

public struct WindSolution: Equatable, Sendable {
    /// Degrees to steer right (+) or left (-) of the course.
    public let correction: Double
    public let groundSpeed: Double
}

public enum Wind {
    /// Nil when the wind is too strong to hold the course.
    public static func solve(course: Double, tas: Double, windFrom: Double, windSpeed: Double) -> WindSolution? {
        guard tas > 0 else { return nil }
        let angle = (windFrom - course) * .pi / 180
        let ratio = windSpeed * sin(angle) / tas
        guard abs(ratio) < 1 else { return nil }
        let wca = asin(ratio)
        let gs = tas * cos(wca) - windSpeed * cos(angle)
        guard gs > 1 else { return nil }
        return WindSolution(correction: wca * 180 / .pi, groundSpeed: gs)
    }

    /// Headwind (+) or tailwind (-), and crosswind from the right (+) or left (-). Both directions true.
    public static func components(heading: Double, windFrom: Double, windSpeed: Double) -> (head: Double, cross: Double) {
        let a = (windFrom - heading) * .pi / 180
        return (windSpeed * cos(a), windSpeed * sin(a))
    }
}
