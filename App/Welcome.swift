import SwiftUI

enum Welcome {
    static func greeting(_ hour: Double) -> String {
        switch hour {
        case 5..<10: "God morgon, Max"
        case 10..<17: "Hej, Max"
        case 17..<23: "God kväll, Max"
        default: "Hej, Max"
        }
    }

    static func latest(_ chats: [ChatThread]) -> ChatThread? {
        chats.max { $0.updated < $1.updated }
    }
}

/// Den tomma chatten har plats för en stor samtalsknapp. När tangentbordet
/// tar plats behåller vi skrivytan och låter hälsningen vika undan.
struct WelcomeView: View {
    let chat: ChatModel
    let keyboard: Bool
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        GeometryReader { area in
            let compact = keyboard || area.size.height < 330
            VStack(spacing: compact ? 6 : 16) {
                if !compact {
                    StartVoiceButton(chat: chat)
                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                }
                if area.size.height >= 70 {
                    TimelineView(.periodic(from: .now, by: 60)) { context in
                        Text(Welcome.greeting(Daylight.hour(context.date)))
                            .font(.system(size: compact ? 28 : 36, weight: .regular, design: .serif))
                            .tracking(-0.7)
                            .minimumScaleFactor(0.73)
                            .lineLimit(1)
                            .accessibilityAddTraits(.isHeader)
                    }
                }
                if !compact, let last = Welcome.latest(chat.threads) {
                    Button {
                        Haptics.tap()
                        chat.go(last.id)
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: last.unread > 0 ? "envelope.fill" : "arrow.uturn.right")
                            Text(last.title).lineLimit(1)
                            Image(systemName: "chevron.right").font(.caption2.weight(.semibold))
                        }
                        .font(.subheadline.weight(.medium))
                        .padding(.horizontal, 12)
                        .frame(maxWidth: 280, minHeight: 44)
                        .contentShape(.rect)
                    }
                    .buttonStyle(Press())
                    .accessibilityLabel("Fortsätt i " + last.title)
                    .transition(.opacity)
                }
            }
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.32), radius: 5, y: 1)
            .padding(.horizontal, 16)
            .frame(width: area.size.width, height: area.size.height)
            .animation(still ? nil : .smooth(duration: 0.32), value: compact)
        }
    }
}

struct StartVoiceButton: View {
    let chat: ChatModel
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.scenePhase) private var phase

    var body: some View {
        Button {
            Haptics.ignite()
            Voice.shared.startCall()
        } label: {
            VStack(spacing: -5) {
                VoiceSun(paused: still || phase != .active || chat.menuOpen || Voice.shared.inCall || ProcessInfo.processInfo.isLowPowerModeEnabled)
                    .frame(width: 188, height: 154)
                Text("Prata med Butlern").font(.footnote.weight(.medium))
            }
            .contentShape(.rect)
        }
        .buttonStyle(Press())
        .accessibilityLabel("Starta röstsamtal")
        .foregroundStyle(.white)
    }
}

/// Tunna ljustrådar omsluter röstvågen. Ingen inspelning sker i viloläge.
private struct VoiceSun: View {
    let paused: Bool

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { minute in
            let light = Daylight.at(Daylight.hour(minute.date))
            let rim: Color = light.night > 0.5 ? Color(red: 0.51, green: 0.78, blue: 1) :
                light.glow > 0.32 ? Color(red: 1, green: 0.74, blue: 0.46) : Color(red: 0.78, green: 0.95, blue: 1)
            glow(rim)
        }
        .accessibilityHidden(true)
    }

    private func glow(_ rim: Color) -> some View {
        TimelineView(.animation(minimumInterval: 1.0 / 24, paused: paused)) { tick in
            Canvas { context, size in
                let t = paused ? 0 : tick.date.timeIntervalSinceReferenceDate
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let pulse = sin(t * 1.35)
                let radius = CGFloat(44 + 2.2 * pulse)
                let halo = Path(ellipseIn: CGRect(x: center.x-76, y: center.y-76, width: 152, height: 152))
                context.fill(halo, with: .radialGradient(Gradient(colors: [rim.opacity(0.65), rim.opacity(0.34), .clear]),
                    center: center, startRadius: 16, endRadius: 76))
                let glass = Path(ellipseIn: CGRect(x: center.x-radius, y: center.y-radius, width: radius*2, height: radius*2))
                context.fill(glass, with: .linearGradient(Gradient(colors: [.white.opacity(0.72), .white.opacity(0.12), rim.opacity(0.66)]),
                    startPoint: CGPoint(x: center.x, y: center.y-radius), endPoint: CGPoint(x: center.x, y: center.y+radius)))
                context.stroke(glass, with: .color(.white.opacity(0.65)), lineWidth: 0.8)
                for i in 0..<9 {
                    let phase = Double(i) * 0.32
                    var loop = Path()
                    for k in 0...92 {
                        let angle = Double(k) * Double.pi / 46.0
                        let wave = 6 * sin(3 * angle + t * 0.81 + phase) + 3 * cos(5 * angle - t + phase)
                        let r = Double(radius) + 9 + wave + phase
                        let pt = CGPoint(x: center.x + CGFloat(r * cos(angle)), y: center.y + CGFloat(r * sin(angle)))
                        if k == 0 { loop.move(to: pt) } else { loop.addLine(to: pt) }
                    }
                    context.stroke(loop, with: .color(.white.opacity(0.17 + 0.11 * sin(t + phase))), lineWidth: 0.75)
                }
                for i in -3...3 {
                    let scale = 1 - abs(Double(i)) * 0.25
                    let h = CGFloat(5 + scale * (23 + 9 * sin(t * 2.6 + Double(i) * 1.42)))
                    let x = center.x + CGFloat(i * 7) - 2
                    let rect = CGRect(x: x, y: center.y-h/2, width: 4, height: h)
                    context.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(.white))
                }
            }
        }
    }
}
