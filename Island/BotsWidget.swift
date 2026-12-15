import SwiftUI
import WidgetKit
import AppIntents

struct BeachConfiguration: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Bottarna"
    static var description = IntentDescription("Vid problem med synken, håll in en bot på stranden i Butlern och kopiera genvägarna hit.")
    @Parameter(title: "Genvägar om synken saknas") var shortcuts: String?
}

struct BotsEntry: TimelineEntry {
    let date: Date
    let bots: [ShelfBot]
}

struct BotsProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> BotsEntry { BotsEntry(date: .now, bots: []) }

    func snapshot(for configuration: BeachConfiguration, in context: Context) async -> BotsEntry {
        BotsEntry(date: .now, bots: BotShelf.forWidget(BotShelf.load(), shortcuts: configuration.shortcuts))
    }

    func timeline(for configuration: BeachConfiguration, in context: Context) async -> Timeline<BotsEntry> {
        let entry = await snapshot(for: configuration, in: context)
        let entries = (0..<8).map { BotsEntry(date: entry.date.addingTimeInterval(Double($0) * 1800), bots: entry.bots) }
        return Timeline(entries: entries, policy: .atEnd)
    }
}

struct BotsWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: BotShelf.kind, intent: BeachConfiguration.self, provider: BotsProvider()) { entry in
            BotsWidgetView(entry: entry)
        }
        .configurationDisplayName("Bottarna")
        .description("Tryck på ett moln för att prata. Ett brev betyder att du har något nytt.")
        .supportedFamilies([.systemSmall, .systemMedium])
        .contentMarginsDisabled()
    }
}

struct BotsWidgetView: View {
    let entry: BotsEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let hour = Calendar.current.component(.hour, from: entry.date)
        let night = hour < 6 || hour >= 22
        let sunset = hour < 9 || hour >= 17
        let top = night ? Color.indigo.opacity(0.42) : sunset ? Color.indigo : Color(red: 0.16, green: 0.58, blue: 0.89)
        let sand = night ? Color(red: 0.26, green: 0.25, blue: 0.36) : Color(red: 0.98, green: 0.85, blue: 0.68)
        ZStack {
            Canvas { ctx, size in
                let w = size.width, h = size.height
                let orb = CGPoint(x: w * 0.74, y: h * 0.23)
                ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(
                    Gradient(colors: [top, night ? .indigo : sunset ? .orange : .cyan.opacity(0.45)]),
                    startPoint: .zero, endPoint: CGPoint(x: 0, y: h * 0.35)))
                ctx.fill(Path(ellipseIn: CGRect(x: orb.x-45, y: orb.y-45, width: 90, height: 90)),
                         with: .radialGradient(Gradient(colors: [.white.opacity(0.62), .clear]), center: orb, startRadius: 2, endRadius: 45))
                ctx.fill(Path(ellipseIn: CGRect(x: orb.x-9, y: orb.y-9, width: 18, height: 18)), with: .color(.white))
                ctx.fill(Path(CGRect(x: 0, y: h*0.34, width: w, height: h*0.4)), with: .linearGradient(
                    Gradient(colors: [.blue.opacity(0.62), night ? .indigo : .mint]),
                    startPoint: CGPoint(x: 0, y: h*0.34), endPoint: CGPoint(x: 0, y: h*0.56)))
                for i in 0..<38 {
                    let x = w * CGFloat((i * 17) % 38) / 38
                    let y = h * (0.35 + CGFloat(i % 7) * 0.024)
                    ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 4 + CGFloat(i%10), height: 1)), with: .color(.white.opacity(0.4)))
                }
                var shore = Path()
                shore.move(to: CGPoint(x: -3, y: h*0.48))
                shore.addCurve(to: CGPoint(x: w+3, y: h*0.52), control1: CGPoint(x: w*0.34, y: h*0.64), control2: CGPoint(x: w*0.64, y: h*0.39))
                ctx.stroke(shore, with: .color(.white.opacity(0.72)), lineWidth: 5)
                shore.addLine(to: CGPoint(x: w+3, y: h))
                shore.addLine(to: CGPoint(x: -3, y: h))
                ctx.fill(shore, with: .linearGradient(Gradient(colors: [sand, sand.opacity(0.87)]),
                          startPoint: CGPoint(x: 0, y: h*0.5), endPoint: CGPoint(x: 0, y: h)))
            }
            .accessibilityHidden(true)
            if entry.bots.isEmpty {
                VStack(spacing: 0) {
                    MiniCloud(shape: "cloud", news: false).frame(width: 56, height: 56)
                    Text("Öppna stranden").font(.system(.caption, design: .serif)).foregroundStyle(night ? Color.white : .black)
                }.offset(y: 27)
            } else {
                let bots = Array(entry.bots.prefix(family == .systemSmall ? 3 : 6))
                HStack(spacing: 0) {
                    ForEach(Array(bots.enumerated()), id: \.element.id) { i, bot in
                        if let url = URL(string: "butlern://bot/\(bot.id)") {
                            Link(destination: url) {
                                MiniCloud(shape: bot.shape, news: bot.news)
                                    .frame(maxWidth: 78, maxHeight: 76)
                                    .offset(y: i.isMultiple(of: 2) ? 19 : 38)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                    .contentShape(Rectangle())
                            }.accessibilityLabel(bot.name + (bot.news ? ", har något nytt" : ""))
                        }
                    }
                }.padding(.horizontal, 7)
            }
        }
        .widgetURL(URL(string: "butlern://beach"))
        .containerBackground(for: .widget) { night ? Color.black : Color.white }
    }
}

