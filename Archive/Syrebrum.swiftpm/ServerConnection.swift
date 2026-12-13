import Foundation
import Combine

/// The app's one link to the paired computer: which computer, and the chat
/// session that continues across launches.
@MainActor
final class ServerConnection: ObservableObject {
    @Published private(set) var server: PairedServer?

    private let sessionKey = "syrebrum_chat_session_id"

    init() {
        server = ServerStore.load()
    }

    var isPaired: Bool {
        server != nil
    }

    /// Saves a new pairing. Returns false when the text holds no address or no code.
    func pair(link: String, code: String) -> Bool {
        guard let parsed = PairedServer.parse(link: link, fallbackCode: code) else {
            return false
        }
        if parsed != server {
            // A different computer (or a new code) means a new conversation.
            UserDefaults.standard.removeObject(forKey: sessionKey)
        }
        ServerStore.save(parsed)
        server = parsed
        return true
    }

    func forget() {
        ServerStore.forget()
        server = nil
        UserDefaults.standard.removeObject(forKey: sessionKey)
    }

    /// Start the next message in a fresh chat session on the computer.
    func startNewChat() {
        UserDefaults.standard.removeObject(forKey: sessionKey)
    }

    /// Reachability plus access-code check. Returns one line for the Settings screen.
    func test() async throws -> String {
        guard let server = server else {
            throw SyrebrumError.notPaired
        }
        let client = SyrebrumClient(server: server)
        let info = try await client.hello()
        try await client.checkAccess()
        let name = info.hostname ?? server.displayName
        let version = info.version ?? ""
        return version.isEmpty ? "Connected to \(name)." : "Connected to \(name), Syrebrum \(version)."
    }

    /// One chat turn. The computer keeps the conversation; this app keeps only its id.
    func send(_ message: String) async throws -> String {
        guard let server = server else {
            throw SyrebrumError.notPaired
        }
        let client = SyrebrumClient(server: server)
        let current = UserDefaults.standard.string(forKey: sessionKey)
        let reply = try await client.chat(message: message, sessionId: current)
        if let id = reply.sessionId, !id.isEmpty {
            UserDefaults.standard.set(id, forKey: sessionKey)
        }
        return reply.text
    }
}
