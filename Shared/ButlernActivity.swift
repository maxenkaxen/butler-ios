import ActivityKit
import Foundation

/// Det som Dynamic Island och låsskärmen visar medan Butlern jobbar i Chatt eller Bild.
struct ButlernActivity: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var doing: String
        /// Flockens form. Appen byter den varje sekund så länge den får köra.
        var pose: Int
        var answer: String?
    }

    let chat: String
    let since: Date
    /// "screenshot", "camera" eller nil för vanlig chatt.
    var kind: String? = nil
    /// Rubrik som syns i Dynamic Island (t.ex. "Skärmbild").
    var title: String? = nil
    /// Kort sammanfattning av Maxs fråga medan Butlern jobbar.
    var prompt: String? = nil

    var isScreenshot: Bool { kind == "screenshot" }
    var isCamera: Bool { kind == "camera" }
    var isImage: Bool { isScreenshot || isCamera }

    var badgeTitle: String {
        if let title, !title.isEmpty { return title }
        switch kind {
        case "screenshot": return "Skärmbild"
        case "camera": return "Kamera"
        default: return "Butlern"
        }
    }

    var symbolName: String {
        switch kind {
        case "screenshot": return "viewfinder"
        case "camera": return "camera.aperture"
        default: return "sparkles"
        }
    }

    var link: URL? { URL(string: "butlern://chat/\(chat)") }
}
