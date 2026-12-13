import SwiftUI
import WidgetKit

struct SunEntry: TimelineEntry {
    let state: SunWidgetState
    var date: Date { state.date }
}

struct SunTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> SunEntry {
        SunEntry(state: SunWidgetState.forHour(9.5, date: Date()))
    }

    func getSnapshot(in context: Context, completion: @escaping (SunEntry) -> Void) {
        let state = context.isPreview ? SunWidgetState.forHour(10.0, date: Date()) : SunWidgetState.at(Date())
        completion(SunEntry(state: state))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SunEntry>) -> Void) {
        let entries = SunWidgetState.timeline(from: Date()).map(SunEntry.init)
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

struct SunWidget: Widget {
    let kind = "se.butlern.widget.sun"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: SunTimelineProvider()) { entry in
            SunWidgetView(state: entry.state)
        }
        .configurationDisplayName("Butlern")
        .description("Röd sol över vågorna. Tryck för att öppna Butlern.")
        .supportedFamilies([.systemMedium])
        .contentMarginsDisabled()
    }
}

/// Rund sol-widget för låsskärmen som öppnar Butlern.
struct SunLockWidget: Widget {
    let kind = "se.butlern.widget.sun.lock"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: SunTimelineProvider()) { entry in
            SunLockView(state: entry.state)
        }
        .configurationDisplayName("Butlern")
        .description("Öppnar Butlern från låsskärmen.")
        .supportedFamilies([.accessoryCircular])
    }
}

/// Rund ljudvågs-widget för låsskärmen som öppnar Butlern direkt i röstläget.
struct VoiceLockWidget: Widget {
    let kind = "se.butlern.widget.voice.lock"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: StaticVoiceProvider()) { _ in
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "waveform")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(.primary)
                    .widgetAccentable()
            }
            .containerBackground(.clear, for: .widget)
            .widgetURL(URL(string: "butlern://voice"))
            .accessibilityLabel("Prata med Butlern")
        }
        .configurationDisplayName("Prata med Butlern")
        .description("Öppnar Butlern rakt in i röstläget.")
        .supportedFamilies([.accessoryCircular])
    }
}

/// Snabbknapp för Kontrollcenter och låsskärmens hörnknappar som startar röstläget.
struct VoiceControlWidget: ControlWidget {
    let kind = "se.butlern.control.voice"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: kind) {
            ControlWidgetButton(action: OpenVoiceControlIntent()) {
                Label("Prata med Butlern", systemImage: "waveform")
            }
        }
        .displayName("Prata med Butlern")
        .description("Startar röstläget i Butlern direkt.")
    }
}

private struct StaticVoiceEntry: TimelineEntry {
    let date: Date
}

private struct StaticVoiceProvider: TimelineProvider {
    func placeholder(in context: Context) -> StaticVoiceEntry { StaticVoiceEntry(date: Date()) }
    func getSnapshot(in context: Context, completion: @escaping (StaticVoiceEntry) -> Void) { completion(StaticVoiceEntry(date: Date())) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<StaticVoiceEntry>) -> Void) {
        completion(Timeline(entries: [StaticVoiceEntry(date: Date())], policy: .never))
    }
}

private struct SunLockView: View {
    let state: SunWidgetState

