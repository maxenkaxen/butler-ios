import SwiftUI
import WidgetKit

struct SunEntry: TimelineEntry {
    let state: SunWidgetState
    var date: Date { state.date }
}

struct SunTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> SunEntry {
        SunEntry(state: .fixed)
    }

    func getSnapshot(in context: Context, completion: @escaping (SunEntry) -> Void) {
        completion(SunEntry(state: .fixed))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SunEntry>) -> Void) {
        completion(Timeline(entries: [SunEntry(state: .fixed)], policy: .never))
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
            Image("WidgetLockIcon")
                .resizable()
                .scaledToFit()
                .padding(8)
                .foregroundStyle(.primary)
                .widgetAccentable()
        }
        .containerBackground(.clear, for: .widget)
        .widgetURL(URL(string: "butlern://open"))
        .accessibilityLabel("Öppna Butlern")
    }
}

private struct SunWidgetView: View {
    let state: SunWidgetState

    var body: some View {
        Image("WidgetIcon")
            .resizable()
            .scaledToFit()
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .containerBackground(Color.black, for: .widget)
            .widgetURL(URL(string: "butlern://open"))
            .accessibilityLabel("Öppna Butlern")
    }
}
