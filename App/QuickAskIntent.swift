import ActivityKit
import AppIntents
import Foundation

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
            Island.shared.start(chat: thread.id, doing: "Tänker", since: .now, server: server)
            return .result(dialog: "Skickat till Butlern.")
        } catch {
            return .result(dialog: "Kunde inte nå Butlern just nu.")
        }
    }
}
