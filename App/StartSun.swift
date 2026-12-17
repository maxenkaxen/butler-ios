import SwiftUI

/// Var solen från ikonen står på startsidan. Tiderna är fasta, så att den syns lika mycket på vintern.
enum SunPath {
    static let radius: CGFloat = 50
    static let rise = 6.0, set = 20.0

    /// 1 mitt på dagen, 0 när solen nuddar linjen underifrån, och lite under linjen på natten.
    static func height(_ hour: Double) -> Double {
        guard hour > rise, hour < set else { return -0.12 }
        return sin(.pi * (hour - rise) / (set - rise))
    }

    /// Solens mitt räknat nedåt från linjen. `sink` går mot 1 när en fråga skickas.
    static func center(_ hour: Double, sink: Double) -> CGFloat {
        radius + 3 - CGFloat(height(hour) * (1 - sink)) * (2 * radius + 20) + CGFloat(sink) * 12
    }

    /// Ikonens röda, lite varmare för att inte bli tung mot den blå himlen.
    static func color(_ hour: Double) -> Color {
        let low = 1 - max(0, height(hour))
        return Color(red: (240 + 6 * low) / 255, green: (74 + 18 * low) / 255, blue: (48 + 10 * low) / 255)
    }
}

/// Solen, linjen och vågorna mitt på en ny chatt. Går upp när sidan öppnas och sjunker när något skickas.
struct StartSun: View {
    let chat: ChatModel
    let shown: Bool
    /// Det som skrivfältet täcker längst ner.
    let covered: CGFloat
    @State private var sink: Double = 1
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.scenePhase) private var phase

    var body: some View {
        GeometryReader { area in
            let free = area.size.height - covered
            let line = min(area.size.height * 0.43, free - 78)
            TimelineView(.periodic(from: .now, by: 60)) { minute in
                SunDrawing(sink: sink, hour: Daylight.hour(minute.date), line: line,
                           paused: still || sink >= 1 || phase != .active || chat.menuOpen || Voice.shared.state != .off
                               || ProcessInfo.processInfo.isLowPowerModeEnabled)
            }
            // Med tangentbordet och ett långt utkast finns det ingen plats kvar under flikarna.
            .opacity(line > 168 ? 1 : 0)
            .animation(still ? nil : .smooth(duration: 0.3), value: line > 168)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear { if shown { move(to: 0) } }
        .onChange(of: shown) { move(to: shown ? 0 : 1) }
    }

    private func move(to value: Double) {
        if still { sink = value }
        else { withAnimation(.easeInOut(duration: value == 1 ? 0.9 : 1.1)) { sink = value } }
    }
}

private struct SunDrawing: View, Animatable {
    var sink: Double
    let hour: Double
    var line: CGFloat
    let paused: Bool

    var animatableData: AnimatablePair<Double, CGFloat> {
        get { AnimatablePair(sink, line) }
        set { sink = newValue.first; line = newValue.second }
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: paused)) { tick in
            Canvas { context, size in
                guard sink < 0.999 else { return }
                draw(&context, width: size.width, time: paused ? 0 : tick.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600))
            }
        }
    }

    private func draw(_ context: inout GraphicsContext, width: CGFloat, time: Double) {
        let middle = width / 2, radius = SunPath.radius
        // Solen hinner ner först, sedan drar linjen ihop sig.
        let down = min(1, sink * 1.6), close = max(0, (sink - 0.45) / 0.55)
        let y = line + SunPath.center(hour, sink: down)
        let low = 1 - max(0, SunPath.height(hour))

        var sky = context
        sky.clip(to: Path(CGRect(x: 0, y: 0, width: width, height: line - 1.5)))
        let glow = CGPoint(x: middle, y: min(y, line + 22))
        let warm = Color(red: 1, green: 0.45, blue: 0.28)
        sky.opacity = (0.62 + 0.3 * low) * (Daylight.at(hour).night > 0.5 ? 0.6 : 1) * (1 - down)
        sky.fill(Path(ellipseIn: CGRect(x: glow.x - 150, y: glow.y - 150, width: 300, height: 300)),
                 with: .radialGradient(Gradient(stops: [.init(color: warm.opacity(0.75), location: 0), .init(color: warm.opacity(0.28), location: 0.35), .init(color: warm.opacity(0), location: 1)]),
                                       center: glow, startRadius: 0, endRadius: 150))
        sky.opacity = 1
        sky.fill(Path(ellipseIn: CGRect(x: middle - radius, y: y - radius, width: radius * 2, height: radius * 2)), with: .color(SunPath.color(hour)))

        let stroke = StrokeStyle(lineWidth: 4.5, lineCap: .round, lineJoin: .round)
        let half = 126 * (1 - close)
        var horizon = Path()
        horizon.move(to: CGPoint(x: middle - half, y: line))
        horizon.addLine(to: CGPoint(x: middle + half, y: line))
        context.stroke(horizon, with: .color(.white.opacity(1 - close * close)), style: stroke)
        let calm = Color.white.opacity(0.96 * (1 - min(1, sink * 2.2)))
        context.stroke(wave(from: middle - 86, to: middle + 98, y: line + 26, length: 61.5, height: 5.5, phase: time * 0.55), with: .color(calm), style: stroke)
        context.stroke(wave(from: middle - 49.5, to: middle + 49.5, y: line + 53.5, length: 49.5, height: 5, phase: 0.4 - time * 0.45), with: .color(calm), style: stroke)
    }

    private func wave(from start: CGFloat, to end: CGFloat, y: CGFloat, length: CGFloat, height: CGFloat, phase: Double) -> Path {
        var path = Path()
        for x in stride(from: start, through: end, by: 2) {
            let point = CGPoint(x: x, y: y - height * CGFloat(sin(Double((x - start) / length) * 2 * .pi + phase)))
            if x == start { path.move(to: point) } else { path.addLine(to: point) }
        }
        return path
    }
}
