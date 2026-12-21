import Foundation

/// Bara den aktuella Bluetooth-sessionen använder minnet.
struct CharmConversation {
    private var pairs: [CallPair] = []
    private var last: Date?

    func recent(at now: Date) -> [CallPair] {
        guard let last, (0.0..<300.0).contains(now.timeIntervalSince(last)) else { return [] }
        return pairs
    }

    mutating func append(question: String, answer: String, at now: Date) {
        pairs = recent(at: now)
        guard !question.isEmpty, !answer.isEmpty, question.utf16.count <= 2400, answer.utf16.count <= 4000 else { return }
        pairs.append(CallPair(question: question, answer: answer))
        pairs = Array(pairs.suffix(6))
        last = now
    }
}

enum WatchVitalsRequest: String, Equatable {
    case pulse = "P"
    case stress = "S"
    case both = "B"

    var label: String {
        switch self {
        case .pulse: "puls"
        case .stress: "stress"
        case .both: "puls och stress"
        }
    }

    /// Avgör om användaren ber Butlern kolla puls och/eller stress.
    /// Kontrollerar ordgränser så ord som "impuls" och "adress" inte utlöser mätning.
    static func detect(in text: String) -> WatchVitalsRequest? {
        let lower = text.lowercased()
        let words = lower.split { !($0.isLetter || $0.isNumber) }.map(String.init)
        let wantsPulse = words.contains { w in
            w == "puls" || w == "pulsen" || w == "vilopuls" || w == "vilopulsen" ||
            w.hasPrefix("pulsmät") || w.hasPrefix("hjärtfrekvens") ||
            w.hasPrefix("hjärtslag") || w == "bpm"
        } || lower.contains("slag i minuten") || lower.contains("slag per minut")
        let wantsStress = words.contains { w in
            w == "stress" || w.hasPrefix("stress") || w == "hrv"
        }
        switch (wantsPulse, wantsStress) {
        case (true, true): return .both
        case (true, false): return .pulse
        case (false, true): return .stress
        case (false, false): return nil
        }
    }
}

enum WatchVitalsStatus: UInt8, Equatable {
    case ok = 0
    case noContact = 1
    case denied = 2
    case unsupported = 3
    case cancelled = 4
}

struct WatchVitalsReading: Equatable {
    let status: WatchVitalsStatus
    let bpm: Int?
    let stress: Int?
    let stressFromHRV: Bool
    let rmssdMs: Int?
    let quality: Int

    init?(_ bytes: Data) {
        guard bytes.count == 8, bytes[bytes.startIndex] == 0x20 else { return nil }
        let raw = [UInt8](bytes)
        guard let status = WatchVitalsStatus(rawValue: raw[1]) else { return nil }
        self.status = status
        if status == .ok {
            let flags = raw[2]
            let bpmValue = Int(raw[3])
            let stressValue = Int(raw[4])
            let rmssdValue = Int(raw[5]) | (Int(raw[6]) << 8)
            self.bpm = (flags & 0x01) != 0 && (35...220).contains(bpmValue) ? bpmValue : nil
            self.stress = (flags & 0x02) != 0 && (0...100).contains(stressValue) ? stressValue : nil
            self.stressFromHRV = (flags & 0x04) != 0
            self.rmssdMs = (flags & 0x08) != 0 && rmssdValue > 0 ? rmssdValue : nil
            self.quality = min(100, Int(raw[7]))
        } else {
            self.bpm = nil
            self.stress = nil
            self.stressFromHRV = false
            self.rmssdMs = nil
            self.quality = 0
        }
    }

    var summary: String {
        switch status {
        case .ok:
            var parts: [String] = []
            if let bpm { parts.append("puls \(bpm)") }
            if let stress { parts.append("stress \(stress)/100") }
            if let rmssdMs { parts.append("HRV \(rmssdMs) ms") }
            return parts.isEmpty ? "inga värden" : parts.joined(separator: ", ")
        case .noContact: return "ingen pulskontakt"
        case .denied: return "saknar hälsotillstånd"
        case .unsupported: return "sensor saknas"
        case .cancelled: return "avbruten"
        }
    }

