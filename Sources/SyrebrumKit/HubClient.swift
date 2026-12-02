import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Client for Syrebrum's devices API on the hub.
///
/// Verified against the real Android app (`ai.crosspc.syrebrum`
/// 0.2.0, from the APK) — these are the exact endpoints, bodies and
/// responses, not guesses from the `/api/mobile/*` pattern:
/// - POST /api/mobile/register on launch
/// - POST /api/mobile/heartbeat every minute (60,000 ms on Android)
/// - POST /api/mobile/commands/{id}/result for command results
///
/// Every call sends `Authorization: Bearer <pairing code>` and the
/// pairing code is also in the heartbeat/report bodies. The app never
/// talks to the relay (port 5563). Everything goes through the hub's
/// HTTP API on port 5580, over plain http on private IPs.
public final class HubClient {
    public let configuration: HubConfiguration
    public let platform: String
    public let deviceName: String
    public let osVersion: String

    private let session: URLSession
    private let deviceID: String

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

        // Stable per-install device id, like Android's (a UUID).
        let key = "syrebrum.deviceID"
        if let saved = UserDefaults.standard.string(forKey: key) {
            deviceID = saved
        } else {
            let fresh = UUID().uuidString
            UserDefaults.standard.set(fresh, forKey: key)
            deviceID = fresh
        }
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

    /// POST /api/mobile/register. Call once on launch (and again when a
    /// heartbeat answers `reregister: true`).
    ///
    /// Android's body: platform "android", name (manufacturer + model),
    /// os_version "Android <version>", app_version, device_id.
    /// Success is a 2xx response whose body contains "ok".
    public func register() async throws {
        guard let url = configuration.mobileAPIBaseURL?.appendingPathComponent("register") else {
            throw HubError.notConfigured
        }
        let body: [String: Any] = [
            "device_id": deviceID,
            "name": deviceName,
            "platform": platform,
            "os_version": osVersion,
            "app_version": appVersion,
        ]
        let (status, data) = try await postJSONWithData(url: url, body: body)
        guard (200..<300).contains(status), bodyIsOK(data) else {
            throw HubError.httpStatus(status)
        }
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

    /// POST /api/mobile/heartbeat. Call once a minute while the app is
    /// running. Android's body: base (hub base URL), code (pairing
    /// code), battery, network, app_version.
    public func sendHeartbeat(battery: Int = -1, network: String = "other") async throws -> HeartbeatResponse {
        guard let url = configuration.mobileAPIBaseURL?.appendingPathComponent("heartbeat") else {
            throw HubError.notConfigured
        }
        guard let code = pairingCode, !code.isEmpty else { throw HubError.notPaired }
        let body: [String: Any] = [
            "base": configuration.baseURL?.absoluteString ?? "",
            "code": code,
            "battery": battery,
            "network": network,
            "app_version": appVersion,
        ]
        let (status, data) = try await postJSONWithData(url: url, body: body)
        guard (200..<300).contains(status) else { throw HubError.httpStatus(status) }
        guard let data, !data.isEmpty else { return HeartbeatResponse() }
        return (try? JSONDecoder().decode(HeartbeatResponse.self, from: data))
            ?? HeartbeatResponse()
    }

    // MARK: - Command results

    /// POST /api/mobile/commands/{id}/result. Android's body: base,
    /// code, commandId, result. Success is a 2xx response whose body
    /// contains "ok".
    public func reportCommandResult(commandId: String, result: String) async throws {
        guard let baseURL = configuration.mobileAPIBaseURL else {
            throw HubError.notConfigured
        }
        guard let code = pairingCode, !code.isEmpty else { throw HubError.notPaired }
        let url = baseURL
            .appendingPathComponent("commands")
            .appendingPathComponent(commandId)
            .appendingPathComponent("result")
        let body: [String: Any] = [
            "base": configuration.baseURL?.absoluteString ?? "",
            "code": code,
            "commandId": commandId,
            "result": result,
        ]
        let (status, data) = try await postJSONWithData(url: url, body: body)
        guard (200..<300).contains(status), bodyIsOK(data) else {
            throw HubError.httpStatus(status)
        }
    }

    // MARK: - Sign out

    /// Forget this install's device id and pairing code, so the next
    /// launch registers as a new device and shows the pairing screen.
    /// Called when the hub sends the sign_out command or revokes the
    /// pairing. The app must also clear the phone page's localStorage
    /// (see PhonePageBridge.signOutScript).
    public func forgetDevice() {
        UserDefaults.standard.removeObject(forKey: "syrebrum.deviceID")
        Self.clearPairingCode()
    }

    // MARK: - Private

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown"
    }

    /// Android checks the response body for "ok" on register and on
    /// command results. An empty body with a 2xx status also counts.
    private func bodyIsOK(_ data: Data?) -> Bool {
        guard let data, !data.isEmpty else { return true }
        guard let text = String(data: data, encoding: .utf8) else { return false }
        return text.contains("ok")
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
