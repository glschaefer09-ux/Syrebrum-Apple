import Foundation
#if canImport(Network)
import Network
#endif

#if canImport(UIKit)
import UIKit
#endif

/// Device telemetry sent with every heartbeat, mirroring what the
/// Android app reports (verified against the 0.2.0 APK):
/// battery level and network kind ("offline", "wifi", "cellular",
/// "vpn", "other").
public enum DeviceTelemetry {
    /// Battery percentage, 0–100, or -1 when unknown. Android reads
    /// this from BatteryManager; on iOS from UIDevice, on macOS it is
    /// unknown (-1).
    public static var batteryPercent: Int {
#if canImport(UIKit)
        let device = UIDevice.current
        device.isBatteryMonitoringEnabled = true
        let level = device.batteryLevel
        guard level >= 0 else { return -1 }
        return Int((level * 100).rounded())
#else
        return -1
#endif
    }
}

#if canImport(Network)
/// Tracks the current network kind for the heartbeat, using the same
/// words Android sends: "offline", "wifi", "cellular", "vpn", "other".
/// Start it once when the app launches; `kind` is safe to read from
/// any thread.
public final class NetworkMonitor {
    public static let shared = NetworkMonitor()

    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "ai.crosspc.syrebrum.network")
    private var _kind = "other"
    private let lock = NSLock()
    private var started = false

    public var kind: String {
        lock.lock()
        defer { lock.unlock() }
        return _kind
    }

    public func start() {
        guard !started else { return }
        started = true
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            let kind: String
            if path.status != .satisfied {
                kind = "offline"
            } else if path.usesInterfaceType(.wifi) {
                kind = "wifi"
            } else if path.usesInterfaceType(.cellular) {
                kind = "cellular"
            } else if path.usesInterfaceType(.other) {
                // VPN interfaces surface as `.other` on Apple platforms.
                kind = "vpn"
            } else {
                kind = "other"
            }
            self.lock.lock()
            self._kind = kind
            self.lock.unlock()
        }
        monitor.start(queue: queue)
    }
}
#else
/// Stand-in for platforms without Apple's Network framework (Linux,
/// where the shared code is compiled and unit-tested). Not used by the
/// apps.
public final class NetworkMonitor {
    public static let shared = NetworkMonitor()
    public var kind: String { "other" }
    public func start() {}
}
#endif
