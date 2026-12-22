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

    @ObservationIgnored var onFix: ((Fix) -> Void)?
    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private let motion = CMMotionManager()
    @ObservationIgnored private var leveling = AutoLevel()
    @ObservationIgnored private var motionUsers = 0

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

    /// The 3D view can be on two pages. Motion stops when the last one is gone.
    func startMotion() {
        motionUsers += 1
        guard motion.isDeviceMotionAvailable, !motion.isDeviceMotionActive else { return }
        motion.deviceMotionUpdateInterval = 1 / 30
        motion.startDeviceMotionUpdates(to: .main) { [weak self] data, _ in
            guard let g = data?.gravity else { return }
            MainActor.assumeIsolated {
                guard let self else { return }
                self.attitude = self.leveling.update(gravity: SIMD3(g.x, g.y, g.z), screenUp: Self.screenUp, time: Date())
            }
        }
    }

    func stopMotion() {
        motionUsers = max(0, motionUsers - 1)
        if motionUsers == 0 { motion.stopDeviceMotionUpdates() }
    }

    /// GPS tells the level reference when the aircraft flies straight.
    func updateLevel(_ fix: Fix, verticalSpeed: Double?) { leveling.update(fix: fix, verticalSpeed: verticalSpeed) }

    /// Top edge of the interface in device axes.
    private static var screenUp: SIMD3<Double> {
        switch (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.interfaceOrientation {
        case .landscapeLeft: SIMD3(1, 0, 0)
        case .landscapeRight: SIMD3(-1, 0, 0)
        case .portraitUpsideDown: SIMD3(0, -1, 0)
        default: SIMD3(0, 1, 0)
        }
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
