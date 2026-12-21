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
    /// Saker under svaret som väntar på att Max trycker.
    var cards: [Card]?
    /// Två korta svar som Max kan trycka på i stället för att skriva.
    var replies: [String]?
    /// Var meddelandet kom ifrån, t.ex. "klocka".
    var source: String?
}

struct Mail: Codable, Equatable {
    var to: String
    var subject: String
    var body: String
}

/// Ett mejl som Max kan skicka, eller en fråga att svara ja eller nej på.
struct Card: Codable, Identifiable, Equatable {
    enum State: String, Codable {
        case waiting = "väntar", running = "pågår", done = "klar", no = "nej", old = "gammal", failed = "fel"
    }
    let id: Int
    let title: String
    let text: String
    var state: State
    var mail: Mail?
    /// Varför det inte går att säga ja just nu.
    var blocked: String?
    /// Bara projektförslag har en separat instruktion till den som gör jobbet.
    var instruction: String?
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
    /// Samma namn i modellväljaren och under rutinerna.
    static func displayName(_ id: String) -> String {
        if let company = Brain(rawValue: id) { return company.name }
        for company in allCases {
            if let model = company.models.first(where: { $0.id == id }) {
                return "\(company.name) \(model.name)"
            }
        }
        return id
    }

    /// Det som väljs i Kod tills Max trycker på ett annat.
    var usual: BrainModel? { self == .gpt ? models.last : models.first }
    var models: [BrainModel] {
        switch self {
        case .auto: []
        case .claude: [
            BrainModel(id: "claude-sonnet-5-5", name: "Sonnet 5.5", note: "Snabb och bra på det mesta"),
            BrainModel(id: "claude-opus-5-5", name: "Opus 5.5", note: "Starkast, tar lite längre tid"),
        ]
        case .gpt: [
            BrainModel(id: "gpt-6.1-terra", name: "6.1 Terra", note: "Lättast, för enkla frågor"),
            BrainModel(id: "gpt-6.2-sol", name: "6.2 Sol", note: "Snabb och bra på det mesta"),
            BrainModel(id: "gpt-6.3-astra", name: "6.3 Astra", note: "Starkast, för svåra saker"),
        ]
        case .gemini: [
            BrainModel(id: "gemini-4-hydrogen", name: "Hydrogen", note: "Snabbast, runt 5 sekunder"),
            BrainModel(id: "gemini-4-neon", name: "Neon", note: "Tänker mer, runt 7 sekunder"),
            BrainModel(id: "gemini-4-carbon", name: "Carbon", note: "Starkast, runt 20 sekunder"),
        ]
        }
    }
}

struct BrainModel: Identifiable, Equatable {
    let id: String
    let name: String
    let note: String
}

/// En egen chatt, med egen historik och nivå.
struct ChatThread: Decodable, Identifiable, Equatable {
    let id: String
    var title: String
    var model: String? = nil
    var level: ChatLevel? = nil
    let updated: Double
    let unread: Int
    let turn: String?
    let doing: String?
    var meeting: CouncilMeeting? = nil
    var pinned: Bool? = nil
    var last: String? = nil

    var isPinned: Bool { pinned == true }
    var date: Date { Date(timeIntervalSince1970: updated / 1000) }
}

/// Vad Butlern gör i en chatt just nu.
struct Status: Decodable, Equatable {
    let id: String
    let unread: Int
    let turn: String?
    let doing: String?
    var meeting: CouncilMeeting? = nil
}

struct ServerEvent: Decodable {
    let type: String
    let bot: String?
    let turn: String?
    let doing: String?
    var meeting: CouncilMeeting? = nil
    let text: String?
    let message: Message?
    let id: Int?
    let reaction: String?
    let mood: String?
    let card: Card?
    /// Servern skickar notisen själv, eller så ska det inte bli någon.
    let quiet: Bool?

    /// En rad ur serverns händelseström. Pingar och annat än data ger nil.
    init?(line: String) {
        guard line.hasPrefix("data:"),
              let event = try? JSONDecoder().decode(ServerEvent.self, from: Data(line.dropFirst(5).utf8))
        else { return nil }
        self = event
    }
}

struct PcTransfer: Decodable, Equatable {
    let path: String
    let files: Int
}

struct WatchNotice: Codable, Equatable {
    let id: Int
    let ts: Int
    let text: String
}

/// En notis som servern har sparat åt mobilen, eftersom appen inte kan få pushnotiser.
struct PhoneNotice: Codable, Equatable {
    let id: Int
    let ts: Int
    let title: String
    let body: String
    let link: String
    let tag: String
}

struct MemoryImportItem: Decodable, Identifiable, Equatable {
    let id: Int
    let text: String
    let topic: String
    let kind: String
    let factText: String?
    let decision: String?
}

