import Foundation

/// One completed task run, saved on the device.
struct HistoryItem: Identifiable, Codable, Equatable {
    static let demoSource = "demo"
    static let serverSource = "syrebrum"

    let id: UUID
    let task: String
    let result: String
    let timestamp: Date
    /// "demo" for the offline simulation, "syrebrum" for a real answer from the
    /// computer. Optional so history saved by older builds still loads.
    let source: String?

    init(task: String, result: String, timestamp: Date = Date(), source: String? = nil) {
        self.id = UUID()
        self.task = task
        self.result = result
        self.timestamp = timestamp
        self.source = source
    }

    var isFromServer: Bool {
        source == HistoryItem.serverSource
    }
}
