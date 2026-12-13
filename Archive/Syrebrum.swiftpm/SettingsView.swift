import SwiftUI

/// Pair this iPad with the Syrebrum computer, test the link, or forget it.
@MainActor
struct SettingsView: View {
    @ObservedObject var connection: ServerConnection
    @Environment(\.dismiss) private var dismiss

    @State private var link: String = ""
    @State private var code: String = ""
    @State private var status: String = ""
    @State private var statusIsError: Bool = false
    @State private var isTesting: Bool = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if let server = connection.server {
                        Label("Paired with \(server.displayName)", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    } else {
                        Label("Not paired with a computer yet", systemImage: "exclamationmark.circle")
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Computer")
                }

                Section {
                    TextField("http://192.168.0.114:5580/phone/index.html#code=...", text: $link, axis: .vertical)
                        .lineLimit(2...4)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("Access code (only if it is not in the link)", text: $code)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } header: {
                    Text("Pairing link")
                } footer: {
                    Text("On the computer open Syrebrum, Settings, Remote access, and copy the Home Wi-Fi link. Both devices must be on the same trusted Wi-Fi. Use the computer's IP address, not a name.")
                }

                Section {
                    Button {
                        saveAndTest()
                    } label: {
                        HStack {
                            Text("Save and test connection")
                            if isTesting {
                                Spacer()
                                ProgressView()
                            }
                        }
                    }
                    .disabled(isTesting || link.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    if connection.isPaired {
                        Button("Test current connection") {
                            runTest()
                        }
                        .disabled(isTesting)
                    }

                    if !status.isEmpty {
                        Text(status)
                            .font(.subheadline)
                            .foregroundStyle(statusIsError ? Color.red : Color.secondary)
                    }
                }

                if connection.isPaired {
                    Section {
                        Button("Start a new chat on the computer") {
                            connection.startNewChat()
                            show("The next message starts a new chat.", isError: false)
                        }
                        Button("Forget this computer", role: .destructive) {
                            connection.forget()
                            link = ""
                            code = ""
                            show("Pairing removed from this iPad.", isError: false)
                        }
                    }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
    }

    private func saveAndTest() {
        guard connection.pair(link: link, code: code) else {
            show("That is not a pairing link. It needs the computer's address and an access code.", isError: true)
            return
        }
        code = ""
        runTest()
    }

    private func runTest() {
        isTesting = true
        status = ""
        Task {
            do {
                let line = try await connection.test()
                show(line, isError: false)
            } catch {
                show("Saved, but the computer did not answer: \(error.localizedDescription)", isError: true)
            }
            isTesting = false
        }
    }

    private func show(_ message: String, isError: Bool) {
        status = message
        statusIsError = isError
    }
}