struct MemoryImport: Decodable, Identifiable, Equatable {
    let id: Int
    let ts: Int
    let source: String
    let status: String
    let error: String?
    let known: Int
    let items: [MemoryImportItem]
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

    func messages(_ chat: String, limit: Int = 80, before: Int? = nil) async throws -> [Message] {
        let boundary = before.map { "&before=\($0)" } ?? ""
        return try await get("/api/bots/\(chat)/messages?limit=\(limit)\(boundary)")
    }
    /// Märket gör att servern känner igen meddelandet om det skickas en gång till för att nätet dog.
    func send(_ text: String, files: [String] = [], key: String, to chat: String, invite: CouncilInvite? = nil) async throws {
        var body: [String: Any] = ["text": text, "files": files, "key": key]
        if let invite { body["invite"] = invite.body }
        let action = invite == nil ? "messages" : "council"
        try await load("POST", "/api/bots/\(chat)/\(action)", body)
    }

    func stopCouncil(_ chat: String) async throws {
        try await load("POST", "/api/bots/\(chat)/stop-council", [:])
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

    func bots() async throws -> [BotProfile] { try await get("/api/bots") }
    func createBot(_ body: [String: Any]) async throws -> BotProfile {
        try JSONDecoder().decode(BotProfile.self, from: await load("POST", "/api/bots", body))
    }
    func updateBot(_ id: String, _ body: [String: Any]) async throws -> BotProfile {
        try JSONDecoder().decode(BotProfile.self, from: await load("PATCH", "/api/bots/\(id)", body))
    }
    func deleteBot(_ id: String) async throws { try await load("DELETE", "/api/bots/\(id)") }
    func resetBot(_ id: String) async throws { try await load("POST", "/api/bots/\(id)/reset") }

    func setNotices(_ bot: String, _ mode: NoticeMode) async throws { try await load("PUT", "/api/bots/\(bot)/notices", ["mode": mode.rawValue]) }
    /// Sant när notiserna har slutat nå telefonen.
    func noticesLost() async throws -> Bool {
        struct Health: Decodable { let state: String }
        let health: Health = try await get("/api/push/health")
        return health.state == "tyst" || health.state == "av"
    }

    /// Det boten har gjort på eget initiativ, det senaste först.
    func initiatives(_ bot: String) async throws -> [BotInitiative] { try await get("/api/bots/\(bot)/initiatives") }

    func threads() async throws -> [ChatThread] { try await get("/api/threads") }
    func opener() async throws -> String? {
        struct Reply: Decodable { let text: String? }
        let reply: Reply = try await get("/api/opener")
        let trimmed = reply.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }
    func create(_ level: ChatLevel, text: String, files: [String] = [], key: String, opener: String? = nil, invite: CouncilInvite? = nil) async throws -> ChatThread {
        var body: [String: Any] = ["level": level.rawValue, "text": text, "files": files, "key": key]
        if let opener, !opener.isEmpty { body["opener"] = opener }
        if let invite { body["invite"] = invite.body }
        let path = invite == nil ? "/api/threads" : "/api/threads/council/new"
        return try JSONDecoder().decode(ChatThread.self, from: await load("POST", path, body))
    }
    func rename(_ thread: String, to title: String) async throws { try await load("PATCH", "/api/threads/\(thread)", ["title": title]) }
    func setLevel(_ thread: String, _ level: ChatLevel) async throws -> ChatThread {
        try JSONDecoder().decode(ChatThread.self, from: await load("PATCH", "/api/threads/\(thread)", ["level": level.rawValue]))
    }
    func setPinned(_ thread: String, pinned: Bool) async throws { try await load("PATCH", "/api/threads/\(thread)", ["pinned": pinned]) }
    func autoTitle(_ thread: String) async { _ = try? await load("POST", "/api/threads/\(thread)/autotitle") }
    func delete(_ thread: String) async throws { try await load("DELETE", "/api/threads/\(thread)") }
    func resetMain() async throws { try await load("POST", "/api/bots/\(Self.main)/reset") }

    /// Ett mejl skickas precis som det står här, alltså som Max såg det när han tryckte.
    func answer(_ card: Int, yes: Bool, mail: Mail?) async throws -> Card {
        struct Reply: Decodable { let card: Card }
        var body: [String: Any] = ["yes": yes]
        if let mail { body["mail"] = ["to": mail.to, "subject": mail.subject, "body": mail.body] }
        return try JSONDecoder().decode(Reply.self, from: await load("POST", "/api/cards/\(card)", body)).card
    }

    func routines() async throws -> [Routine] { try await get("/api/routines") }
    func change(routine: String, _ edits: [String: Any]) async throws { try await load("PATCH", "/api/routines/\(routine)", edits) }
    func delete(routine: String) async throws { try await load("DELETE", "/api/routines/\(routine)") }

    func ongoing() async throws -> OngoingSnapshot { try await get("/api/ongoing") }

    static func callBody(
        text: String,
        history: [CallPair],
        localVoice: Bool,
        voice: String? = nil,
        display: String? = nil,
        source: String? = nil,
        asked: String? = nil,
        id: String? = nil
    ) -> [String: Any] {
        let earlier = history.suffix(6).map { ["question": $0.question, "answer": $0.answer] }
        var body: [String: Any] = ["text": text, "history": earlier, "localVoice": localVoice]
        if let voice, !localVoice { body["voice"] = voice }
        if let display { body["display"] = display }
        if let source { body["source"] = source }
        if let asked { body["asked"] = asked }
        if let id { body["id"] = id }
        return body
    }

    /// display "text": svaret visas bara på skärmen och servern gör inget ljud.
    func call(
        _ text: String,
        history: [CallPair],
        localVoice: Bool,
        voice: String? = nil,
        display: String? = nil,
        source: String? = nil,
        asked: String? = nil,
        id: String? = nil
    ) async throws -> CallReply {
        let body = Self.callBody(
            text: text,
            history: history,
            localVoice: localVoice,
            voice: voice,
            display: display,
            source: source,
            asked: asked,
            id: id
        )
        let result = try await load("POST", "/api/call", body)
        return try JSONDecoder().decode(CallReply.self, from: result)
    }

    /// En rad ur NDJSON-strömmen för ett textsamtal.
    enum CallStreamEvent: Equatable {
        case doing(String)
        case partial(String)
        case reply(CallReply)
        case error(String)
        case ignore
    }

    static func parseCallLine(_ line: String) throws -> CallStreamEvent {
        guard let data = line.data(using: .utf8),
              let row = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return .ignore }
        if let doing = row["doing"] as? String { return .doing(doing) }
        if let words = row["partial"] as? String { return .partial(words) }
        if let reason = row["error"] as? String { return .error(reason) }
        if row["text"] != nil { return .reply(try JSONDecoder().decode(CallReply.self, from: data)) }
        return .ignore
    }

