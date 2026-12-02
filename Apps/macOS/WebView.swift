import SwiftUI
import WebKit
import AppKit
import SyrebrumKit

/// WKWebView wrapper. Locked-down like the Android app: the only thing
/// it loads is the hub's phone page. Links follow LinkPolicy — hub pages
/// stay in the WebView, http/https/mailto/tel open in the matching app,
/// every other scheme is blocked.
struct SyrebrumWebView: NSViewRepresentable {
    let url: URL
    let hubHost: String
    var reloadToken = UUID()
    var signOutToken = UUID()

    func makeNSView(context: Context) -> WKWebView {
        let webView = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
        webView.navigationDelegate = context.coordinator
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        // Keep the link policy on the current hub: after pairing with a
        // different computer its pages must stay inside the WebView.
        context.coordinator.hubHost = hubHost
        // Sign out when the token changes: clear the phone page's
        // stored code and session, exactly like Android does.
        if context.coordinator.lastSignOutToken != signOutToken {
            context.coordinator.lastSignOutToken = signOutToken
            webView.evaluateJavaScript(PhonePageBridge.signOutScript)
            return
        }
        // Load a new hub address when it changes.
        if context.coordinator.lastLoadedURL != url {
            context.coordinator.lastLoadedURL = url
            context.coordinator.lastReloadToken = reloadToken
            webView.load(URLRequest(url: url))
            return
        }
        // Reload when the reload token changes (e.g. the hub sent refresh).
        if context.coordinator.lastReloadToken != reloadToken {
            context.coordinator.lastReloadToken = reloadToken
            webView.reload()
        }
    }

    /// Remove everything the phone page stored on this device
    /// (localStorage, cookies, cache). Used when the pairing is
    /// forgotten: the WebView is taken off screen at the same moment,
    /// so a script run inside the page cannot be relied on.
    static func clearWebsiteData() {
        WKWebsiteDataStore.default().removeData(
            ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(),
            modifiedSince: .distantPast,
            completionHandler: {}
        )
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(hubHost: hubHost, reloadToken: reloadToken, signOutToken: signOutToken)
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var hubHost: String
        var lastLoadedURL: URL?
        var lastReloadToken: UUID
        var lastSignOutToken: UUID

        init(hubHost: String, reloadToken: UUID, signOutToken: UUID) {
            self.hubHost = hubHost
            self.lastReloadToken = reloadToken
            self.lastSignOutToken = signOutToken
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            guard let url = navigationAction.request.url else {
                decisionHandler(.cancel)
                return
            }
            switch LinkPolicy.decision(for: url, hubHost: hubHost) {
            case .allow:
                decisionHandler(.allow)
            case .openExternally:
                NSWorkspace.shared.open(url)
                decisionHandler(.cancel)
            case .cancel:
                decisionHandler(.cancel)
            }
        }
    }
}
