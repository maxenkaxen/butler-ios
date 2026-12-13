import ActivityKit
import Foundation

/// Det som Dynamic Island och låsskärmen visar medan Butlern jobbar i Chatt eller Kod.
struct ButlernActivity: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var doing: String
        /// Flockens form. Appen byter den varje sekund så länge den får köra.
        var pose: Int
        var answer: String?
    }

    let chat: String
    let since: Date
    /// "code" för kodprojekt, annars vanlig chatt.
    var kind: String?
    /// Rubrik som syns i Dynamic Island (t.ex. projektets namn i Kod).
    var title: String?

    var isCode: Bool { kind == "code" }
    var link: URL? { URL(string: isCode ? "butlern://code/\(chat)" : "butlern://chat/\(chat)") }
}
