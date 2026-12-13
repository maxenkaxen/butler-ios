import UIKit

/// Mjuk, fysisk känsla i appen: klick vid svep, tändning vid supernova och diskreta kvitton.
@MainActor
enum Haptics {
    static func tap() {
        let gen = UIImpactFeedbackGenerator(style: .light)
        gen.impactOccurred(intensity: 0.7)
    }

    static func ignite() {
        let first = UIImpactFeedbackGenerator(style: .medium)
        first.impactOccurred(intensity: 0.85)
        Task {
            try? await Task.sleep(for: .milliseconds(90))
            let echo = UIImpactFeedbackGenerator(style: .soft)
            echo.impactOccurred(intensity: 0.55)
        }
    }

    static func landed() {
        let gen = UIImpactFeedbackGenerator(style: .soft)
        gen.impactOccurred(intensity: 0.65)
    }

    static func success() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    static func warning() {
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
    }
}
