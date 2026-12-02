import Foundation

/// A pairing between the app and one Syrebrum hub.
///
/// Verified against the real Android app (`ai.crosspc.syrebrum`
/// 0.2.0, from the APK). The pairing link comes from Syrebrum on the
/// computer — Settings → Remote access — and looks like:
///
///     http://192.168.1.5:5580/phone/index.html#code=<pairing code>
///
/// The same link arrives as a `syrebrum://pair` deep link (the link in
/// its `url` query item). The phone page stores the code in the
/// WebView's localStorage (`syrebrum.phone.code`); the native side
/// keeps it in UserDefaults and sends it as the Bearer token on every
/// devices-API call.
public struct Pairing: Equatable, Sendable {
    /// Hub base URL, e.g. "http://192.168.1.5:5580".
    public var base: String
    /// Hub host, e.g. "192.168.1.5" or "100.64.0.5".
    public var host: String
    /// Hub port, default 5580.
    public var port: Int
    /// Pairing code from the `#code=` fragment.
    public var code: String

    public init(base: String, host: String, port: Int, code: String) {
        self.base = base
        self.host = host
        self.port = port
        self.code = code
    }

    /// Parse a pairing link: a `syrebrum://pair` deep link, or the raw
    /// phone link pasted from Syrebrum → Settings → Remote access.
    /// Returns nil when the link is not a Syrebrum phone link, or when
    /// its host is not the local machine / a private IP — mirroring
    /// Android's HostPolicy (plain http is only ever allowed to
    /// loopback and private IPs, including Tailscale 100.64.0.0/10).
    public static func parse(link: String) -> Pairing? {
        let raw = link.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return nil }

        // Deep link: syrebrum://pair?url=<phone link>
        if raw.lowercased().hasPrefix("syrebrum://") {
            guard let deep = URLComponents(string: raw),
                  deep.host?.lowercased() == "pair",
                  let urlValue = deep.queryItems?.first(where: { $0.name == "url" })?.value,
                  !urlValue.isEmpty
            else { return nil }
            return parsePhoneLink(urlValue)
        }

        return parsePhoneLink(raw)
    }

    /// Parse the raw phone link: <base>/phone/index.html#code=<code>.
    private static func parsePhoneLink(_ raw: String) -> Pairing? {
        guard let parts = URLComponents(string: raw),
              let scheme = parts.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              let rawHost = parts.host, !rawHost.isEmpty,
              isLoopbackOrPrivateIP(rawHost)
        else { return nil }
        // Some Foundation versions keep the brackets on an IPv6 host.
        let host = rawHost.hasPrefix("[") && rawHost.hasSuffix("]")
            ? String(rawHost.dropFirst().dropLast()) : rawHost

        // The path must be the phone page (Android also accepts the
        // /phone/ prefix forms).
        let path = parts.path.lowercased()
        guard path == "/phone/index.html"
            || path == "/phone/"
            || path == "/phone"
        else { return nil }

        // The code rides in the fragment: #code=<code>
        guard let fragment = parts.fragment,
              fragment.hasPrefix("code=")
        else { return nil }
        let code = String(fragment.dropFirst("code=".count))
            .components(separatedBy: "&").first ?? ""
        guard !code.isEmpty else { return nil }

        let port = parts.port ?? HubConfiguration.defaultPort
        let hostPart = host.contains(":") ? "[\(host)]" : host
        let base = "\(scheme)://\(hostPart):\(port)"
        return Pairing(base: base, host: host, port: port, code: code)
    }

    // MARK: - Host policy (mirrors Android's HostPolicy)

    /// Loopback or private IP only: localhost, *.localhost, ::1,
    /// 127.*, the IPv4 private ranges, Tailscale's 100.64.0.0/10, and
    /// IPv6 fc/fd/fe8–feb prefixes.
    ///
    /// The host must really BE an IP address (or localhost). A name
    /// that only looks like one — "10.0.0.1.example.com",
    /// "127.example.com", "fdexample.com" — is a public host and is
    /// refused.
    public static func isLoopbackOrPrivateIP(_ host: String) -> Bool {
        var lower = host.lowercased()
        if lower.hasPrefix("["), lower.hasSuffix("]") {
            lower = String(lower.dropFirst().dropLast())
        }
        if lower == "localhost" || lower.hasSuffix(".localhost") {
            return true
        }

        // IPv6 literal: hex digits and colons only.
        if lower.contains(":") {
            let hex = Set("0123456789abcdef:")
            guard lower.allSatisfy({ hex.contains($0) }) else { return false }
            if lower == "::1" { return true }
            return lower.hasPrefix("fc") || lower.hasPrefix("fd")
                || ["fe8", "fe9", "fea", "feb"].contains(where: lower.hasPrefix)
        }

        // IPv4 literal: exactly four numeric parts, each 0–255.
        let parts = lower.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return false }
        var octets: [Int] = []
        for part in parts {
            guard (1...3).contains(part.count),
                  part.allSatisfy({ $0.isASCII && $0.isNumber }),
                  let value = Int(part), (0...255).contains(value)
            else { return false }
            octets.append(value)
        }
        if octets[0] == 127 { return true }
        if octets[0] == 10 { return true }
        if octets[0] == 172 && (16...31).contains(octets[1]) { return true }
        if octets[0] == 192 && octets[1] == 168 { return true }
        // Tailscale / Syrebrum Mesh CGNAT range.
        if octets[0] == 100 && (64...127).contains(octets[1]) { return true }
        return false
    }
}