    static func stressLevel(_ score: Int) -> String {
        switch score {
        case ..<26: "låg"
        case 26..<51: "måttlig"
        case 51..<76: "förhöjd"
        default: "hög"
        }
    }

    func prompt(for question: String, requested: WatchVitalsRequest) -> String {
        switch status {
        case .ok:
            var parts: [String] = []
            if let bpm { parts.append("puls \(bpm) slag/min") }
            if let stress {
                let source = stressFromHRV ? "beräknad från HRV" : "från klockans stressmätare"
                parts.append("stressnivå \(stress) av 100 (\(Self.stressLevel(stress)), \(source))")
            }
            if let rmssdMs { parts.append("HRV (RMSSD) \(rmssdMs) ms") }
            guard !parts.isEmpty else {
                return "\(question)\n\n[Mätning från klockan just nu gav inga tydliga värden för \(requested.label). Berätta det kort på svenska och föreslå att hålla armen stilla och prova igen.]"
            }
            return "\(question)\n\n[Mätning från klockan just nu: \(parts.joined(separator: ", ")). Svara kort, varmt och naturligt på svenska utifrån mätningen.]"
        case .noContact:
            return "\(question)\n\n[Mätning från klockan just nu misslyckades: klockan fick ingen tydlig pulskontakt mot handleden. Berätta det kort på svenska och föreslå att spänna klockan lite och hålla armen stilla.]"
        case .denied:
            return "\(question)\n\n[Mätning från klockan just nu misslyckades: Butlern saknar tillgång till hälsosensorerna på klockan. Berätta kort på svenska hur man godkänner sensortillstånd på klockan.]"
        case .unsupported:
            return "\(question)\n\n[Mätning från klockan just nu misslyckades: klockans puls- eller stressensor svarade inte. Berätta det kort på svenska.]"
        case .cancelled:
            return question
        }
    }

    static func timedOutPrompt(for question: String) -> String {
        "\(question)\n\n[Klockan hann inte skicka tillbaka någon puls- eller stressmätning i tid. Berätta det kort på svenska.]"
    }
}

/// Vilken bot Max valde på klockan: listans märke och platsen i den, där 1 är första boten.
struct WatchBotChoice: Equatable {
    let list: UInt8
    let index: Int
}

/// Bottarna som klockan kan välja mellan. Butlern själv är alltid förvald och finns inte i listan.
struct WatchBotList: Equatable, Codable {
    let ids: [String]
    let names: [String]

    static let limit = 12
    /// Hela listan ska rymmas i ett enda Bluetooth-paket, så att märket alltid stämmer med det klockan fick.
    static let bytes = 180

    init(_ bots: [(id: String, name: String)], main: String) {
        var ids: [String] = [], names: [String] = []
        for bot in bots where bot.id != main && ids.count < Self.limit {
            let name = Self.clean(bot.name)
            guard !name.isEmpty else { continue }
            let length = 4 + (names + [name]).map { $0.utf8.count + 1 }.reduce(0, +)
            guard length <= Self.bytes else { break }
            ids.append(bot.id)
            names.append(name)
        }
        self.ids = ids
        self.names = names
    }

    /// En rad utan styrtecken och |, högst 15 tecken och 23 byte, så att den ryms på klockans rad.
    static func clean(_ raw: String) -> String {
        let flat = raw.unicodeScalars.map { CharacterSet.controlCharacters.contains($0) || CharacterSet.newlines.contains($0) ? " " : String($0) }
            .joined()
            .replacingOccurrences(of: "|", with: "/")
            .split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
        var name = String(flat.prefix(15))
        while name.utf8.count > 23 { name.removeLast() }
        return name.trimmingCharacters(in: .whitespaces)
    }