    /// Samtal där svaret bara visas som text. Orden kommer i hela ord medan Butlern skriver,
    /// live-status visar verktygen som används, och en äldre server som skickar allt på en gång fungerar också.
    func callWriting(
        _ text: String,
        history: [CallPair],
        doing: @escaping @MainActor (String) -> Void = { _ in },
        partial: @escaping @MainActor (String) -> Void
    ) async throws -> CallReply {
        let earlier = history.suffix(6).map { ["question": $0.question, "answer": $0.answer] }
        var asking = request("POST", "/api/call", [
            "text": text,
            "history": earlier,
            "localVoice": true,
            "display": "text",
            "status": true,
        ])
        asking.setValue("application/x-ndjson", forHTTPHeaderField: "Accept")
        let bytes: URLSession.AsyncBytes
        let response: URLResponse
        do { (bytes, response) = try await URLSession.shared.bytes(for: asking) } catch { throw ServerError.unreachable }
        let kind = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Type") ?? ""
        do {
            guard kind.contains("ndjson") else {
                var data = Data()
                for try await byte in bytes { data.append(byte) }
                try check(response, data)
                return try JSONDecoder().decode(CallReply.self, from: data)
            }
            for try await line in bytes.lines {
                switch try Self.parseCallLine(line) {
                case .doing(let text): await doing(text)
                case .partial(let words): await partial(words)
                case .error(let reason): throw ServerError.refused(reason)
                case .reply(let reply): return reply
                case .ignore: continue
                }
            }
        } catch let error as ServerError { throw error } catch let error as DecodingError { throw error } catch {
            throw ServerError.unreachable
        }
        throw ServerError.unreachable
    }

    /// Sparar samtalet i chatten och returnerar id:t för chatten det sparades i.
    @discardableResult
    func saveCall(_ id: String, chat: String?, pairs: [CallPair], final: Bool = false) async throws -> String? {
        var body: [String: Any] = ["id": id, "pairs": pairs.map { ["question": $0.question, "answer": $0.answer] }]
        if let chat { body["chat"] = chat }
        if final { body["final"] = true }
        let data = try await load("POST", "/api/call/save", body)
        guard !data.isEmpty else { return chat }
        struct Saved: Decodable { let chat: String? }
        return (try? JSONDecoder().decode(Saved.self, from: data))?.chat ?? chat
    }

