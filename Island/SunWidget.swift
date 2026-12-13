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
