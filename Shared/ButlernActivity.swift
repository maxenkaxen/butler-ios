import ActivityKit
import Foundation

/// Det som Dynamic Island och låsskärmen visar medan Butlern jobbar i Chatt, Bild eller Kod.
struct ButlernActivity: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var doing: String
        /// Flockens form. Appen byter den varje sekund så länge den får köra.
        var pose: Int
        var answer: String?
    }

    let chat: String
    let since: Date
    /// "code", "screenshot", "camera" eller nil för vanlig chatt.
    var kind: String? = nil
    /// Rubrik som syns i Dynamic Island (t.ex. projektets namn i Kod eller "Skärmbild").
    var title: String? = nil
    /// Kort sammanfattning av Maxs fråga medan Butlern jobbar.
    var prompt: String? = nil

    var isCode: Bool { kind == "code" }
    var isScreenshot: Bool { kind == "screenshot" }
    var isCamera: Bool { kind == "camera" }
    var isImage: Bool { isScreenshot || isCamera }

    var badgeTitle: String {
        if let title, !title.isEmpty { return title }
        switch kind {
        case "screenshot": return "Skärmbild"
        case "camera": return "Kamera"
        case "code": return "Kod"
        default: return "Butlern"
        }
    }

    var symbolName: String {
        switch kind {
        case "screenshot": return "viewfinder"
        case "camera": return "camera.aperture"
        case "code": return "chevron.left.forwardslash.chevron.right"
        default: return "sparkles"
        }
    }

    var link: URL? { URL(string: isCode ? "butlern://code/\(chat)" : "butlern://chat/\(chat)") }
}
