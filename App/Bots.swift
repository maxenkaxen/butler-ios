import Foundation

/// De fem minimalistiska, skulpturala formerna för karaktärerna (samma nycklar som servern).
enum BotShape: String, CaseIterable, Codable, Identifiable, Equatable {
    case cloud, pebble, squircle, circle, pentagon

    var id: String { rawValue }

    var label: String {
        switch self {
        case .cloud: "Moln"
        case .pebble: "Sten"
        case .squircle: "Kudde"
        case .circle: "Måne"
        case .pentagon: "Blomma"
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

/// En egen karaktär/bot på servern med egen personlighet, samtalshistorik, modell och valfri daglig tid.
struct BotProfile: Decodable, Identifiable, Equatable {
    let id: String
    var name: String
    var shape: String
    var color: String
    var brain: String
    var persona: String
    var checkin: String?
    var featured: Bool? = nil
    var builtin: Bool? = nil
    var state: String? = nil
    var turn: String? = nil
    var doing: String? = nil
    var unread: Int? = nil
    var last: BotLast? = nil

    var isMainButler: Bool { id == Server.main || brain == "butler" }
    var botShape: BotShape { BotShape(rawValue: shape) ?? .cloud }
    var brainChoice: Brain { Brain(rawValue: brain) ?? .auto }
    // En egen rytm per karaktär så att figurerna inte blinkar i kör.
    var motionOffset: Double {
        Double(id.utf8.reduce(0) { ($0 * 31 + Int($1)) % 4200 }) / 1000
    }

    var stateName: String { state ?? "idle" }
    var unreadCount: Int { unread ?? 0 }
    var expression: BotExpression { BotExpression.from(state: stateName, mood: nil) }

    var summary: String {
        if let text = last?.text.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
            return text
        }
        return persona.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var checkinSummary: String? {
        guard let checkin, !checkin.isEmpty else { return nil }
        return "Hör av sig \(checkin)"
    }
}

/// Redigerbart utkast för att skapa eller uppdatera en karaktär i appen.
struct BotDraft: Equatable {
    var name: String = ""
    var shape: BotShape = .cloud
    var brain: Brain = .auto
    var persona: String = ""
    var hasCheckin: Bool = false
    var checkinClock: Date = Routine.date("08:00") ?? .now
    var backdrop: Backdrop = .sky
    /// Servern kräver en av sina kända färgkoder; appen ritar figurerna stilrent i vitt.
    var color: String = "#141414"

    init() {}

    init(bot: BotProfile, backdrop: Backdrop) {
        self.name = bot.name
        self.shape = bot.botShape
        self.brain = bot.brainChoice
        self.persona = bot.persona
        self.hasCheckin = bot.checkin != nil
        self.checkinClock = bot.checkin.flatMap { Routine.date($0) } ?? (Routine.date("08:00") ?? .now)
        self.backdrop = backdrop
        self.color = bot.color
    }

    var cleanName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    var cleanPersona: String { persona.trimmingCharacters(in: .whitespacesAndNewlines) }
    var valid: Bool {
        (1...30).contains(cleanName.count) && (10...1500).contains(cleanPersona.count)
    }

    var validationNote: String? {
        if cleanName.isEmpty { return "Skriv ett namn på karaktären." }
        if cleanName.count > 30 { return "Namnet får vara högst 30 tecken." }
        if cleanPersona.count < 10 { return "Beskriv rollen med minst 10 tecken." }
        if cleanPersona.count > 1500 { return "Beskrivningen får vara högst 1500 tecken." }
        return nil
    }

    func body() -> [String: Any] {
        [
            "name": cleanName,
            "shape": shape.rawValue,
            "color": color,
            "brain": brain.rawValue,
            "persona": cleanPersona,
            "checkin": hasCheckin ? Routine.clock(checkinClock) as Any : NSNull(),
        ]
    }
}
