import SwiftUI

@MainActor
struct ContentView: View {
    @StateObject private var connection = ServerConnection()
    @State private var taskText: String = ""
    @State private var resultText: String = ""
    @State private var history: [HistoryItem] = []
    @State private var isSending: Bool = false
    @State private var showSettings: Bool = false
    @AppStorage("syrebrum_task_history_json") private var historyJSON: String = ""

    /// Syrebrum-style teal accent.
    private let accent = Color(red: 0.16, green: 0.62, blue: 0.56)

    private var trimmedTask: String {
        taskText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isRunDisabled: Bool {
        trimmedTask.isEmpty || isSending
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    headerCard
                    taskCard
                    resultCard
                    historyCard
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Syrebrum")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if !history.isEmpty {
                        Button("Clear History", role: .destructive) {
                            clearHistory()
                        }
                    }
                    Button {
                        showSettings = true
                    } label: {
                        Label("Settings", systemImage: "gearshape")
                    }
                }
            }
            .sheet(isPresented: $showSettings) {
                SettingsView(connection: connection)
            }
            .onAppear {
                loadHistory()
            }
        }
        .tint(accent)
    }

    // MARK: - Cards

    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Syrebrum")
                .font(.title2.bold())
            if let server = connection.server {
                Label("Paired with \(server.displayName)", systemImage: "checkmark.circle.fill")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                Text("Not paired with a computer yet. Open Settings and paste the pairing link, or run the offline demo.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(accent.opacity(0.12))
        )
        .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 2)
                .fill(accent)
                .frame(width: 4)
                .padding(.vertical, 12)
                .padding(.leading, 8)
        }
    }

    private var taskCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Task")
                .font(.headline)

            TextField("Enter a task to run", text: $taskText, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .lineLimit(2...6)
                .textInputAutocapitalization(.sentences)
                .disabled(isSending)

            HStack(spacing: 10) {
                if connection.isPaired {
                    Button {
                        sendToSyrebrum()
                    } label: {
                        HStack(spacing: 8) {
                            if isSending {
                                ProgressView()
                            }
                            Label(isSending ? "Waiting for Syrebrum" : "Send to Syrebrum", systemImage: "paperplane.fill")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(isRunDisabled)
                } else {
                    Button {
                        showSettings = true
                    } label: {
                        Label("Pair with computer", systemImage: "link")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                }

                Button {
                    runDemoTask()
                } label: {
                    Label("Demo", systemImage: "play.fill")
                }
                .buttonStyle(.bordered)
                .disabled(isRunDisabled)

                Button(role: .destructive) {
                    clearInputAndResult()
                } label: {
                    Label("Clear", systemImage: "xmark.circle")
                }
                .buttonStyle(.bordered)
                .disabled((taskText.isEmpty && resultText.isEmpty) || isSending)
            }
        }
        .cardStyle()
    }

    private var resultCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Result")
                    .font(.headline)
                Spacer()
                if !resultText.isEmpty {
                    Button("Clear Result") {
                        resultText = ""
                    }
                    .font(.subheadline)
                }
            }

            Group {
                if resultText.isEmpty {
                    Text(connection.isPaired
                         ? "No result yet. Enter a task and tap \"Send to Syrebrum\"."
                         : "No result yet. Enter a task and tap \"Demo\", or pair with your computer.")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Text(resultText)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(12)
            .background(Color(.secondarySystemBackground))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .cardStyle()
    }

    private var historyCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Local Task History")
                    .font(.headline)
                Spacer()
                Text("\(history.count)")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            if history.isEmpty {
                Text("Completed tasks will be saved here on this device.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(Color(.secondarySystemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else {
                VStack(spacing: 10) {
                    ForEach(history) { item in
                        historyRow(item)
                    }
                }
            }
        }
        .cardStyle()
    }

    private func historyRow(_ item: HistoryItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(item.task)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                Spacer(minLength: 8)
                Text(item.timestamp, style: .time)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(item.timestamp, format: .dateTime.month(.abbreviated).day().year())
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(item.isFromServer ? "Answered by Syrebrum" : "Simulated Result (Offline Demo): Completed")
                .font(.caption)
                .foregroundStyle(accent)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color(.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture {
            taskText = item.task
            resultText = item.result
        }
    }

    // MARK: - Actions

    private func sendToSyrebrum() {
        let task = trimmedTask
        guard !task.isEmpty, !isSending else { return }
        isSending = true
        resultText = ""
        Task {
            do {
                let reply = try await connection.send(task)
                let text = reply.isEmpty ? "(Syrebrum sent an empty reply.)" : reply
                resultText = text
                let item = HistoryItem(task: task, result: text, source: HistoryItem.serverSource)
                history.insert(item, at: 0)
                saveHistory()
            } catch {
                resultText = "Could not get an answer from Syrebrum.\n\n\(error.localizedDescription)"
            }
            isSending = false
        }
    }

    private func runDemoTask() {
        let task = trimmedTask
        guard !task.isEmpty else { return }

        let output = """
        Task Entered:
        \(task)

        Simulated Result (Offline Demo):
        Syrebrum received your task and completed a simulated run successfully.
        Status: Completed
        Mode: Offline / Demo
        Summary: This is a clearly labeled simulated result for "\(task)". No network or external services were used.
        """

        resultText = output

        let item = HistoryItem(task: task, result: output, source: HistoryItem.demoSource)
        history.insert(item, at: 0)
        saveHistory()
    }

    private func clearInputAndResult() {
        taskText = ""
        resultText = ""
    }

    private func clearHistory() {
        history.removeAll()
        saveHistory()
    }

    // MARK: - Persistence

    private func loadHistory() {
        guard !historyJSON.isEmpty, let data = historyJSON.data(using: .utf8) else {
            history = []
            return
        }
        do {
            history = try JSONDecoder().decode([HistoryItem].self, from: data)
        } catch {
            history = []
        }
    }

    private func saveHistory() {
        do {
            let data = try JSONEncoder().encode(history)
            historyJSON = String(decoding: data, as: UTF8.self)
        } catch {
            // Local history only: ignore persistence errors.
        }
    }
}

// MARK: - Card style

private extension View {
    func cardStyle() -> some View {
        self
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color(.systemBackground))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color(.separator).opacity(0.25))
            )
    }
}

struct ContentView_Previews: PreviewProvider {
    static var previews: some View {
        ContentView()
    }
}