    var body: some View {
        ZStack {
            AccessoryWidgetBackground()
            GeometryReader { proxy in
                let w = proxy.size.width
                let h = proxy.size.height
                let horizonY = h * 0.56
                let horizonW = w * 0.66
                let stroke = max(2.2, h * 0.048)
                let radius = w * 0.20
                let sunBaseY = horizonY - stroke * 0.85
                let centerY = sunBaseY + radius * (1.0 - state.sunRise)

                ZStack {
                    Circle()
                        .fill(.primary)
                        .widgetAccentable()
                        .frame(width: radius * 2, height: radius * 2)
                        .position(x: w / 2, y: centerY)
                        .mask(
                            VStack(spacing: 0) {
                                Rectangle().frame(height: max(0, sunBaseY))
                                Spacer(minLength: 0)
                            }
                        )

                    Rectangle()
                        .fill(.primary)
                        .frame(width: horizonW, height: stroke)
                        .position(x: w / 2, y: horizonY)

                    WavePath(cycles: 2.2, phase: state.wavePhase, inverted: true)
                        .stroke(.primary, style: StrokeStyle(lineWidth: stroke, lineCap: .round, lineJoin: .round))
                        .frame(width: horizonW * 0.72, height: h * 0.10)
                        .position(x: w / 2, y: horizonY + h * 0.16)
                }
                .frame(width: w, height: h)
            }
        }
        .containerBackground(.clear, for: .widget)
        .widgetURL(URL(string: "butlern://open"))
        .accessibilityLabel("Öppna Butlern")
    }
}

private struct SunWidgetView: View {
    let state: SunWidgetState

    private let sunColor = Color(red: 0.84, green: 0.20, blue: 0.13)

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            let h = proxy.size.height
            let horizonY = h * 0.56
            let horizonWidth = w * 0.78
            let stroke = max(3.6, min(5.0, h * 0.029))
            let radius = min(h * 0.34, horizonWidth * 0.21)
            let gap = stroke * 0.9
            let sunBaseY = horizonY - gap
            // När sunRise är 1,0 ligger cirkelns mitt precis vid basen (halvcirkel). Lägre värde sänker solen lugnt.
            let centerY = sunBaseY + radius * (1.0 - state.sunRise)

            ZStack {
                // Solen klipps rent precis ovanför horisontlinjen så inget sticker ut under.
                Circle()
                    .fill(sunColor)
                    .widgetAccentable()
                    .frame(width: radius * 2, height: radius * 2)
                    .position(x: w / 2, y: centerY)
                    .mask(
                        VStack(spacing: 0) {
                            Rectangle().frame(height: max(0, sunBaseY))
                            Spacer(minLength: 0)
                        }
                    )

                // Skarp vit horisontlinje.
                Rectangle()
                    .fill(.white)
                    .frame(width: horizonWidth, height: stroke)
                    .position(x: w / 2, y: horizonY)

                // Övre vågen.
                WavePath(cycles: 2.55, phase: state.wavePhase, inverted: true)
                    .stroke(.white, style: StrokeStyle(lineWidth: stroke, lineCap: .round, lineJoin: .round))
                    .frame(width: horizonWidth * 0.62, height: h * 0.085)
                    .position(x: w / 2, y: horizonY + h * 0.145)

                // Undre vågen.
                WavePath(cycles: 1.6, phase: -state.wavePhase * 0.75, inverted: false)
                    .stroke(.white, style: StrokeStyle(lineWidth: stroke, lineCap: .round, lineJoin: .round))
                    .frame(width: horizonWidth * 0.34, height: h * 0.075)
                    .position(x: w / 2, y: horizonY + h * 0.285)
            }
            .frame(width: w, height: h)
        }
        .containerBackground(Color.black, for: .widget)
        .widgetURL(URL(string: "butlern://open"))
        .accessibilityLabel("Öppna Butlern")
    }
}

private struct WavePath: Shape {
    let cycles: Double
    let phase: Double
    let inverted: Bool

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let samples = 72
        let midY = rect.midY
        let amp = rect.height / 2
        let sign = inverted ? -1.0 : 1.0
        for i in 0...samples {
            let frac = Double(i) / Double(samples)
            let u = frac * 2.0 - 1.0
            let x = rect.minX + CGFloat(frac) * rect.width
            let y = midY + CGFloat(sign * cos(u * .pi * cycles + phase)) * amp
            if i == 0 {
                path.move(to: CGPoint(x: x, y: y))
            } else {
                path.addLine(to: CGPoint(x: x, y: y))
            }
        }
        return path
    }
}