    func projects() async throws -> [CodeProject] { try await get("/api/code") }
    func project(_ id: String) async throws -> CodeProject { try await get("/api/code/\(id)") }
    func archive(_ project: CodeProject) async throws -> Data {
        try await load("GET", "/api/code/\(project.id)/archive?revision=\(project.revision)")
    }
    func sendCodeToPc(_ project: CodeProject) async throws -> PcTransfer {
        try JSONDecoder().decode(PcTransfer.self, from: await load("POST", "/api/code/\(project.id)/send-pc?revision=\(project.revision)"))
    }
    func updateCode(_ id: String?, _ body: [String: Any]) async throws -> CodeProject? {
        let path = id.map { "/api/code/\($0)" } ?? "/api/code"
        let data = try await load("POST", path, body)
        return try JSONDecoder().decode(CodeProject?.self, from: data)
    }
    func stop(job: Int) async throws -> OngoingSnapshot {
        try JSONDecoder().decode(OngoingSnapshot.self, from: await load("POST", "/api/ongoing/jobs/\(job)/stop"))
    }
    func retry(job: Int) async throws -> OngoingSnapshot {
        try JSONDecoder().decode(OngoingSnapshot.self, from: await load("POST", "/api/ongoing/jobs/\(job)/retry"))
    }

    func watchNotices() async throws -> [WatchNotice] {
        struct Reply: Decodable { let notices: [WatchNotice] }
        let reply: Reply = try await get("/api/klocka/besked")
        return reply.notices
    }

    func finishWatchNotices(_ ids: [Int]) async throws {
        guard !ids.isEmpty else { return }
        try await load("POST", "/api/klocka/besked/klar", ["ids": ids])
    }

    func phoneNotices() async throws -> [PhoneNotice] {
        struct Reply: Decodable { let notices: [PhoneNotice] }
        let reply: Reply = try await get("/api/mobil/notiser")
        return reply.notices
    }

    func finishPhoneNotices(_ ids: [Int]) async throws {
        guard !ids.isEmpty else { return }
        try await load("POST", "/api/mobil/notiser/klar", ["ids": ids])
    }

    private static let importUnavailable = "Butlern kan inte importera minnen än. Han behöver uppdateras först."

    @discardableResult
    private func loadImport(_ method: String, _ path: String, _ body: [String: Any]? = nil) async throws -> Data {
        do {
            return try await load(method, path, body)
        } catch ServerError.missing {
            throw ServerError.refused(Self.importUnavailable)
        }
    }

    func startImport(source: String, text: String) async throws -> Int {
        struct Reply: Decodable { let id: Int }
        let data = try await loadImport("POST", "/api/minnen/import", ["source": source, "text": text])
        return try JSONDecoder().decode(Reply.self, from: data).id
    }

    func memoryImport() async throws -> MemoryImport? {
        struct Reply: Decodable {
            let current: MemoryImport?
            enum CodingKeys: String, CodingKey { case current = "import" }
        }
        let data = try await loadImport("GET", "/api/minnen/import")
        return try JSONDecoder().decode(Reply.self, from: data).current
    }

    func decideImport(_ id: Int, all: Bool) async throws {
        try await load("POST", "/api/minnen/import/\(id)/beslut", ["alla": all])
    }

    func decideImport(_ id: Int, items: [(id: Int, ja: Bool)]) async throws {
        let rows: [[String: Any]] = items.map { item -> [String: Any] in
            ["id": item.id, "ja": item.ja]
        }
        try await load("POST", "/api/minnen/import/\(id)/beslut", ["items": rows])
    }

    func discardImport(_ id: Int) async throws {
        try await load("DELETE", "/api/minnen/import/\(id)")
    }

    /// Så länge appen syns behöver servern inte skicka notiser.
    func present(_ visible: Bool) async { _ = try? await load("POST", "/api/presence", ["visible": visible]) }

    /// Servern svarar först när Butlern är klar.
    func answerRequest(_ chat: String) -> URLRequest { request("GET", "/api/bots/\(chat)/answer") }
    func codeAnswerRequest(_ project: String) -> URLRequest { request("GET", "/api/code/\(project)/answer") }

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

    @discardableResult
    static func save(_ server: Server?) -> Bool {
        guard let server else {
            let removed = SecItemDelete(query as CFDictionary)
            return removed == errSecSuccess || removed == errSecItemNotFound
        }
        guard let data = try? JSONEncoder().encode(server) else { return false }
        let fields: [String: Any] = [
            kSecValueData as String: data,
            // iOS kan starta appen med ett svar medan telefonen är låst.
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let result = SecItemUpdate(query as CFDictionary, fields as CFDictionary)
        if result == errSecItemNotFound {
            let item = query.merging(fields) { $1 }
            return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
        }
        return result == errSecSuccess
    }
}
