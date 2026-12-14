import ActivityKit
import AppIntents
import Foundation
import UIKit
import UniformTypeIdentifiers

enum ButlerImageSource: String, AppEnum {
    case screenshot
    case camera

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Bildkälla")
    static let caseDisplayRepresentations: [ButlerImageSource: DisplayRepresentation] = [
        .screenshot: "Skärmbild",
        .camera: "Kamera",
    ]

    var kind: String { rawValue }
    var title: String { self == .camera ? "Kamera" : "Skärmbild" }
    var doingText: String { self == .camera ? "Tittar på fotot" : "Tittar på skärmbilden" }
    var defaultQuestion: String {
        self == .camera
            ? "Vad ser du på bilden? Hjälp mig kort och tydligt."
            : "Titta på skärmbilden och hjälp mig kort och tydligt."
    }
}

enum ButlerImagePrep {
    /// Skalar ner stora kamerabilder och skärmbilder till snabb JPEG innan uppladdning i bakgrunden.
    static func jpeg(from data: Data, maxSide: CGFloat = 1600, quality: CGFloat = 0.78) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let size = image.size
        guard size.width > 0, size.height > 0 else { return nil }
        let longest = max(size.width, size.height)
        if longest <= maxSide {
            return image.jpegData(compressionQuality: quality)
        }
        let scale = maxSide / longest
        let target = CGSize(width: floor(size.width * scale), height: floor(size.height * scale))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let rendered = UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        return rendered.jpegData(compressionQuality: quality)
    }
}

/// Låter Max skriva en snabb fråga direkt ovanpå vilken app som helst (t.ex. via Action-knappen)
/// utan att öppna Butlern. LiveActivityIntent ger iOS lov att tända Dynamic Island direkt i bakgrunden.
struct AskButlerIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Fråga Butlern"
    static let description = IntentDescription("Skickar en snabb fråga till Butlern utan att byta app och visar svaret i Dynamic Island.")
    static let preferredModel = "claude-sonnet-5-5"

    @Parameter(title: "Fråga", requestValueDialog: "Vad vill du fråga Butlern?")
    var question: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let text = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return .result(dialog: "Skriv något först.") }
        guard let server = Keychain.load() else { return .result(dialog: "Öppna Butlern och anslut först.") }
        LocalAlerts.prepare()
        let key = UUID().uuidString
        do {
            let thread = try await server.create(Self.preferredModel, text: text, key: key)
            Island.shared.start(chat: thread.id, doing: "Tänker", since: .now, server: server, prompt: text)
            return .result(dialog: "Skickat till Butlern.")
        } catch {
            return .result(dialog: "Kunde inte nå Butlern just nu.")
        }
    }
}

/// Skickar en skärmbild eller ett kamerafoto (via iOS Genvägar / Action-knappen) direkt till Butlern
/// och tänder Dynamic Island med svaret i bakgrunden.
struct AskButlerImageIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Fråga Butlern om en bild"
    static let description = IntentDescription("Skickar en skärmbild eller ett foto från kameran till Butlern och visar svaret i Dynamic Island.")

    @Parameter(title: "Bild", supportedContentTypes: [.image])
    var image: IntentFile

    @Parameter(title: "Fråga", default: "")
    var question: String

    @Parameter(title: "Källa", default: .screenshot)
    var source: ButlerImageSource

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let server = Keychain.load() else { return .result(dialog: "Öppna Butlern och anslut först.") }
        guard let jpeg = ButlerImagePrep.jpeg(from: image.data) else {
            return .result(dialog: "Bilden gick inte att läsa.")
        }
        LocalAlerts.prepare()
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        let text = trimmed.isEmpty ? source.defaultQuestion : trimmed
        let key = UUID().uuidString
        do {
            let file = try await server.upload(jpeg)
            let thread = try await server.create(AskButlerIntent.preferredModel, text: text, files: [file], key: key)
            Island.shared.start(
                chat: thread.id,
                doing: source.doingText,
                since: .now,
                server: server,
                title: source.title,
                kind: source.kind,
                prompt: trimmed.isEmpty ? nil : trimmed
            )
            return .result(dialog: "Skickat till Butlern.")
        } catch {
            return .result(dialog: "Kunde inte skicka bilden till Butlern just nu.")
        }
    }
}
