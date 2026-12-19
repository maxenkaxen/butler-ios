import SwiftUI

/// Hälsningen finns bara i den tomma vyn. Den sparas aldrig som ett meddelande.
struct ChatGreeting: View {
    let covered: CGFloat
    let pull: Double
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var entered = false

    static func words(at hour: Double) -> String {
        switch hour {
        case 5..<10: "God morgon"
        case 10..<12: "God förmiddag"
        case 12..<18: "God eftermiddag"
        case 18..<23: "God kväll"
        default: "Hej, nattuggla"
        }
    }

    var body: some View {
        GeometryReader { area in
            let free = max(0, area.size.height - covered - 76)
            let y = min(area.size.height * 0.43, 76 + 0.44 * free)
            let visible = free > 85 && (entered || still)
            TimelineView(.everyMinute) { minute in
                let words = Self.words(at: Daylight.hour(minute.date))
                Text(words)
                    .font(.system(.largeTitle, design: .serif))
                    .tracking(-0.7)
                    .lineLimit(1).minimumScaleFactor(0.61)
                    .foregroundStyle(.white)
                    .frame(maxWidth: max(1, area.size.width - 44))
                    .shadow(color: .black.opacity(0.35), radius: 11, y: 2)
                    .shadow(color: .black.opacity(0.17), radius: 2, y: 1)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("hälsning")
                    .contentTransition(.opacity)
                    .animation(still ? nil : .smooth(duration: 0.65), value: words)
            }
            .opacity(visible ? max(0, 1 - 2.4 * pull) : 0)
            .offset(y: visible || still ? 0 : 7)
            .position(x: area.size.width / 2, y: y)
            .animation(still ? nil : .smooth(duration: 0.42), value: visible)
            .accessibilityHidden(!visible || pull > 0.4)
        }
        .onAppear { entered = true }
        .allowsHitTesting(false)
    }
}
