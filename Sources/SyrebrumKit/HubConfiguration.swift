import Foundation

/// How the app finds the Syrebrum hub.
///
/// Mirrors the Android app (jarvas-orus/android): the hub is Syrebrum's
/// own HTTP API on port 5580, reached over plain http on private IPs
/// (including Tailscale 100.64.0.0/10). The address is user-configurable;
/// nothing is hardcoded here.
public struct HubConfiguration: Codable, Equatable, Sendable {
    /// Hub host: a LAN IP, a Tailscale IP (100.x.x.x), or a hostname.
    /// Empty means "not configured yet".
    public var host: String

    /// Hub HTTP API port. Default 5580 (JARVAS_PORT).
    public var port: Int

    public static let defaultPort = 5580

    public init(host: String = "", port: Int = defaultPort) {
        self.host = host
        self.port = port
    }

    public var isConfigured: Bool {
        !host.trimmingCharacters(in: .whitespaces).isEmpty
    }

    public var baseURL: URL? {
        guard isConfigured else { return nil }
        let trimmed = host.trimmingCharacters(in: .whitespaces)
        // An IPv6 literal needs brackets in a URL.
        let hostPart = trimmed.contains(":") && !trimmed.hasPrefix("[")
            ? "[\(trimmed)]" : trimmed
        return URL(string: "http://\(hostPart):\(port)")
    }

    /// The phone page the WebView loads: /phone/index.html on the hub.
    public var phonePageURL: URL? {
        baseURL?.appendingPathComponent("phone/index.html")
    }

    /// The phone page URL with the pairing code in the fragment:
    /// /phone/index.html#code=<code>. The phone page reads the code
    /// from the fragment and stores it in the WebView's localStorage
    /// (`syrebrum.phone.code`) — this is exactly how the Android app
    /// hands the code to the page. No code, no fragment.
    public func phonePageURL(pairingCode: String?) -> URL? {
        guard let url = phonePageURL else { return nil }
        guard let code = pairingCode, !code.isEmpty else { return url }
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        components?.fragment = "code=\(code)"
        return components?.url ?? url
    }

    /// Devices API base: /api/mobile on the hub.
    public var mobileAPIBaseURL: URL? {
        baseURL?.appendingPathComponent("api/mobile")
    }
}
