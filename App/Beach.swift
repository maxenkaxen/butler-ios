import SwiftUI

/// Var molnen ligger på sanden. Måtten är tagna från skissen, 402 gånger 874 punkter, och följer sedan skärmen.
enum Beach {
    struct Splash: Equatable {
        let x, y: Double
        let at: Double
    }

    struct Party: Equatable {
        private(set) var choosing = false
        private(set) var ids: [String] = []

        mutating func begin() { choosing = true; ids = [] }
        mutating func toggle(_ id: String) {
            guard choosing else { return }
            if ids.contains(id) { ids.removeAll { $0 == id } }
            else if ids.count < 3 { ids.append(id) }
        }

        mutating func keep(_ available: [String]) {
            ids.removeAll { !available.contains($0) }
            if available.count < 2 { choosing = false; ids = [] }
        }

        var ready: Bool { choosing && (2...3).contains(ids.count) }
    }

    enum Side { case above, left, right }
    struct Spot: Equatable {
        let x, foot, half: CGFloat
        /// Åt vilket håll pratbubblan ligger.
        let side: Side
    }

    private static let sketch = CGSize(width: 402, height: 874)
    private static let few: [[(CGFloat, CGFloat, CGFloat, Side)]] = [
        [(201, 700, 76, .above)],
        [(122, 632, 60, .above), (282, 734, 68, .above)],
        [(108, 592, 54, .above), (300, 650, 58, .above), (178, 780, 68, .above)],
        [(100, 566, 49, .above), (308, 590, 52, .above), (112, 734, 61, .right), (296, 776, 66, .left)],
        [(198, 610, 57, .above), (76, 722, 56, .right), (76, 540, 43, .above), (326, 560, 44, .above), (290, 774, 62, .left)],
        [(198, 610, 57, .above), (76, 722, 56, .right), (76, 540, 43, .above), (326, 560, 44, .above), (198, 812, 60, .above), (324, 716, 55, .left)],
    ]

    /// Den första i listan får den bästa platsen. Fler än sex ger tätare rader.
    static func spots(_ count: Int, in size: CGSize) -> [Spot] {
        guard count > 0 else { return [] }
        let wide = size.width / sketch.width, high = size.height / sketch.height, scale = min(wide, high)
        if count <= few.count {
            return few[count - 1].map { Spot(x: $0.0 * wide, foot: $0.1 * high, half: $0.2 * scale, side: $0.3) }
        }
        let rows = Int((Double(count) / 3).rounded(.up))
        var left = count
        var spots: [Spot] = []
        for row in 0..<rows {
            let here = Int((Double(left) / Double(rows - row)).rounded(.up))
            left -= here
            let depth = CGFloat(row) / CGFloat(max(1, rows - 1))
            let half = (rows > 3 ? 30 : 37) + depth * 8
            for place in 0..<here {
                // Varannan rad är förskjuten, så att ingen ligger rakt bakom någon annan.
                let shift: CGFloat = row % 2 == 0 ? -10 : 10
                let x = sketch.width * (CGFloat(place) + 0.5) / CGFloat(here) + shift
                spots.append(Spot(x: x * wide, foot: (546 + depth * 274) * high, half: half * scale, side: .above))
            }
        }
        return spots
    }

    /// Figuren högst upp i botens chatt, räknat från säkra ytans överkant. Med tangentbordet uppe är den mindre.
    struct Header: Equatable {
        let half, foot, height: CGFloat
        static let resting = Header(half: 42, foot: 98, height: 166)
        static let typing = Header(half: 25, foot: 54, height: 96)
        static func of(keyboard: Bool) -> Header { keyboard ? typing : resting }
    }

    /// Alla figurer för sidan Bottar: på sina platser, eller en av dem överst i sin chatt.
    static func figures(_ bots: [BotProfile], talking: String?, expression: (BotProfile) -> BotExpression, keyboard: Bool, size: CGSize, top: CGFloat, meetings: [BeachMeeting] = [], party: Party = Party(), splash: Splash? = nil,
                        activities: [String: BeachActivity] = [:]) -> [BotFigure] {
        if bots.isEmpty {
            return talking == nil ? [BotFigure(id: "ny", shape: .cloud, expression: .happy, x: size.width / 2, foot: size.height * 0.78, half: 72 * size.width / 402)] : []
        }
        let header = Header.of(keyboard: keyboard)
        let sites = spots(bots.count, in: size)
        return zip(bots, sites).enumerated().map { index, pair in
            let (bot, spot) = pair
            var figure = BotFigure(id: bot.id, shape: bot.botShape, expression: expression(bot), x: spot.x, foot: spot.foot, half: spot.half)
            guard let talking else {
                if party.choosing {
                    if party.ids.contains(bot.id) {
                        figure.half *= 1.07
                        figure.foot -= 7
                        figure.hops = 2
                        figure.expression = .happy
                    } else { figure.shade = 0.6 }
                } else if let meeting = meetings.first(where: { $0.bots.contains(bot.id) }),
                   let peer = bots.firstIndex(where: { $0.id != bot.id && meeting.bots.contains($0.id) }) {
                    let dx = sites[peer].x - spot.x
                    figure.x += max(-8, min(8, dx * 0.06))
                    figure.partner = dx < 0 ? -1 : 1
                } else if bot.unreadCount == 0 && bot.stateName == "idle" {
                    figure.seat = index
                    figure.preferredActivity = activities[bot.id]
                    if let splash, size.width > 0 {
                        figure.splash = splash
                        figure.whereToLook = (splash.x - Double(spot.x / size.width)) * 1.3
                    }
                }
                return figure
            }
            figure.shade = 0.35
            if bot.id == talking {
                figure.x = size.width / 2
                figure.foot = top + header.foot
                figure.half = header.half
                figure.hops = 1
            } else {
                figure.foot += 26
                figure.half *= 0.92
                figure.shown = false
            }
            return figure
        }
    }
}

extension BotProfile {
    /// Det boten säger på stranden när den har något nytt: första meningen, kort.
    var news: String? {
        guard unreadCount > 0, let last, last.role == "assistant" else { return nil }
        let line = RichText.plain(last.text).split(whereSeparator: \.isNewline).first.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? ""
        guard !line.isEmpty else { return "Jag har något nytt" }
        var sentence = line
        line.enumerateSubstrings(in: line.startIndex..., options: .bySentences) { found, _, _, stop in
            if let found { sentence = found }
            stop = true
        }
        let short = sentence.trimmingCharacters(in: CharacterSet(charactersIn: " ."))
        guard short.count > 58 else { return short }
        let cut = short.prefix(56)
        return String(cut.lastIndex(of: " ").map { cut[..<$0] } ?? cut) + "…"
    }
}
