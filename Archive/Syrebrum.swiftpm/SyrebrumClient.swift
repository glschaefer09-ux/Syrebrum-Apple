import Foundation

/// What `/api/node/hello` says about the computer (no secrets in it).
struct ServerInfo: Decodable {
    let app: String?
    let version: String?
    let hostname: String?
}

/// One answer from `/api/chat`.
struct ChatReply {
    let text: String
    let sessionId: String?
}

enum SyrebrumError: LocalizedError {
    case notPaired
    case badAddress
    case unauthorized
    case httpStatus(Int)
    case server(String)
    case badResponse

    var errorDescription: String? {
        switch self {
        case .notPaired:
            return "No computer is paired yet. Open Settings and paste the pairing link."
        case .badAddress:
            return "The computer address is not a valid URL."
        case .unauthorized:
            return "The access code was not accepted. Copy a fresh pairing link from Syrebrum, Settings, Remote access."
        case .httpStatus(let code):
            return "The computer answered with HTTP \(code)."
        case .server(let message):
            return "Syrebrum reported: \(message)"
        case .badResponse:
            return "The computer sent an answer this app could not read."
        }
    }
}

/// Talks to one paired Syrebrum over its HTTP API.
///
/// Endpoints used (same as the phone page and the Android shell):
/// - GET  /api/node/hello   no token; name and version, for the connection test
/// - GET  /api/status       token required; proves the access code works
/// - POST /api/chat         token required; {"message", "session_id"} -> {"ok", "reply", "session_id"}
struct SyrebrumClient {
    let server: PairedServer
    private let session: URLSession

    init(server: PairedServer) {
        self.server = server
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 180
        configuration.timeoutIntervalForResource = 300
        configuration.waitsForConnectivity = false
        session = URLSession(configuration: configuration)
    }

    func hello() async throws -> ServerInfo {
        let (data, http) = try await send(path: "/api/node/hello", method: "GET", body: nil, authorized: false)
        guard http.statusCode == 200 else {
            throw SyrebrumError.httpStatus(http.statusCode)
        }
        do {
            return try JSONDecoder().decode(ServerInfo.self, from: data)
        } catch {
            throw SyrebrumError.badResponse
        }
    }

    /// Proves the access code works. Throws `.unauthorized` when it does not.
    func checkAccess() async throws {
        let (_, http) = try await send(path: "/api/status", method: "GET", body: nil, authorized: true)
        if http.statusCode == 401 || http.statusCode == 403 {
            throw SyrebrumError.unauthorized
        }
        guard http.statusCode == 200 else {
            throw SyrebrumError.httpStatus(http.statusCode)
        }
    }

    func chat(message: String, sessionId: String?) async throws -> ChatReply {
        var body: [String: Any] = ["message": message]
        if let sessionId = sessionId, !sessionId.isEmpty {
            body["session_id"] = sessionId
        }
        let (data, http) = try await send(path: "/api/chat", method: "POST", body: body, authorized: true)
        if http.statusCode == 401 || http.statusCode == 403 {
            throw SyrebrumError.unauthorized
        }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            if http.statusCode != 200 {
                throw SyrebrumError.httpStatus(http.statusCode)
            }
            throw SyrebrumError.badResponse
        }
        if let ok = object["ok"] as? Bool, ok == false {
            throw SyrebrumError.server((object["error"] as? String) ?? "unknown error")
        }
        guard http.statusCode == 200 else {
            throw SyrebrumError.httpStatus(http.statusCode)
        }
        let text = (object["reply"] as? String) ?? ""
        return ChatReply(text: text, sessionId: object["session_id"] as? String)
    }

    private func send(path: String, method: String, body: [String: Any]?, authorized: Bool) async throws -> (Data, HTTPURLResponse) {
        guard let url = URL(string: server.base + path) else {
            throw SyrebrumError.badAddress
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if authorized {
            request.setValue("Bearer " + server.code, forHTTPHeaderField: "Authorization")
        }
        if let body = body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw SyrebrumError.badResponse
        }
        return (data, http)
    }
}
