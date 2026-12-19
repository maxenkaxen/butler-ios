import UIKit

/// Mjuk, fysisk känsla i appen: klick vid svep, en mjuk start när koden börjar byggas och diskreta kvitton.
@MainActor
enum Haptics {
    static func tap() {
        let gen = UIImpactFeedbackGenerator(style: .light)
        gen.impactOccurred(intensity: 0.7)
    }

    static func ignite() {
        UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.6)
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

    /// Ett lätt klick när draget börjar och ett tydligare när det går att släppa.
    static func orkanPull(stage: Int) {
        let ready = stage == 4
        let tick = UIImpactFeedbackGenerator(style: ready ? .rigid : .light)
        tick.impactOccurred(intensity: ready ? 0.79 : 0.43)
    }

    static func orkanBurst() {
        UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.94)
    }
}
