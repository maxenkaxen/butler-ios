import Foundation
import Security

struct Message: Codable, Identifiable, Equatable {
    let id: Int
    let bot: String
    let role: String
    let text: String
    var reaction: String?
    /// Adresserna till bilderna i meddelandet.
    var files: [String]?
    /// Appens eget märke på ett meddelande som Max skickade.
    var key: String?
}

enum Brain: String, CaseIterable, Identifiable {
    case auto, claude, gpt, gemini
    var id: String { rawValue }
    var name: String {
        switch self {
        case .auto: "Auto"
        case .claude: "Claude"
        case .gpt: "ChatGPT"
        case .gemini: "Gemini"
        }
    }
}

/// En egen chatt, med egen historik och modell.
struct ChatThread: Decodable, Identifiable, Equatable {
    let id: String
    var title: String
    let model: String
    let updated: Double
    let unread: Int
    let turn: String?
    let doing: String?

    var date: Date { Date(timeIntervalSince1970: updated / 1000) }
}

/// Vad Butlern gör i en chatt just nu.
struct Status: Decodable, Equatable {
    let id: String
    let unread: Int
    let turn: String?
    let doing: String?
}

struct ServerEvent: Decodable {
    let type: String
    let bot: String?
    let turn: String?
    let doing: String?
    let text: String?
    let message: Message?
    let id: Int?
    let reaction: String?

    /// En rad ur serverns händelseström. Pingar och annat än data ger nil.
    init?(line: String) {
        guard line.hasPrefix("data:"),
              let event = try? JSONDecoder().decode(ServerEvent.self, from: Data(line.dropFirst(5).utf8))
        else { return nil }
        self = event
    }
}

enum ServerError: Error { case login, missing, refused(String), unreachable }

/// Adressen och nyckeln ur länken som Butlern skickar på /app.
struct Server: Codable, Equatable {
    /// Huvudchatten, samma samtal som i iMessage.
    static let main = "butlern"
    let base: URL
    let token: String

    init?(link: String) {
        guard let parts = URLComponents(string: link.trimmingCharacters(in: .whitespacesAndNewlines)),
              parts.scheme == "https", parts.path == "/pair", let host = parts.host, !host.isEmpty,
              let token = parts.queryItems?.first(where: { $0.name == "token" })?.value, !token.isEmpty
        else { return nil }
        var base = URLComponents()
        base.scheme = "https"
        base.host = host
        base.port = parts.port
        guard let url = base.url else { return nil }
        self.base = url
        self.token = token
    }

