import SwiftUI

/// Gör Butlerns text snygg: länkar går att trycka på, **fetstil** blir fet och streck i listor blir punkter.
enum RichText {
    private final class Box {
        let text: AttributedString
        init(_ text: AttributedString) { self.text = text }
    }
    private static let cache = NSCache<NSString, Box>()
    private static let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

    static func make(_ source: String) -> AttributedString {
        if let box = cache.object(forKey: source as NSString) { return box.text }
        let (plain, bold) = parse(source)
        var text = AttributedString(plain)
        for found in bold {
            if let range = Range(found, in: text) { text[range].inlinePresentationIntent = .stronglyEmphasized }
        }
        for (found, url) in links(plain) {
            guard let range = Range(found, in: text) else { continue }
            text[range].link = url
            text[range].swiftUI.foregroundColor = .white
            text[range].swiftUI.underlineStyle = Text.LineStyle(pattern: .solid, color: .white.opacity(0.6))
        }
        cache.setObject(Box(text), forKey: source as NSString)
        return text
    }

    static func plain(_ source: String) -> String { parse(source).0 }

    /// Det som läses upp. Ingen vill höra en adress bokstaverad.
    static func spoken(_ source: String) -> String {
        let text = NSMutableString(string: plain(source))
        for (range, _) in links(text as String).reversed() { text.replaceCharacters(in: range, with: "en länk") }
        return text as String
    }

    /// Bara vanliga webbadresser. Mejladresser och annat får vara text.
    private static func links(_ text: String) -> [(NSRange, URL)] {
        (detector?.matches(in: text, range: NSRange(text.startIndex..., in: text)) ?? []).compactMap { match in
            guard let url = match.url, url.scheme == "https" || url.scheme == "http" else { return nil }
            return (match.range, url)
        }
    }

    private static func parse(_ source: String) -> (String, [NSRange]) {
        let lines = source.components(separatedBy: "\n").map { line in
            line.replacingOccurrences(of: #"^(\s*)[-*•]\s+"#, with: "$1•  ", options: .regularExpression)
        }
        let parts = lines.joined(separator: "\n").components(separatedBy: "**")
        // En ensam ** är ingen fetstil utan något han skrev.
        guard parts.count % 2 == 1 else { return (parts.joined(separator: "**"), []) }
        var plain = ""
        var bold: [NSRange] = []
        for (index, part) in parts.enumerated() {
            if index % 2 == 1, !part.isEmpty { bold.append(NSRange(location: plain.utf16.count, length: part.utf16.count)) }
            plain += part
        }
        return (plain, bold)
    }
}