    /// Märket räknas fram ur innehållet, så att klockan och mobilen är överens även efter en omstart. Aldrig 0.
    var tag: UInt8 {
        var hash: UInt32 = 2166136261
        for byte in (ids + names).joined(separator: "|").utf8 {
            hash = (hash ^ UInt32(byte)) &* 16777619
        }
        return UInt8(hash % 255) + 1
    }

    /// "L"-meddelandets text: märket och sedan namnen, åtskilda med |.
    var message: String { ([String(tag)] + names).joined(separator: "|") }

    func bot(for choice: WatchBotChoice?) -> (id: String, name: String)? {
        guard let choice, choice.list == tag, choice.index >= 1, choice.index <= ids.count else { return nil }
        return (ids[choice.index - 1], names[choice.index - 1])
    }
}

enum WatchCommand: Equatable {
    case first, next, reset
    /// Klockan väcker mobilen så att den kan hämta notiser.
    case ping
    /// Max tryckte på en notis på klockan och vill öppna den i mobilen.
    case openNotice(Int)
    /// Klockan har försökt visa en notis. 0 betyder att den visades, annars Tizens felkod.
    case noticeShown(Int)
    /// Max avbröt väntan på ett svar på klockan.
    case stop
    case decide(String, Bool)
    case vitals(WatchVitalsReading)

    init?(_ bytes: Data) {
        guard let op = bytes.first else { return nil }
        switch op {
        case 0x10 where bytes.count == 1: self = .first
        case 0x11, 0x12:
            guard bytes.count == 17, let tag = String(bytes: bytes.dropFirst(), encoding: .ascii),
                  tag.allSatisfy(\.isHexDigit) else { return nil }
            self = .decide(tag, op == 0x11)
        case 0x13 where bytes.count == 1: self = .reset
        case 0x14 where bytes.count == 1: self = .next
        case 0x15 where bytes.count == 1: self = .ping
        case 0x16 where (2...19).contains(bytes.count):
            guard let text = String(bytes: bytes.dropFirst(), encoding: .ascii),
                  text.allSatisfy(\.isASCII), text.allSatisfy(\.isNumber), let id = Int(text) else { return nil }
            self = .openNotice(id)
        case 0x19 where bytes.count == 1: self = .stop
        case 0x17 where (2...12).contains(bytes.count):
            guard let text = String(bytes: bytes.dropFirst(), encoding: .ascii),
                  text.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == "-") }), let code = Int(text) else { return nil }
            self = .noticeShown(code)
        case 0x20:
            guard let reading = WatchVitalsReading(bytes) else { return nil }
            self = .vitals(reading)
        default: return nil
        }
    }
}

/// Ett nytt kvitto per visning. Ett svar gäller exakt det kort som lästes.
struct WatchProposal {
    let tag: String
    let card: Card
    let created: Date
    let packet: String

    init?(_ card: Card, index: Int, total: Int, limit: Int, now: Date) {
        guard card.state == .waiting, card.blocked == nil else { return nil }
        var parts = [card.title, card.text]
        if let instruction = card.instruction { parts.append(instruction) }
        if let mail = card.mail {
            parts += ["Till " + mail.to, mail.subject, mail.body]
        }
        let text = parts.filter { !$0.isEmpty }.joined(separator: "\n")
        guard !text.isEmpty, !text.unicodeScalars.contains(where: {
            ($0.value < 32 && ![9, 10, 13].contains($0.value)) ||
            (0x202A...0x202E).contains($0.value) || (0x2066...0x2069).contains($0.value)
        }) else { return nil }
        let nonce = String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(16))
        let body = nonce + "\(index + 1)/\(total) " + text
        // Ett avklippt förslag får aldrig gå att godkänna.
        guard body.utf8.count + 1 <= min(512, limit) else { return nil }
        self.tag = nonce
        self.card = card
        self.created = now
        self.packet = body
    }

    func accepts(_ value: String, current: Card?, now: Date) -> Bool {
        tag == value && current == card && (0.0..<120.0).contains(now.timeIntervalSince(created))
    }
}
