import SwiftUI
import AppKit
import SyrebrumKit

/// Hub address settings. The hub address is user-configurable; nothing
/// is hardcoded. Stored in UserDefaults via @AppStorage.
struct SettingsView: View {
    @AppStorage("hubHost") private var hubHost = ""
    @AppStorage("hubPort") private var hubPort = HubConfiguration.defaultPort

    @Environment(\.dismiss) private var dismiss

    @State private var phoneLink = ""
    @State private var badLink = false

    var body: some View {
        Form {
            Section("Syrebrum hub") {
                TextField("Hub address (e.g. 100.64.0.5)", text: $hubHost)
                Stepper("Port: \(hubPort)", value: $hubPort, in: 1...65_535)
            }
            Section {
                Text("The hub is Syrebrum's HTTP API on port 5580. Use a LAN IP or a Tailscale IP (100.x.x.x). Plain http is used, like the Android app — see the App Transport Security note in the README.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            // Pairing with the phone link from Syrebrum → Settings →
            // Remote access, mirroring Android's pairing screen.
            Section("Pair with a phone link") {
                TextField("Paste your phone link", text: $phoneLink)
                HStack {
                    Button("Paste from clipboard") {
                        if let pasted = NSPasteboard.general.string(forType: .string) {
                            phoneLink = pasted
                        }
                    }
                    Spacer()
                    Button("Connect") { connectWithLink() }
                        .disabled(phoneLink.isEmpty)
                }
                Text("On the computer, open Syrebrum → Settings → Remote access and make your phone link, then copy it to this Mac.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Hub")
        .frame(minWidth: 360, minHeight: 220)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }
            }
        }
        .alert(
            "Can't open that link",
            isPresented: $badLink
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("That link isn't a Syrebrum phone link this app can open. Use the link from Settings → Remote access on your computer.")
        }
    }

    private func connectWithLink() {
        guard let pairing = Pairing.parse(link: phoneLink) else {
            badLink = true
            return
        }
        hubHost = pairing.host
        hubPort = pairing.port
        HubClient.storePairingCode(pairing.code)
        dismiss()
    }
}
