import CoreLocation
import CoreMotion
import FlightCore
import Observation
import UIKit

/// GPS, compass and attitude from the device.
@MainActor @Observable
final class LocationService: NSObject, @preconcurrency CLLocationManagerDelegate {
    private(set) var fix: Fix?
    private(set) var magneticHeading: Double?
    private(set) var authorization: CLAuthorizationStatus = .notDetermined
    private(set) var attitude: Attitude?
    private(set) var isLevelSet = false

    @ObservationIgnored var onFix: ((Fix) -> Void)?
    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private let motion = CMMotionManager()
    @ObservationIgnored private var reference: AttitudeReference?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.activityType = .airborne
        manager.pausesLocationUpdatesAutomatically = false
        authorization = manager.authorizationStatus
    }

    func start() {
        if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() }
        manager.startUpdatingLocation()
        manager.startUpdatingHeading()
    }

    /// Keeps recording while the screen is locked. Only on during a flight, to save power.
    func setBackground(_ on: Bool) {
        manager.allowsBackgroundLocationUpdates = on
        manager.showsBackgroundLocationIndicator = on
    }

    func startMotion() {
        guard motion.isDeviceMotionAvailable, !motion.isDeviceMotionActive else { return }
        motion.deviceMotionUpdateInterval = 1 / 30
        motion.startDeviceMotionUpdates(to: .main) { [weak self] data, _ in
            guard let g = data?.gravity else { return }
            MainActor.assumeIsolated { self?.attitude = self?.reference?.attitude(gravity: SIMD3(g.x, g.y, g.z)) }
        }
    }

    func stopMotion() { motion.stopDeviceMotionUpdates() }

    /// Takes the present mounting position as wings level, nose level.
    func setLevel() {
        guard let g = motion.deviceMotion?.gravity else { return }
        let orientation = (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.interfaceOrientation
        let up: SIMD3<Double> = switch orientation {
        case .landscapeLeft: SIMD3(1, 0, 0)
        case .landscapeRight: SIMD3(-1, 0, 0)
        case .portraitUpsideDown: SIMD3(0, -1, 0)
        default: SIMD3(0, 1, 0)
        }
        reference = AttitudeReference(gravity: SIMD3(g.x, g.y, g.z), screenUp: up)
        isLevelSet = reference != nil
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        authorization = manager.authorizationStatus
        if authorization == .authorizedWhenInUse || authorization == .authorizedAlways { start() }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        for l in locations where l.horizontalAccuracy >= 0 {
            let knots = l.speed >= 0 ? l.speed * 1.943844 : nil
            let new = Fix(time: l.timestamp, coordinate: Coordinate(l.coordinate.latitude, l.coordinate.longitude), altitudeFt: l.altitude / 0.3048,
                          groundSpeed: knots, track: l.course >= 0 && (knots ?? 0) > 3 ? l.course : nil,
                          horizontalAccuracyM: l.horizontalAccuracy, verticalAccuracyM: l.verticalAccuracy)
            fix = new
            onFix?(new)
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateHeading heading: CLHeading) {
        magneticHeading = heading.headingAccuracy >= 0 && heading.headingAccuracy < 30 ? heading.magneticHeading : nil
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}
