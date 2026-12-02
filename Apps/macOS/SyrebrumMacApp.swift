import SwiftUI
import SyrebrumKit

/// Syrebrum for macOS.
///
/// The same locked-down WKWebView shell as the iOS app and the Android
/// app (jarvas-orus/android): the hub's phone page is the UI. The macOS
/// app shares SyrebrumKit with iOS — same hub config, same devices API,
/// same link policy.
@main
struct SyrebrumMacApp: App {
    @State private var pendingPairing: Pairing?
    @State private var showPairingConfirm = false
    @State private var showBadLink = false

    var body: some Scene {
        WindowGroup {
            ContentView()
                .frame(minWidth: 480, minHeight: 320)
                .onOpenURL { url in
                    // Incoming deep link: only syrebrum://pair exists.
                    handleIncomingLink(url.absoluteString)
                }
                .alert(
                    "Connect to this computer?",
                    isPresented: $showPairingConfirm,
                    presenting: pendingPairing
                ) { pairing in
                    Button("Connect") { applyPairing(pairing) }
                    Button("Cancel", role: .cancel) { pendingPairing = nil }
                } message: { pairing in
                    // Android's exact wording, from the 0.2.0 APK.
                    let current = UserDefaults.standard.string(forKey: "hubHost") ?? ""
                    Text("This replaces the current pairing (\(current)).\n\nSyrebrum at \(pairing.base)\n\nOnly continue if this is your own computer's link from Syrebrum → Settings → Remote access.")
                }
                .alert(
                    "Can't open that link",
                    isPresented: $showBadLink
                ) {
                    Button("OK", role: .cancel) {}
                } message: {
                    // Android's exact wording, from the 0.2.0 APK.
                    Text("That link isn't a Syrebrum phone link this app can open. Use the link from Settings → Remote access on your computer.")
                }
        }
    }

    /// Parse an incoming pairing link and either apply it or ask first.
    private func handleIncomingLink(_ link: String) {
        guard let pairing = Pairing.parse(link: link) else {
            showBadLink = true
            return
        }
        let currentHost = UserDefaults.standard.string(forKey: "hubHost") ?? ""
        if !currentHost.isEmpty, currentHost != pairing.host {
            // Already paired to a different computer — confirm, like
            // Android does before replacing a pairing.
            pendingPairing = pairing
            showPairingConfirm = true
        } else {
            applyPairing(pairing)
        }
    }

    /// Store the pairing: hub address + port + code. ContentView picks
    /// these up from UserDefaults and loads the phone page.
    private func applyPairing(_ pairing: Pairing) {
        UserDefaults.standard.set(pairing.host, forKey: "hubHost")
        UserDefaults.standard.set(pairing.port, forKey: "hubPort")
        HubClient.storePairingCode(pairing.code)
        pendingPairing = nil
    }
}
