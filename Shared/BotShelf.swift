import Foundation

/// Det widgeten får veta om bottarna. Appen skriver, widgeten läser. Bara id, namn, form och olästmarkering.
struct ShelfBot: Codable, Equatable, Identifiable, Sendable {
    let id: String
    let name: String
    let shape: String
    /// Boten har något nytt som Max inte har läst.
    let news: Bool
}

enum BotShelf {
    static let kind = "se.butlern.widget.bots"

    // Widgeten och appen kan ha olika profiler efter omsignering. Pröva bara
    // Butlerns egna grupper och låt iOS tala om vilka som verkligen går att öppna.
    private static func groups(at bundle: URL) -> [String] {
        let url = bundle.appendingPathComponent("embedded.mobileprovision")
        guard let data = try? Data(contentsOf: url),
              let start = data.range(of: Data("<plist".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex),
              let plist = try? PropertyListSerialization.propertyList(from: data[start.lowerBound..<end.upperBound], format: nil) as? [String: Any],
              let rights = plist["Entitlements"] as? [String: Any] else { return [] }
        return rights["com.apple.security.application-groups"] as? [String] ?? []
    }

    static func candidates(_ app: [String], _ widget: [String]) -> [String] {
        let base = "group.se.butlern.app"
        var names: [String] = []
        for id in app.filter({ widget.contains($0) }) + app + widget + [base] {
            if (id == base || id.hasPrefix(base + ".")), !names.contains(id) { names.append(id) }
        }
        return names
    }

    private static let folder: URL? = {
        let here = Bundle.main.bundleURL
        let app = here.pathExtension == "appex" ? here.deletingLastPathComponent().deletingLastPathComponent() : here
        let widget = here.pathExtension == "appex" ? here : app.appendingPathComponent("PlugIns/ButlernIsland.appex")
        for group in candidates(groups(at: app), groups(at: widget)) {
            if let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) { return url }
        }
        return nil
    }()

    // Om signeringen saknar delad mapp kan Max lägga in genvägar i widgetens
    // inställning. Endast id och form, inga namn, meddelanden eller inloggningar.
    static func shortcuts(_ bots: [ShelfBot]) -> String {
        bots.prefix(6).map { $0.id + ":" + $0.shape }.joined(separator: ",")
    }

    static func decodeShortcuts(_ text: String?) -> [ShelfBot] {
        guard let text, text.utf8.count <= 512 else { return [] }
        var result: [ShelfBot] = []
        for pair in text.split(separator: ",").prefix(6) {
            let parts = pair.split(separator: ":")
            guard parts.count == 2, parts[0].count <= 64,
                  parts[0].allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }),
                  !result.contains(where: { $0.id == String(parts[0]) }) else { continue }
            result.append(ShelfBot(id: String(parts[0]), name: String(parts[0]), shape: String(parts[1]), news: false))
        }
        return result
    }

    private static var file: URL? { folder?.appendingPathComponent("bottar.json") }

    static func forWidget(_ shared: [ShelfBot]?, shortcuts: String?) -> [ShelfBot] {
        if let shared, !shared.isEmpty { return shared }
        return decodeShortcuts(shortcuts)
    }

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