private struct MiniCloud: View {
    let shape: String
    let news: Bool

    var body: some View {
        Canvas { ctx, size in
            let d = min(size.width, size.height) / 100
            ctx.translateBy(x: size.width / 2, y: size.height / 2)
            ctx.scaleBy(x: d, y: d)
            ctx.fill(Path(ellipseIn: CGRect(x: -44, y: 29, width: 78, height: 11)), with: .color(.black.opacity(0.17)))
            var p = Path()
            func puff(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) {
                p.addEllipse(in: CGRect(x: x-r, y: y-r, width: 2*r, height: 2*r))
            }
            switch shape {
            case "dog":
                puff(-31, -6, 15); puff(31, -6, 15); puff(0, 3, 34)
            case "lighthouse":
                puff(0, -22, 18); puff(0, 4, 25); puff(-15, 21, 16); puff(15, 21, 16)
            case "drop":
                puff(12, -28, 12); puff(4, -15, 21); puff(0, 6, 32)
            case "star":
                puff(0, 0, 30)
                for i in 0..<5 {
                    let a = CGFloat(i) * .pi * 0.4
                    puff(sin(a)*28, -cos(a)*28, 14)
                }
            default:
                puff(0, 8, 29)
                for i in 0..<6 {
                    let a = CGFloat(i) * .pi / 3
                    let y = shape == "shell" ? -abs(cos(a))*27 : -cos(a)*20
                    puff(sin(a)*26, y, 19)
                }
            }
            ctx.fill(p, with: .radialGradient(Gradient(colors: [.white, Color(white: 0.98), Color(red: 0.77, green: 0.73, blue: 0.82)]),
                         center: CGPoint(x: -8, y: -16), startRadius: 4, endRadius: 57))
            for x in [-12, 8] {
                ctx.fill(Path(roundedRect: CGRect(x: x, y: -9, width: 8, height: 20), cornerRadius: 4), with: .color(.black))
            }
            if shape == "dog" { ctx.fill(Path(ellipseIn: CGRect(x: -5, y: 12, width: 10, height: 6)), with: .color(.black)) }
        }
        .overlay(alignment: .bottomTrailing) {
            if news { Image(systemName: "envelope.fill").font(.caption).foregroundStyle(.orange).shadow(radius: 1) }
        }
    }
}