    private func request(_ method: String, _ path: String, _ body: [String: Any]? = nil) -> URLRequest {
        var request = URLRequest(url: URL(string: path, relativeTo: base)!)
        request.httpMethod = method
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        }
        return request
    }

    private func check(_ response: URLResponse, _ data: Data = Data()) throws {
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if (200..<300).contains(status) { return }
        if status == 401 { throw ServerError.login }
        if status == 404 { throw ServerError.missing }
        let reply = try? JSONDecoder().decode([String: String].self, from: data)
        throw ServerError.refused(reply?["error"] ?? "Servern svarade med fel \(status).")
    }

    @discardableResult
    private func load(_ method: String, _ path: String, _ body: [String: Any]? = nil) async throws -> Data {
        let data: Data
        let response: URLResponse
        do { (data, response) = try await URLSession.shared.data(for: request(method, path, body)) } catch { throw ServerError.unreachable }
        try check(response, data)
        return data
    }

    private func get<T: Decodable>(_ path: String) async throws -> T {
        try JSONDecoder().decode(T.self, from: await load("GET", path))
    }

    func messages(_ chat: String) async throws -> [Message] { try await get("/api/bots/\(chat)/messages?limit=80") }
    /// Märket gör att servern känner igen meddelandet om det skickas en gång till för att nätet dog.
    func send(_ text: String, files: [String] = [], key: String, to chat: String) async throws {
        try await load("POST", "/api/bots/\(chat)/messages", ["text": text, "files": files, "key": key])
    }

    /// Laddar upp en bild och ger namnet den fick.
    func upload(_ picture: Data) async throws -> String {
        var post = request("POST", "/api/files")
        post.setValue("image/jpeg", forHTTPHeaderField: "Content-Type")
        let data: Data
        let response: URLResponse
        do { (data, response) = try await URLSession.shared.upload(for: post, from: picture) } catch { throw ServerError.unreachable }
        do { try check(response, data) } catch ServerError.missing {
            throw ServerError.refused("Butlern kan inte ta emot bilder än. Han behöver uppdateras först.")
        }
        guard let name = (try? JSONDecoder().decode([String: String].self, from: data))?["file"] else { throw ServerError.unreachable }
        return name
    }

    func file(_ path: String) async throws -> Data {
        guard path.hasPrefix("/api/files/") else { throw ServerError.missing }
        return try await load("GET", path)
    }

    func markRead(_ chat: String) async { _ = try? await load("POST", "/api/bots/\(chat)/read") }
    func react(_ reaction: String?, to message: Int, in chat: String) async throws {
        try await load("PUT", "/api/bots/\(chat)/messages/\(message)/reaction", ["reaction": reaction.map { $0 as Any } ?? NSNull()])
    }

    func mainStatus() async throws -> Status? {
        let bots: [Status] = try await get("/api/bots")
        return bots.first { $0.id == Self.main }
    }

    func threads() async throws -> [ChatThread] { try await get("/api/threads") }
    func create(_ brain: Brain, text: String, files: [String] = [], key: String) async throws -> ChatThread {
        let body: [String: Any] = ["model": brain.rawValue, "text": text, "files": files, "key": key]
        return try JSONDecoder().decode(ChatThread.self, from: await load("POST", "/api/threads", body))
    }
    func rename(_ thread: String, to title: String) async throws { try await load("PATCH", "/api/threads/\(thread)", ["title": title]) }
    func delete(_ thread: String) async throws { try await load("DELETE", "/api/threads/\(thread)") }

    /// Så länge appen syns behöver servern inte skicka notiser.
    func present(_ visible: Bool) async { _ = try? await load("POST", "/api/presence", ["visible": visible]) }

    /// Servern svarar först när Butlern är klar.
    func answerRequest(_ chat: String) -> URLRequest { request("GET", "/api/bots/\(chat)/answer") }

    func events() async throws -> AsyncLineSequence<URLSession.AsyncBytes> {
        let (bytes, response) = try await URLSession.shared.bytes(for: request("GET", "/api/events"))
        try check(response)
        return bytes.lines
    }
}

/// Nyckeln ligger i telefonens nyckelring, aldrig i filer eller i koden.
enum Keychain {
    private static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "butlern",
        kSecAttrAccount as String: "server",
    ]

    static func load() -> Server? {
        var item: CFTypeRef?
        let search = query.merging([kSecReturnData as String: true]) { $1 }
        guard SecItemCopyMatching(search as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return try? JSONDecoder().decode(Server.self, from: data)
    }

    static func save(_ server: Server?) {
        SecItemDelete(query as CFDictionary)
        guard let server, let data = try? JSONEncoder().encode(server) else { return }
        let item = query.merging([
            kSecValueData as String: data,
            // iOS kan starta appen med ett svar medan telefonen är låst. Då måste nyckeln gå att läsa.
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]) { $1 }
        SecItemAdd(item as CFDictionary, nil)
    }
}

/// När signeringen går ut. Finns bara i en app som är installerad på en riktig telefon.
enum Signing {
    static let expires: Date? = {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8)), start.lowerBound < end.upperBound
        else { return nil }
        let plist = try? PropertyListSerialization.propertyList(from: data[start.lowerBound..<end.upperBound], format: nil)
        return (plist as? [String: Any])?["ExpirationDate"] as? Date
    }()
}
