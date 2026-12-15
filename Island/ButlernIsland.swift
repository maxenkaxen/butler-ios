import ActivityKit
import SwiftUI
import WidgetKit

@main
struct ButlernIsland: WidgetBundle {
    var body: some Widget {
        TurnActivity()
        SunWidget()
        BotsWidget()
        SunLockWidget()
        VoiceLockWidget()
        VoiceControlWidget()
    }
}

struct TurnActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ButlernActivity.self) { context in
            LockTurnCard(context: context)
                .padding(.horizontal, 18)
                .padding(.vertical, 15)
                .activityBackgroundTint(Self.tint(for: context.attributes))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let accent = Self.accent(for: context.attributes)
            let answered = context.state.answer != nil
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        Image(systemName: context.attributes.symbolName)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(accent)
                            .frame(width: 22, height: 22)
                            .background(accent.opacity(0.18), in: .circle)
                        Text(context.attributes.badgeTitle)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.white.opacity(0.88))
                            .lineLimit(1)
                    }
                    .padding(.leading, 4)
                    .padding(.top, 2)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Group {
                        if answered {
                            HStack(spacing: 4) {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 10, weight: .bold))
                                Text("Klar")
                                    .font(.caption2.weight(.semibold))
                            }
                            .foregroundStyle(accent)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(accent.opacity(0.18), in: .capsule)
                        } else {
                            Text(timerInterval: context.attributes.since...context.attributes.since.addingTimeInterval(3600), countsDown: false)
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.white.opacity(0.65))
                                .multilineTextAlignment(.trailing)
                                .frame(width: 46, alignment: .trailing)
                        }
                    }
                    .padding(.trailing, 4)
                    .padding(.top, 2)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    ExpandedBody(context: context, accent: accent)
                        .padding(.horizontal, 8)
                        .padding(.top, 4)
                        .padding(.bottom, 8)
                }
            } compactLeading: {
                if context.attributes.isImage {
                    Image(systemName: context.attributes.symbolName)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(accent)
                        .frame(width: 24, height: 20)
                } else {
                    MiniFlock(pose: context.state.pose, size: CGSize(width: 34, height: 20), birds: 34)
                }
            } compactTrailing: {
                if answered {
                    HStack(spacing: 4) {
                        Circle().fill(accent).frame(width: 6, height: 6)
                        Text("Svar")
                            .font(.system(size: 13, design: .serif).italic())
                            .foregroundStyle(.white)
                    }
                    .padding(.trailing, 2)
                } else {
                    Text(Self.short(context.state.doing))
                        .font(.system(size: 14, design: .serif).italic())
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: 62)
                        .contentTransition(.opacity)
                }
            } minimal: {
                if context.attributes.isImage {
                    Image(systemName: context.attributes.symbolName)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(accent)
                } else {
                    MiniFlock(pose: context.state.pose, size: CGSize(width: 22, height: 18), birds: 22)
                }
            }
            .widgetURL(context.attributes.link)
        }
    }

    static func accent(for attrs: ButlernActivity) -> Color {
        switch attrs.kind {
        case "screenshot": Color(red: 0.48, green: 0.78, blue: 1.0)
        case "camera": Color(red: 0.96, green: 0.45, blue: 0.34)
        case "code": Color(red: 0.98, green: 0.72, blue: 0.36)
        default: Color.white
        }
    }

    static func tint(for attrs: ButlernActivity) -> Color {
        switch attrs.kind {
        case "camera": Color(red: 0.18, green: 0.12, blue: 0.14).opacity(0.88)
        case "screenshot": Color(red: 0.11, green: 0.17, blue: 0.25).opacity(0.88)
        default: Color(red: 0.13, green: 0.2, blue: 0.25).opacity(0.86)
        }
    }

    /// Ön har plats för ett ord: "Öppnar kalendern" blir "Öppnar".
    static func short(_ doing: String) -> String { doing.split(separator: " ").first.map(String.init) ?? "Tänker" }
}

private struct ExpandedBody: View {
    let context: ActivityViewContext<ButlernActivity>
    let accent: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let answer = context.state.answer {
                Text(answer)
                    .font(.system(size: 17, design: .serif))
                    .lineSpacing(3)
                    .lineLimit(6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .transition(.opacity)
                HStack(spacing: 4) {
                    Spacer()
                    Text(context.attributes.isCode ? "Öppna i Kod" : "Tryck för att öppna chatten")
                        .font(.caption2.weight(.medium))
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                }
                .foregroundStyle(.white.opacity(0.55))
            } else {
                if let prompt = context.attributes.prompt, !prompt.isEmpty {
                    Text("”\(prompt)”")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.68))
                        .lineLimit(1)
                }
                HStack(spacing: 12) {
                    MiniFlock(pose: context.state.pose, size: CGSize(width: 56, height: 28), birds: 48)
                    Text(context.state.doing)
                        .font(.system(size: 19, design: .serif).italic())
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .contentTransition(.opacity)
                    Spacer(minLength: 4)
                }
            }
        }
        .foregroundStyle(.white)
    }
}

private struct LockTurnCard: View {
    let context: ActivityViewContext<ButlernActivity>

    var body: some View {
        let accent = TurnActivity.accent(for: context.attributes)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: context.attributes.symbolName)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(accent)
                    .frame(width: 22, height: 22)
                    .background(accent.opacity(0.18), in: .circle)
                Text(context.attributes.badgeTitle)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.85))
                Spacer()
                if context.state.answer != nil {
                    Text("Klar")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(accent)
                } else {
                    Text(timerInterval: context.attributes.since...context.attributes.since.addingTimeInterval(3600), countsDown: false)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.white.opacity(0.65))
                }
            }
            ExpandedBody(context: context, accent: accent)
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
