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

    /// Stegvis motstånd när Max drar Storm vidare in i Orkan.
    static func orkanPull(stage: Int) {
        let style: UIImpactFeedbackGenerator.FeedbackStyle
        let intensity: CGFloat
        switch stage {
        case 1: style = .light; intensity = 0.5
        case 2: style = .medium; intensity = 0.72
        case 3: style = .rigid; intensity = 0.9
        default: style = .heavy; intensity = 1.0
        }
        UIImpactFeedbackGenerator(style: style).impactOccurred(intensity: intensity)
    }

    /// En kort orkanby som rullar genom handen när Orkan slår till.
    static func orkanBurst() {
        let heavy = UIImpactFeedbackGenerator(style: .heavy)
        let rigid = UIImpactFeedbackGenerator(style: .rigid)
        let medium = UIImpactFeedbackGenerator(style: .medium)
        let soft = UIImpactFeedbackGenerator(style: .soft)
        heavy.prepare()
        rigid.prepare()
        medium.prepare()
        heavy.impactOccurred(intensity: 1.0)
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(55))
            rigid.impactOccurred(intensity: 0.92)
            try? await Task.sleep(for: .milliseconds(65))
            medium.impactOccurred(intensity: 0.85)
            try? await Task.sleep(for: .milliseconds(80))
            rigid.impactOccurred(intensity: 0.65)
            try? await Task.sleep(for: .milliseconds(90))
            soft.impactOccurred(intensity: 0.45)
        }
    }
}
