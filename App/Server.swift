import Foundation
import Security

struct Message: Decodable, Identifiable, Equatable {
    let id: Int
    let bot: String
    let role: String
    let text: String
}

struct ServerEvent: Decodable {
    let type: String
    let bot: String?
    let turn: String?
    let doing: String?
    let text: String?
    let message: Message?

    /// En rad ur serverns händelseström. Pingar och annat än data ger nil.
    init?(line: String) {
        guard line.hasPrefix("data:"),
              let event = try? JSONDecoder().decode(ServerEvent.self, from: Data(line.dropFirst(5).utf8))
        else { return nil }
        self = event
    }
}

enum ServerError: Error { case login, refused(String), unreachable }

/// Adressen och nyckeln ur länken som Butlern skickar på /app.
struct Server: Codable, Equatable {
    static let bot = "butlern"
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

    private func request(_ path: String, body: [String: String]? = nil, post: Bool = false) -> URLRequest {
        var request = URLRequest(url: URL(string: path, relativeTo: base)!)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if post { request.httpMethod = "POST" }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try? JSONEncoder().encode(body)
        }
        return request
    }

    private func check(_ response: URLResponse, _ data: Data = Data()) throws {
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 { throw ServerError.login }
        guard (200..<300).contains(status) else {
            let reply = try? JSONDecoder().decode([String: String].self, from: data)
            throw ServerError.refused(reply?["error"] ?? "Servern svarade med fel \(status).")
        }
    }

    private func load(_ request: URLRequest) async throws -> Data {
        let data: Data
        let response: URLResponse
        do { (data, response) = try await URLSession.shared.data(for: request) } catch { throw ServerError.unreachable }
        try check(response, data)
        return data
    }

    func messages() async throws -> [Message] {
        try JSONDecoder().decode([Message].self, from: await load(request("/api/bots/\(Self.bot)/messages?limit=50")))
    }

    func send(_ text: String) async throws {
        _ = try await load(request("/api/bots/\(Self.bot)/messages", body: ["text": text], post: true))
    }

    func markRead() async {
        _ = try? await load(request("/api/bots/\(Self.bot)/read", post: true))
    }

    func events() async throws -> AsyncLineSequence<URLSession.AsyncBytes> {
        let (bytes, response) = try await URLSession.shared.bytes(for: request("/api/events"))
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
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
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
