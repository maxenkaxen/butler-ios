import Foundation

/// Det widgeten får veta om bottarna. Appen skriver, widgeten läser. Bara namn, form och senaste raden, aldrig inloggningen.
struct ShelfBot: Codable, Equatable, Identifiable, Sendable {
    let id: String
    let name: String
    let shape: String
    /// Boten har något nytt som Max inte har läst.
    let news: Bool
    let line: String?
}

enum BotShelf {
    static let kind = "se.butlern.widget.bots"

    /// De delade mappar som installationen gav, enligt profilen i appen. Sideloadly lägger till kontots kod i namnen.
    static let groups: [String]? = {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex),
              let plist = try? PropertyListSerialization.propertyList(from: data[start.lowerBound..<end.upperBound], format: nil) as? [String: Any],
              let rights = plist["Entitlements"] as? [String: Any] else { return nil }
        return rights["com.apple.security.application-groups"] as? [String] ?? []
    }()

    static var group: String { groups?.first { $0.hasPrefix("group.se.butlern") } ?? groups?.first ?? "group.se.butlern.app" }

    /// Mappen som appen och widgeten delar. Saknas den har telefonen inte gett appen någon delad mapp.
    static var folder: URL? { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) }

    /// Varför widgeten inte når mappen, i ord.
    static var why: String {
        guard let groups else { return "Appen har ingen installationsprofil." }
        if groups.isEmpty { return "Installationen gav ingen delad mapp." }
        return "Telefonen öppnar inte den delade mappen."
    }
    private static var file: URL? { folder?.appendingPathComponent("bottar.json") }

    /// Nil betyder att det inte finns någon delad mapp, en tom lista att appen inte har skrivit något än.
    static func load() -> [ShelfBot]? {
        guard let file else { return nil }
        guard let data = try? Data(contentsOf: file) else { return [] }
        return (try? JSONDecoder().decode([ShelfBot].self, from: data)) ?? []
    }

    /// Sant om något ändrades.
    @discardableResult
    static func save(_ bots: [ShelfBot]) -> Bool {
        guard let file, load() != bots, let data = try? JSONEncoder().encode(bots) else { return false }
        return (try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil
    }
}
