import Foundation
import Security

/// The computer this iPad talks to: its address and the access code from the
/// pairing link. Same contract as the Syrebrum phone page and the Android shell:
/// the code travels only in the Authorization header, never in the address.
struct PairedServer: Equatable {
    /// Origin only, for example "http://192.168.0.114:5580".
    var base: String
    /// The access code shown by Syrebrum, Settings, Remote access.
    var code: String

    /// "192.168.0.114:5580" for the header line.
    var displayName: String {
        guard let components = URLComponents(string: base), let host = components.host else {
            return base
        }
        if let port = components.port {
            return "\(host):\(port)"
        }
        return host
    }

    /// Builds a server from what the owner typed or pasted.
    ///
    /// Accepts the pairing link as Syrebrum shows it
    /// (`http://192.168.0.114:5580/phone/index.html#code=XXXX`), a bare address
    /// such as `192.168.0.114:5580` plus a code typed separately, or any mix.
    /// Returns nil when there is no host or no code.
    static func parse(link: String, fallbackCode: String) -> PairedServer? {
        var text = link.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let lower = text.lowercased()
        if !lower.hasPrefix("http://") && !lower.hasPrefix("https://") {
            text = "http://" + text
        }
        guard let components = URLComponents(string: text),
              let host = components.host, !host.isEmpty else {
            return nil
        }

        var code = fallbackCode.trimmingCharacters(in: .whitespacesAndNewlines)
        if let fragment = components.fragment {
            for pair in fragment.split(separator: "&") {
                let parts = pair.split(separator: "=", maxSplits: 1)
                if parts.count == 2 && parts[0] == "code" {
                    let raw = String(parts[1])
                    code = raw.removingPercentEncoding ?? raw
                }
            }
        }
        code = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !code.isEmpty else { return nil }

        let scheme = components.scheme ?? "http"
        let port = components.port ?? 5580
        return PairedServer(base: "\(scheme)://\(host):\(port)", code: code)
    }
}

/// Keeps the paired computer in the Keychain: this device only, never synced
/// to iCloud, never in a backup that leaves the device.
enum ServerStore {
    private static let service = "com.chefcoindevelopers.syrebrum"
    private static let account = "paired-server"

    static func load() -> PairedServer? {
        var query = baseQuery()
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess,
              let data = item as? Data,
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: String],
              let base = object["base"], let code = object["code"],
              !base.isEmpty, !code.isEmpty else {
            return nil
        }
        return PairedServer(base: base, code: code)
    }

    @discardableResult
    static func save(_ server: PairedServer) -> Bool {
        guard let data = try? JSONSerialization.data(withJSONObject: ["base": server.base, "code": server.code]) else {
            return false
        }
        var query = baseQuery()
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecSuccess {
            return true
        }
        if status != errSecItemNotFound {
            return false
        }
        for (key, value) in attributes {
            query[key] = value
        }
        return SecItemAdd(query as CFDictionary, nil) == errSecSuccess
    }

    static func forget() {
        _ = SecItemDelete(baseQuery() as CFDictionary)
    }

    private static func baseQuery() -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: false
        ]
    }
}
