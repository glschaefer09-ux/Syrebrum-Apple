import Foundation

/// Link policy for the WebView, mirroring the Android app.
///
/// Verified against the real Android app (0.2.0 APK): its WebView
/// hands navigation to `shouldOverrideUrlLoading`, hub pages stay in
/// the WebView, and `mailto:` is opened in the matching app. `tel:` is
/// kept in the external allowlist per the documented Android behavior.
/// Every other scheme is blocked. This type makes the same decision so
/// the iOS and macOS apps behave identically.
public enum LinkPolicy {
    /// Schemes that may be opened outside the WebView.
    public static let externalSchemes: Set<String> = ["http", "https", "mailto", "tel"]

    public enum Decision: Equatable {
        /// Load the URL inside the WebView (a page on the hub).
        case allow
        /// Hand the URL to the OS to open in the matching app.
        case openExternally
        /// Block the URL entirely.
        case cancel
    }

    /// Decide what to do with a navigation request.
    ///
    /// - Parameters:
    ///   - url: The URL the WebView wants to navigate to.
    ///   - hubHost: The configured hub host, if any. Pages on the hub
    ///     stay in the WebView; http(s) pages anywhere else open
    ///     externally (e.g. https://muse.ai for "Talk to Ziggy").
    public static func decision(for url: URL, hubHost: String?) -> Decision {
        guard let scheme = url.scheme?.lowercased() else { return .cancel }

        // Pages served by the hub stay inside the WebView.
        if (scheme == "http" || scheme == "https"),
           let hubHost, !hubHost.isEmpty,
           url.host?.lowercased() == hubHost.lowercased() {
            return .allow
        }

        // http/https/mailto/tel go to the matching app.
        if externalSchemes.contains(scheme) {
            return .openExternally
        }

        // Every other scheme is blocked, exactly like Android.
        return .cancel
    }

    /// Convenience: should this URL be opened outside the WebView?
    public static func shouldOpenExternally(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        return externalSchemes.contains(scheme)
    }
}
