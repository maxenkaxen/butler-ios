import SwiftUI

/// Gör Butlerns text snygg: länkar går att trycka på, **fetstil** blir fet och streck i listor blir punkter.
enum RichText {
    struct LinkItem: Identifiable, Equatable {
        let url: URL
        let label: String
        var id: String { url.absoluteString }
    }

    enum Block: Equatable {
        case text(String)
        case code(language: String?, body: String)
    }

    private final class Box {
        let text: AttributedString
        init(_ text: AttributedString) { self.text = text }
    }
    private static let cache: NSCache<NSString, Box> = {
        let cache = NSCache<NSString, Box>()
        cache.countLimit = 200
        return cache
    }()
    /// Ett långt svar ritas om många gånger medan flocken skriver det. Dela bara upp texten en gång.
    final class Parts {
        let blocks: [Block]
        let links: [LinkItem]
        let hasCode: Bool
        let chatText: String

        init(_ text: String) {
            blocks = RichText.blocks(text)
            links = RichText.webLinks(text)
            hasCode = blocks.contains { if case .code = $0 { return true }; return false }
            // Behåll innehållet och länkarna även i äldre svar, utan kodrutor i chatten.
            chatText = RichText.withoutFences(text)
        }
    }

    private static let saved: NSCache<NSString, Parts> = {
        let cache = NSCache<NSString, Parts>()
        cache.countLimit = 200
        cache.totalCostLimit = 2_000_000
        return cache
    }()

    static func parts(_ text: String) -> Parts {
        let key = text as NSString
        if let result = saved.object(forKey: key) { return result }
        let result = Parts(text)
        saved.setObject(result, forKey: key, cost: text.utf8.count)
        return result
    }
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

    private static func withoutFences(_ source: String) -> String {
        guard source.contains("```") else { return source }
        return source.components(separatedBy: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("```") }
            .joined(separator: "\n")
    }

    static func plain(_ source: String) -> String {
        parse(withoutFences(source)).0
    }

    /// Det som läses upp. Ingen vill höra en adress bokstaverad.
    static func spoken(_ source: String) -> String {
        let text = NSMutableString(string: plain(source))
        for (range, _) in links(text as String).reversed() { text.replaceCharacters(in: range, with: "en länk") }
        return text as String
    }

    /// Delar upp svaret i vanlig text och kodrutor (``` ... ```).
    static func blocks(_ source: String) -> [Block] {
        guard source.contains("```") else { return [.text(source)] }
        let lines = source.components(separatedBy: "\n")
        var result: [Block] = []
        var buffer: [String] = []
        var inCode = false
        var language: String?

        func flushText() {
            let joined = buffer.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !joined.isEmpty { result.append(.text(joined)) }
            buffer = []
        }

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                if inCode {
                    let body = buffer.joined(separator: "\n")
                    if !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        result.append(.code(language: language, body: body))
                    }
                    buffer = []
                    language = nil
                    inCode = false
                } else {
                    flushText()
                    let lang = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                    language = lang.isEmpty ? nil : lang
                    inCode = true
                }
            } else {
                buffer.append(line)
            }
        }

        if inCode {
            let body = buffer.joined(separator: "\n")
            if !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                result.append(.code(language: language, body: body))
            }
        } else {
            flushText()
        }
        return result.isEmpty ? [.text(source)] : result
    }

    /// Alla unika webblänkar i svaret, med korta och läsbara namn för länkkapslarna.
    static func webLinks(_ source: String) -> [LinkItem] {
        var seen = Set<String>()
        return links(source).compactMap { _, url in
            let key = url.absoluteString
            guard seen.insert(key).inserted else { return nil }
            return LinkItem(url: url, label: shortLabel(for: url))
        }
    }

    private static func shortLabel(for url: URL) -> String {
        let host = (url.host ?? url.absoluteString).replacingOccurrences(of: #"^www\."#, with: "", options: .regularExpression)
        let parts = url.path.split(separator: "/").map(String.init)
        guard let first = parts.first else { return host }
        let path = parts.count == 1 ? "/\(first)" : "/\(first)/\(parts[1])"
        let combined = host + path
        return combined.count <= 28 ? combined : "\(host)/\(first.prefix(12))…"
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

/// En kodruta på frostat papper med snabb kopiera-knapp.
struct CodeCard: View {
    let language: String?
    let code: String
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(language?.isEmpty == false ? language! : "Kod")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.ink.opacity(0.65))
                Spacer()
                Button {
                    UIPasteboard.general.string = code
                    copied = true
                } label: {
                    Label(copied ? "Kopierat" : "Kopiera", systemImage: copied ? "checkmark" : "square.on.square")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.ink)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(.white.opacity(0.75), in: .capsule)
                }
                .buttonStyle(Press())
                .accessibilityLabel(copied ? "Kod kopierad" : "Kopiera kod")
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)
            .padding(.bottom, 8)

            Rectangle().fill(Color.ink.opacity(0.1)).frame(height: 1)

            ScrollView(.horizontal, showsIndicators: false) {
                Text(code)
                    .font(.system(.footnote, design: .monospaced))
                    .foregroundStyle(Color.ink)
                    .textSelection(.enabled)
                    .padding(14)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .paper(18)
        .sensoryFeedback(.success, trigger: copied) { _, now in now }
        .task(id: copied) {
            guard copied else { return }
            try? await Task.sleep(for: .seconds(1.6))
            copied = false
        }
    }
}

/// Klickbara länkkapslar under ett svar med webblänkar.
struct LinkChips: View {
    let items: [RichText.LinkItem]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(items) { item in
                    Link(destination: item.url) {
                        HStack(spacing: 5) {
                            Image(systemName: "link")
                                .font(.caption.weight(.semibold))
                            Text(item.label)
                                .font(.footnote.weight(.medium))
                                .lineLimit(1)
                            Image(systemName: "arrow.up.right")
                                .font(.caption2.weight(.bold))
                                .opacity(0.65)
                        }
                        .foregroundStyle(Color.ink)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 34)
                        .frost(Capsule(), white: 0.56)
                        .contentShape(.capsule)
                    }
                    .buttonStyle(Press())
                }
            }
        }
    }
}
