import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Client for Syrebrum's devices API on the hub.
///
/// Verified against the real Android app (`ai.crosspc.syrebrum`
/// 0.2.0, from the APK) — these are the exact endpoints, bodies and
/// responses, not guesses from the `/api/mobile/*` pattern:
/// - POST /api/mobile/register (when the hub has no id for this install)
/// - POST /api/mobile/<device id>/heartbeat every minute
/// - POST /api/mobile/commands/{id}/result for command results
///
/// Every call sends `Authorization: Bearer <pairing code>` and the
/// pairing code is never put in a body or an address. The app never
/// talks to the relay (port 5563). Everything goes through the hub's
/// HTTP API on port 5580, over plain http on private IPs.
public final class HubClient {
    public let configuration: HubConfiguration
    public let platform: String
    public let deviceName: String
    public let osVersion: String

    private let session: URLSession
    /// UserDefaults key for the device id the hub knows this install by.
    static let deviceIDKey = "deviceID"

    /// The hub's id for this install; empty until the hub has
    /// accepted a registration.
    public private(set) var deviceID: String {
        get { UserDefaults.standard.string(forKey: Self.deviceIDKey) ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: Self.deviceIDKey) }
    }

    /// UserDefaults key for the pairing code (the `#code=` value from
    /// the phone link). The phone page stores the same code in the
    /// WebView's localStorage under `syrebrum.phone.code`.
    ///
    /// The key has no dots on purpose: the apps read it with
    /// `@AppStorage(HubClient.pairingCodeKey)`, and SwiftUI does not
    /// see outside changes to a UserDefaults key that contains a dot.
    public static let pairingCodeKey = "pairingCode"

    /// The pairing code for this install, if the device is paired.
    public var pairingCode: String? {
        UserDefaults.standard.string(forKey: Self.pairingCodeKey)
    }

    /// Store the pairing code after a successful pairing.
    public static func storePairingCode(_ code: String) {
        UserDefaults.standard.set(code, forKey: pairingCodeKey)
    }

    /// Forget the pairing code (sign_out / revoked / unpair).
    public static func clearPairingCode() {
        UserDefaults.standard.removeObject(forKey: pairingCodeKey)
    }

    /// - Parameters:
    ///   - configuration: Where the hub is (host + port 5580).
    ///   - platform: "ios" or "macos" — passed in by the app.
    ///   - deviceName: Human-readable device name, passed in by the
    ///     app (UIDevice.current.name on iOS,
    ///     Host.current().localizedName on macOS). Android sends
    ///     manufacturer + model here.
    ///   - osVersion: OS version string, passed in by the app
    ///     (e.g. "iOS 18.2"). Android sends "Android <version>".
    public init(
        configuration: HubConfiguration,
        platform: String,
        deviceName: String,
        osVersion: String,
        session: URLSession = .shared
    ) {
        self.configuration = configuration
        self.platform = platform
        self.deviceName = deviceName
        self.osVersion = osVersion
        self.session = session
    }

    // MARK: - Errors

    public enum HubError: Error, LocalizedError {
        case notConfigured
        case notPaired
        case httpStatus(Int)
        case invalidResponse

        public var errorDescription: String? {
            switch self {
            case .notConfigured:
                return "No hub address configured."
            case .notPaired:
                return "This device is not paired with the hub."
            case .httpStatus(let code):
                return "Hub returned HTTP \(code)."
            case .invalidResponse:
                return "Hub returned an unexpected response."
            }
        }
    }

    // MARK: - Register

    /// POST /api/mobile/register. Same contract as the Android app
    /// (jarvas-orus/android DeviceLink.kt): the app proposes a short
    /// id, the hub answers {"ok": true, "device_id": "..."} and the id
    /// the hub returns is the one used from then on.
    public func register() async throws {
        guard let url = configuration.mobileAPIBaseURL?.appendingPathComponent("register") else {
            throw HubError.notConfigured
        }
        let proposed = String(UUID().uuidString.replacingOccurrences(of: "-", with: "")
            .lowercased().prefix(12))
        let body: [String: Any] = [
            "device_id": proposed,
            "name": deviceName,
            "model": deviceName,
            "platform": platform,
            "os_version": osVersion,
            "app_version": appVersion,
        ]
        let (status, data) = try await postJSONWithData(url: url, body: body)
        guard (200..<300).contains(status) else { throw HubError.httpStatus(status) }
        guard let accepted = Self.acceptedDeviceID(from: data, proposed: proposed) else {
            throw HubError.invalidResponse
        }
        deviceID = accepted
    }

    /// The device id to keep after a register answer, or nil when the
    /// hub did not say {"ok": true}.
    static func acceptedDeviceID(from data: Data?, proposed: String) -> String? {
        guard let data,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              json["ok"] as? Bool == true
        else { return nil }
        if let id = json["device_id"] as? String, !id.isEmpty { return id }
        return proposed
    }

    /// The heartbeat address for a device: /api/mobile/<id>/heartbeat.
    /// The device id is part of the path.
    public static func heartbeatURL(configuration: HubConfiguration, deviceID: String) -> URL? {
        guard !deviceID.isEmpty else { return nil }
        return configuration.mobileAPIBaseURL?
            .appendingPathComponent(deviceID)
            .appendingPathComponent("heartbeat")
    }

    // MARK: - Heartbeat

    /// A command the hub attached to a heartbeat.
    public struct PendingCommand: Decodable, Sendable {
        /// Hub-assigned id, used when reporting the result.
        public let id: String
        /// Raw action string from the hub.
        public let action: String

        private enum CodingKeys: String, CodingKey { case id, action }

        public init(id: String, action: String) {
            self.id = id
            self.action = action
        }

        /// The id is accepted as a string or a number, so a hub that
        /// sends numeric ids does not make the whole heartbeat fail.
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            if let text = try? c.decode(String.self, forKey: .id) {
                id = text
            } else {
                id = String(try c.decode(Int.self, forKey: .id))
            }
            action = try c.decode(String.self, forKey: .action)
        }

        /// The known command, if the action is on the allowlist.
        /// Anything else is unsupported and must still be reported.
        public var knownCommand: DeviceCommand? {
            DeviceCommand(rawValue: action)
        }
    }

    /// Response to a heartbeat. The hub may ask for a re-register,
    /// revoke the pairing, and/or attach pending commands.
    public struct HeartbeatResponse: Decodable {
        public var reregister: Bool = false
        public var revoked: Bool = false
        public var commands: [PendingCommand] = []

        private enum CodingKeys: String, CodingKey {
            case reregister, revoked, commands
        }

        public init() {}

        /// Every field is optional in the hub's answer. Swift's
        /// automatic decoding would reject an answer that leaves any
        /// of them out, and the caller would then drop the commands
        /// that did arrive — so each one is read only if present.
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            reregister = (try? c.decodeIfPresent(Bool.self, forKey: .reregister)) ?? false
            revoked = (try? c.decodeIfPresent(Bool.self, forKey: .revoked)) ?? false
            commands = (try? c.decodeIfPresent([PendingCommand].self, forKey: .commands)) ?? []
        }
    }

    /// POST /api/mobile/<device id>/heartbeat. Call once a minute
    /// while the app is running. Registers first if the hub has not
    /// given this install an id yet. Body, as on Android: battery
    /// (left out when unknown), network, app_version.
    public func sendHeartbeat(battery: Int = -1, network: String = "other") async throws -> HeartbeatResponse {
        guard configuration.isConfigured else { throw HubError.notConfigured }
        guard let code = pairingCode, !code.isEmpty else { throw HubError.notPaired }
        if deviceID.isEmpty { try await register() }
        guard let url = Self.heartbeatURL(configuration: configuration, deviceID: deviceID) else {
            throw HubError.notConfigured
        }
        var body: [String: Any] = [
            "network": network,
            "app_version": appVersion,
        ]
        if (0...100).contains(battery) { body["battery"] = battery }
        let (status, data) = try await postJSONWithData(url: url, body: body)
        guard (200..<300).contains(status) else { throw HubError.httpStatus(status) }
        guard let data, !data.isEmpty else { return HeartbeatResponse() }
        let response = (try? JSONDecoder().decode(HeartbeatResponse.self, from: data))
            ?? HeartbeatResponse()
        if response.reregister {
            // The hub no longer knows this id: drop it, the next
            // heartbeat registers again (same as Android).
            deviceID = ""
        }
        return response
    }

    // MARK: - Command results

    /// POST /api/mobile/commands/{id}/result. Body, as on Android:
    /// ok (did the command run) and result (at most 500 characters).
    public func reportCommandResult(commandId: String, ok: Bool = true, result: String) async throws {
        guard let baseURL = configuration.mobileAPIBaseURL else {
            throw HubError.notConfigured
        }
        guard let code = pairingCode, !code.isEmpty else { throw HubError.notPaired }
        let url = baseURL
            .appendingPathComponent("commands")
            .appendingPathComponent(commandId)
            .appendingPathComponent("result")
        let body: [String: Any] = [
            "ok": ok,
            "result": String(result.prefix(500)),
        ]
        let (status, _) = try await postJSONWithData(url: url, body: body)
        guard (200..<300).contains(status) else { throw HubError.httpStatus(status) }
    }

    // MARK: - Sign out

    /// Forget this install's device id and pairing code, so the next
    /// launch registers as a new device and shows the pairing screen.
    /// Called when the hub sends the sign_out command or revokes the
    /// pairing. The app must also clear the phone page's localStorage
    /// (see PhonePageBridge.signOutScript).
    public func forgetDevice() {
        UserDefaults.standard.removeObject(forKey: Self.deviceIDKey)
        Self.clearPairingCode()
    }

    // MARK: - Private

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown"
    }

    private func postJSONWithData(url: URL, body: [String: Any]) async throws -> (Int, Data?) {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        // Every hub call carries the pairing code as a Bearer token,
        // exactly like the Android app.
        if let code = pairingCode, !code.isEmpty {
            request.setValue("Bearer \(code)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw HubError.invalidResponse }
        return (http.statusCode, data)
    }
}

/// Device commands the hub may send. Fixed allowlist, mirroring
/// Android: ping, refresh, sign_out. Anything else is rejected, never
/// executed — but it is still reported (see `unsupportedResult`).
public enum DeviceCommand: String, CaseIterable, Sendable {
    case ping
    case refresh
    case signOut = "sign_out"

    /// The result string Android reports for a completed command.
    public var resultString: String {
        switch self {
        case .ping: return "pong"
        case .refresh: return "reloaded"
        case .signOut: return "signed out"
        }
    }

    /// The result string Android reports for an action outside the
    /// allowlist, e.g. "not supported in this app version: reboot".
    public static func unsupportedResult(action: String) -> String {
        "not supported in this app version: \(action)"
    }
}
