import ActivityKit
import SwiftUI
import WidgetKit

@main
struct ButlernIsland: WidgetBundle {
    var body: some Widget {
        TurnActivity()
        SunWidget()
        SunLockWidget()
        VoiceLockWidget()
        VoiceControlWidget()
    }
}

struct TurnActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ButlernActivity.self) { context in
            TurnView(context: context)
                .padding(18)
                .activityBackgroundTint(Color(red: 0.13, green: 0.2, blue: 0.25).opacity(0.85))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.bottom) {
                    TurnView(context: context)
                        .padding(.horizontal, 10)
                        .padding(.bottom, 8)
                }
            } compactLeading: {
                MiniFlock(pose: context.state.pose, size: CGSize(width: 34, height: 20), birds: 34)
            } compactTrailing: {
                Text(context.state.answer == nil ? Self.short(context.state.doing) : "Svar")
                    .font(.system(size: 14, design: .serif).italic())
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(maxWidth: 62)
                    .contentTransition(.opacity)
            } minimal: {
                MiniFlock(pose: context.state.pose, size: CGSize(width: 22, height: 18), birds: 22)
            }
            .widgetURL(context.attributes.link)
        }
    }

    /// Ön har plats för ett ord: "Öppnar kalendern" blir "Öppnar".
    static func short(_ doing: String) -> String { doing.split(separator: " ").first.map(String.init) ?? "Tänker" }
}

private struct TurnView: View {
    let context: ActivityViewContext<ButlernActivity>

    var body: some View {
        Group {
            if let answer = context.state.answer {
                Text(answer)
                    .font(.system(size: 18, design: .serif))
                    .lineSpacing(3)
                    .lineLimit(5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .transition(.opacity)
            } else {
                HStack(spacing: 14) {
                    MiniFlock(pose: context.state.pose, size: CGSize(width: 64, height: 34), birds: 60)
                    VStack(alignment: .leading, spacing: 2) {
                        if let title = context.attributes.title, !title.isEmpty {
                            Text(title)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white.opacity(0.72))
                                .lineLimit(1)
                        }
                        Text(context.state.doing)
                            .font(.system(size: 20, design: .serif).italic())
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .contentTransition(.opacity)
                    }
                    Spacer(minLength: 8)
                    Text(timerInterval: context.attributes.since...context.attributes.since.addingTimeInterval(3600), countsDown: false)
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.white.opacity(0.65))
                        .multilineTextAlignment(.trailing)
                        .frame(width: 50, alignment: .trailing)
                }
            }
        }
        .foregroundStyle(.white)
    }
}

/// En liten flock. Ön kan inte rita fritt, men den glider själv mellan två former.
private struct MiniFlock: View {
    let pose: Int
    let size: CGSize
    let birds: Int

    var body: some View {
        ZStack {
            ForEach(0..<birds, id: \.self) { i in
                let bird = place(i)
                Capsule()
                    .fill(.white)
                    .frame(width: 2.6, height: 1.2)
                    .rotationEffect(.radians(bird.angle))
                    .position(x: bird.x, y: bird.y)
            }
        }
        .frame(width: size.width, height: size.height)
        .animation(.smooth(duration: 1), value: pose)
        .accessibilityHidden(true)
    }

    private func place(_ i: Int) -> (x: CGFloat, y: CGFloat, angle: Double) {
        // Solrosmönstret sprider fåglarna jämnt utan slump, så att varje fågel är sig själv i nästa form.
        let turn = Double(i) * 2.399_963
        let radius = ((Double(i) + 0.5) / Double(birds)).squareRoot()
        let u = cos(turn) * radius
        let v = sin(turn) * radius
        let t = Double(pose) * 0.9
        let bend = sin(u * 3 + t * 1.3) * 0.24
        let body = v * 0.22 * (1.05 - abs(u) * 0.4)
        let x = 0.5 + u * 0.46
        let y = 0.5 + body + bend
        let slope = cos(u * 3 + t * 1.3) * 0.7
        return (CGFloat(x) * size.width, CGFloat(y) * size.height, slope)
    }
}
