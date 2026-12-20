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

enum WatchCommand: Equatable {
    case first, next, reset
    case decide(String, Bool)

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
