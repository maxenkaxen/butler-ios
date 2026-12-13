import ActivityKit
import Foundation

/// Det som Dynamic Island och låsskärmen visar medan Butlern jobbar.
struct ButlernActivity: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var doing: String
        /// Flockens form. Appen byter den varje sekund så länge den får köra.
        var pose: Int
        var answer: String?
    }

    let chat: String
    let since: Date

    var link: URL? { URL(string: "butlern://chat/\(chat)") }
}
