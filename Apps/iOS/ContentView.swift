import SwiftUI
import UIKit
import SyrebrumKit

/// The single screen: the hub's phone page in a WebView, or the hub
/// setup screen when no hub address is configured yet.
struct ContentView: View {
    @AppStorage("hubHost") private var hubHost = ""
    @AppStorage("hubPort") private var hubPort = HubConfiguration.defaultPort
    @AppStorage("pairingCode") private var pairingCode = ""

    @State private var showingSettings = false
    @State private var reloadToken = UUID()
    @State private var signOutToken = UUID()
    @State private var lastError: String?

    private var configuration: HubConfiguration {
        HubConfiguration(host: hubHost, port: hubPort)
    }

    var body: some View {
        Group {
            if configuration.isConfigured,
               let url = configuration.phonePageURL(pairingCode: pairingCode.isEmpty ? nil : pairingCode) {
                SyrebrumWebView(
                    url: url,
                    hubHost: hubHost,
                    reloadToken: reloadToken,
                    signOutToken: signOutToken
                )
                .ignoresSafeArea()
                .task(id: configuration) {
                    await devicesLoop(configuration: configuration)
                }
                .toolbar {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button { reloadToken = UUID() } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button { showingSettings = true } label: {
                            Image(systemName: "gearshape")
                        }
                    }
                }
            } else {
                VStack(spacing: 16) {
                    Text("Syrebrum")
                        .font(.largeTitle)
                        .bold()
                    Text("Enter your hub address to connect to Syrebrum on your PC.")
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                    Button("Set hub address") { showingSettings = true }
                        .buttonStyle(.borderedProminent)
                }
                .padding()
            }
        }
        .sheet(isPresented: $showingSettings) {
            SettingsView()
        }
        .alert(
            "Hub error",
            isPresented: Binding(
                get: { lastError != nil },
                set: { if !$0 { lastError = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(lastError ?? "")
        }
    }

    // MARK: - Devices API

    /// Register once, then heartbeat every minute. Runs while this view
    /// is on screen; the heartbeat does not run in the background (see
    /// README). Mirrors the Android app's devices API, verified against
    /// the 0.2.0 APK.
    private func devicesLoop(configuration: HubConfiguration) async {
        NetworkMonitor.shared.start()
        let client = HubClient(
            configuration: configuration,
            platform: "ios",
            deviceName: UIDevice.current.name,
            osVersion: "iOS \(UIDevice.current.systemVersion)"
        )
        do {
            try await client.register()
        } catch {
            lastError = error.localizedDescription
        }
        while !Task.isCancelled {
            do {
                let response = try await client.sendHeartbeat(
                    battery: DeviceTelemetry.batteryPercent,
                    network: NetworkMonitor.shared.kind
                )
                if response.reregister {
                    try? await client.register()
                }
                if response.revoked {
                    // The hub removed this phone. Back to the pairing
                    // screen, exactly like Android.
                    lastError = "This phone was removed in Syrebrum. Pair it again to keep using it."
                    unpair(client: client)
                    return
                }
                for pending in response.commands {
                    await handle(pending: pending, client: client)
                }
            } catch {
                lastError = error.localizedDescription
            }
            try? await Task.sleep(for: .seconds(60))
        }
    }

    /// Execute one hub command, then report the result. The allowlist
    /// is fixed (ping, refresh, sign_out); anything else is reported
    /// as unsupported, never executed — mirroring Android.
    private func handle(pending: HubClient.PendingCommand, client: HubClient) async {
        guard let command = pending.knownCommand else {
            try? await client.reportCommandResult(
                commandId: pending.id,
                result: DeviceCommand.unsupportedResult(action: pending.action)
            )
            return
        }
        switch command {
        case .ping:
            try? await client.reportCommandResult(
                commandId: pending.id, result: command.resultString
            )
        case .refresh:
            reloadToken = UUID()
            try? await client.reportCommandResult(
                commandId: pending.id, result: command.resultString
            )
        case .signOut:
            // Report first, clear the phone page's stored code, then
            // forget this install and go back to the setup screen.
            try? await client.reportCommandResult(
                commandId: pending.id, result: command.resultString
            )
            signOutToken = UUID()
            unpair(client: client)
        }
    }

    /// Forget the pairing and go back to the setup screen.
    private func unpair(client: HubClient) {
        client.forgetDevice()
        pairingCode = ""
        hubHost = ""
    }
}
