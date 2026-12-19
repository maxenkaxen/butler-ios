import Foundation

/// Formerna på molnen, samma nycklar som servern.
enum BotShape: String, CaseIterable, Codable, Identifiable, Equatable {
    case cloud, drop, lighthouse, shell, star, dog

    var id: String { rawValue }

    var label: String {
        switch self {
        case .cloud: "Moln"
        case .drop: "Droppe"
        case .lighthouse: "Fyr"
        case .shell: "Snäcka"
        case .star: "Stjärna"
        case .dog: "Hund"
        }
    }

    /// Bottar från förra versionen får den form som ligger närmast.
    static func of(_ key: String) -> BotShape {
        switch key {
        case "pebble", "circle": .drop
        case "squircle": .shell
        case "pentagon": .star
        default: BotShape(rawValue: key) ?? .cloud
        }
    }
}

/// Vilket uttryck figurens ögon visar just nu.
enum BotExpression: String, Equatable, CaseIterable {
    case idle, happy, thinking, sleep, wink, surprised, curious, sad, notify

    static func from(state: String, mood: String?) -> BotExpression {
        if state == "dots" || state == "work" { return .thinking }
        if state == "sleep" { return .sleep }
        if let mood {
            switch mood.lowercased() {
            case "laugh", "love", "happy": return .happy
            case "wink": return .wink
            case "surprised": return .surprised
            case "curious": return .curious
            case "sad": return .sad
            default: break
            }
        }
        if state == "notify" { return .notify }
        return .idle
    }
}

struct BotLast: Codable, Equatable {
    let text: String
    let ts: Double
    let role: String
}

/// En bot med eget ämne, egen chatt och egna uppdrag.
/// När en bot får säga till om sådant den skriver själv. Svar på Max frågor plingar alltid direkt.
enum NoticeMode: String, Codable, CaseIterable, Identifiable {
    case direct = "direkt", evening = "kvall", silent = "tyst"
    var id: String { rawValue }

    var name: String {
        switch self {
        case .direct: "Direkt"
        case .evening: "På kvällen"
        case .silent: "Tyst"
        }
    }

    func note(_ bot: String) -> String {
        switch self {
        case .direct: "\(bot) plingar så fort det finns något nytt."
        case .evening: "Allt nytt kommer i en enda notis klockan 19."
        case .silent: "Inga notiser. Det nya ligger kvar som oläst i appen. Påminnelser du har bett om kommer ändå."
        }
    }
}

struct BotProfile: Decodable, Identifiable, Equatable {
    let id: String
    var name: String
    var shape: String
    var persona: String
    var brain: String? = nil
    var level: ChatLevel? = nil
    /// Nivå för schemalagda körningar. Ändras inte när nivån byts i chatten.
    var scheduleLevel: ChatLevel? = nil
    /// Vad boten gör, på en rad.
    var about: String? = nil
    var featured: Bool? = nil
    var builtin: Bool? = nil
    var state: String? = nil
    var turn: String? = nil
    var doing: String? = nil
    var meeting: CouncilMeeting? = nil
    var unread: Int? = nil
    var last: BotLast? = nil
    /// När bottens egna nyheter blir en notis. Saknas tills servern är uppdaterad.
    var notices: NoticeMode? = nil

    var isMainButler: Bool { id == Server.main || brain == "butler" }
    var botShape: BotShape { BotShape.of(shape) }

    var stateName: String { state ?? "idle" }
    var unreadCount: Int { unread ?? 0 }
    var expression: BotExpression { BotExpression.from(state: stateName, mood: nil) }
    var effectiveScheduleLevel: ChatLevel { scheduleLevel ?? level ?? .vind }

    /// Raden under namnet: det korta ämnet, annars beskrivningen.
    var line: String {
        let short = about?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return short.isEmpty ? persona.trimmingCharacters(in: .whitespacesAndNewlines) : short
    }
}

/// Det Max fyller i när han skapar eller ändrar en bot.
struct BotDraft: Equatable {
    var name = ""
    var shape = BotShape.cloud
    var level = ChatLevel.vind
    var scheduleLevel = ChatLevel.vind
    var persona = ""
    /// Himlen betyder stranden för en bot.
    var backdrop = Backdrop.sky

    init() {}

    init(bot: BotProfile, backdrop: Backdrop) {
        name = bot.name
        shape = bot.botShape
        level = bot.level ?? .vind
        scheduleLevel = bot.effectiveScheduleLevel
        persona = bot.persona
        self.backdrop = backdrop
    }

    var cleanName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    var cleanPersona: String { persona.trimmingCharacters(in: .whitespacesAndNewlines) }
    var valid: Bool {
        (1...30).contains(cleanName.utf16.count) && (10...1500).contains(cleanPersona.utf16.count)
    }

    var validationNote: String? {
        if cleanName.isEmpty { return "Skriv ett namn på boten." }
        if cleanName.utf16.count > 30 { return "Namnet får vara högst 30 tecken." }
        if cleanPersona.utf16.count < 10 { return "Skriv lite mer om vad den ska göra." }
        if cleanPersona.utf16.count > 1500 { return "Beskrivningen får vara högst 1500 tecken." }
        return nil
    }

    func body() -> [String: Any] {
        ["name": cleanName, "shape": shape.rawValue, "level": level.rawValue, "scheduleLevel": scheduleLevel.rawValue, "persona": cleanPersona]
    }
}
