import SwiftUI
import WidgetKit

struct BotsEntry: TimelineEntry {
    let date: Date
    /// Nil när widgeten inte når mappen som den delar med appen.
    let bots: [ShelfBot]?
}

struct BotsProvider: TimelineProvider {
    func placeholder(in context: Context) -> BotsEntry { BotsEntry(date: .now, bots: []) }
    func getSnapshot(in context: Context, completion: @escaping (BotsEntry) -> Void) { completion(BotsEntry(date: .now, bots: BotShelf.load())) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<BotsEntry>) -> Void) {
        // Appen ber om en ny bild när bottarna ändras.
        completion(Timeline(entries: [BotsEntry(date: .now, bots: BotShelf.load())], policy: .never))
    }
}

/// Första versionen: visar att widgeten och appen delar mapp. Figurerna kommer i nästa steg.
struct BotsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: BotShelf.kind, provider: BotsProvider()) { entry in
            BotsWidgetView(entry: entry)
        }
        .configurationDisplayName("Bottarna")
        .description("Dina bottar på stranden. Tryck för att prata med en av dem.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct BotsWidgetView: View {
    let entry: BotsEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let bots = entry.bots {
                if bots.isEmpty {
                    Text("Bottarna").font(.headline)
                    Text("Öppna Butlern en gång, så flyttar de in här.").font(.footnote).foregroundStyle(.secondary)
                } else {
                    Text("Bottarna").font(.headline)
                    ForEach(bots.prefix(family == .systemSmall ? 3 : 4)) { bot in
                        Link(destination: URL(string: "butlern://bot/\(bot.id)")!) {
                            HStack(spacing: 6) {
                                Circle().fill(bot.news ? Color.orange : Color.secondary.opacity(0.3)).frame(width: 7, height: 7)
                                Text(bot.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                                if family != .systemSmall, let line = bot.line {
                                    Text(line).font(.caption).foregroundStyle(.secondary).lineLimit(1).privacySensitive()
                                }
                            }
                        }
                    }
                }
            } else {
                Text("Bottarna").font(.headline)
                Text("Widgeten når inte appens mapp.").font(.footnote).foregroundStyle(.secondary)
                Text(BotShelf.why).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .containerBackground(for: .widget) { Color(red: 0.93, green: 0.88, blue: 0.80) }
        .foregroundStyle(Color(red: 0.12, green: 0.11, blue: 0.10))
    }
}
