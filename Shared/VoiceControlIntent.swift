import AppIntents
import Foundation

/// Öppnar Butlern direkt i röstläget från Kontrollcenter eller låsskärmens snabbknappar.
struct OpenVoiceControlIntent: AppIntent {
    static let title: LocalizedStringResource = "Prata med Butlern"
    static let description = IntentDescription("Öppnar Butlern direkt i röstläget.")
    static let openAppWhenRun = true
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult & OpensIntent {
        .result(opensIntent: OpenURLIntent(URL(string: "butlern://voice")!))
    }
}
