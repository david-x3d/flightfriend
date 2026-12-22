import Observation
import UIKit

/// Battery and heat. Both end a flight with the app sooner than anything else.
@MainActor @Observable
final class PowerMonitor {
    /// 0...1, nil when unknown.
    private(set) var level: Double?
    private(set) var isCharging = false
    /// Less smooth and less sharp 3D view, fewer map frames.
    private(set) var isSaving = false
    var alwaysSaves = Storage.defaults.bool(forKey: "savePower") { didSet { Storage.defaults.set(alwaysSaves, forKey: "savePower"); update() } }

    /// Last time somebody opened the app or the aircraft moved.
    @ObservationIgnored private var lastUse = Date()

    init() {
        UIDevice.current.isBatteryMonitoringEnabled = true
        update()
    }

    func update() {
        let device = UIDevice.current, info = ProcessInfo.processInfo
        let level = device.batteryLevel >= 0 ? Double(device.batteryLevel) : nil, isCharging = device.batteryState == .charging || device.batteryState == .full
        let isSaving = alwaysSaves || info.isLowPowerModeEnabled || info.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue
            || (!isCharging && (level ?? 1) <= 0.2)
        // Views redraw on every write, also when nothing changes.
        if level != self.level { self.level = level }
        if isCharging != self.isCharging { self.isCharging = isCharging }
        if isSaving != self.isSaving { self.isSaving = isSaving }
    }

    func noteUse() { lastUse = Date() }

    /// The screen stays on in flight and for a while on the ground, but not all night on a desk.
    func keepScreenOn(isFlying: Bool) {
        let isOn = isFlying || Date().timeIntervalSince(lastUse) < 15 * 60
        if UIApplication.shared.isIdleTimerDisabled != isOn { UIApplication.shared.isIdleTimerDisabled = isOn }
    }
}
