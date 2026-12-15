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
    static let group = "group.se.butlern.app"
    static let kind = "se.butlern.widget.bots"

    /// Mappen som appen och widgeten delar. Saknas den har telefonen inte gett appen någon delad mapp.
    static var folder: URL? { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) }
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
