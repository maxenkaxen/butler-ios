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
        guard maxSide.isFinite, (1...8192).contains(maxSide) else { return nil }
        return Photo.decode(data, side: Int(maxSide))?.jpegData(compressionQuality: quality)
    }
}

/// Låter Max skriva en snabb fråga direkt ovanpå vilken app som helst (t.ex. via Action-knappen)
/// utan att öppna Butlern. LiveActivityIntent ger iOS lov att tända Dynamic Island direkt i bakgrunden.
struct AskButlerIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Fråga Butlern"
    static let description = IntentDescription("Skickar en snabb fråga till Butlern utan att byta app och visar svaret i Dynamic Island.")
    /// Korta frågor i farten ska gå fort.
    static let level = ChatLevel.bris

    @Parameter(title: "Fråga", requestValueDialog: "Vad vill du fråga Butlern?")
    var question: String

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let text = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return .result(dialog: "Skriv något först.") }
        guard text.utf16.count <= 8000 else { return .result(dialog: "Frågan är för lång. Skriv högst 8 000 tecken.") }
        guard let server = Keychain.load() else { return .result(dialog: "Öppna Butlern och anslut först.") }
        LocalAlerts.prepare()
        let key = UUID().uuidString
        do {
            let thread = try await server.create(Self.level, text: text, key: key)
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
        let sourceData = image.data
        let prepared = await Task.detached(priority: .userInitiated) { ButlerImagePrep.jpeg(from: sourceData) }.value
        guard let jpeg = prepared else {
            return .result(dialog: "Bilden gick inte att läsa.")
        }
        LocalAlerts.prepare()
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        let text = trimmed.isEmpty ? source.defaultQuestion : trimmed
        guard text.utf16.count <= 8000 else { return .result(dialog: "Frågan är för lång. Skriv högst 8 000 tecken.") }
        let key = UUID().uuidString
        do {
            let file = try await server.upload(jpeg)
            let thread = try await server.create(AskButlerIntent.level, text: text, files: [file], key: key)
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
