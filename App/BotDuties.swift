import SwiftUI

/// Något en bot gjorde utan att Max bad om det.
struct BotInitiative: Decodable, Identifiable, Equatable {
    let id: Int
    let ts: Double
    let text: String

    /// "17:02" idag, "Igår", "I fredags" och sedan datumet.
    func day(now: Date = .now, calendar: Calendar = .current) -> String {
        let date = Date(timeIntervalSince1970: ts / 1000)
        let between = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        if between <= 0 { return Routine.clock(date, calendar: calendar) }
        if between == 1 { return "Igår" }
        let style = Date.FormatStyle(locale: Routine.swedish, calendar: calendar, timeZone: calendar.timeZone)
        if between < 7 { return "I \(date.formatted(style.weekday(.wide)))s" }
        return date.formatted(style.day().month(.abbreviated))
    }
}

/// Vad boten sköter på bestämda tider och vad den har hittat på själv.
struct BotDutiesSheet: View {
    let chat: ChatModel
    let bot: BotProfile
    @State private var changing: Routine?
    @State private var initiatives: [BotInitiative]?
    @State private var noticeProblem: String?
    @State private var levelProblem: String?
    @Environment(\.dismiss) private var dismiss

    private var list: RoutineList { chat.routines }
    private var currentBot: BotProfile { chat.bots.first { $0.id == bot.id } ?? bot }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text(bot.name).font(.system(size: 30, design: .serif)).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button("Klar") { dismiss() }.buttonStyle(CardButton(dark: true))
                }
                Text(bot.line).foregroundStyle(Color.ink.opacity(0.8)).lineLimit(4)

                header("Sköter")
                duties
                scheduleLevelChoice
                noticeChoice
                header("På eget initiativ")
                own
            }
            .padding(20)
        }
        .sheetPaper()
        .presentationDetents([.medium, .large])
        .animation(.smooth(duration: 0.3), value: list.all)
        .task(id: chat.routineVersion) {
            await list.load(from: chat.server)
            guard let server = chat.server else { initiatives = Self.demo; return }
            if let found = try? await server.initiatives(bot.id), !Task.isCancelled { initiatives = found }
        }
        .sheet(item: $changing) { RoutineSheet(routine: $0, chat: chat) }
    }

    @ViewBuilder private var duties: some View {
        if let problem = list.problem { note(problem) }
        if let all = list.all {
            let mine = all.filter { $0.bot == bot.id }
            if mine.isEmpty {
                note("Inget än. Skriv till \(bot.name) vad den ska göra och när.")
            } else {
                card {
                    ForEach(mine) { routine in
                        if routine.id != mine.first?.id { line }
                        RoutineRow(routine: routine, owner: currentBot, open: { changing = routine }) { on in
                            Task { await list.turn(routine, on: on, at: chat.server) }
                        }
                        .disabled(list.changes[routine.id] != nil)
                    }
                }
                note("Skriv till \(bot.name) om du vill ändra en tid eller lägga till något.")
            }
        } else if list.problem == nil {
            ProgressView().frame(maxWidth: .infinity).padding(.vertical, 24)
        }
    }

    /// Nivån som används när boten kör sina scheman, helt separat från chattens nivå.
    @ViewBuilder private var scheduleLevelChoice: some View {
        header("Nivå för scheman")
        LevelRow(chosen: currentBot.effectiveScheduleLevel, choose: { new in
            Task { levelProblem = await chat.setScheduleLevel(new, for: bot.id) }
        })
        note(levelProblem ?? "Gäller scheman med automatiskt modellval. Chatten och rutiner med en bestämd modell behåller sina val.")
    }

    /// Boten i listan är den färska. Den som arket öppnades med ändras inte.
    @ViewBuilder private var noticeChoice: some View {
        if let mode = currentBot.notices {
            header("Notiser")
            Picker("Notiser från \(bot.name)", selection: Binding(get: { mode }, set: { new in
                Task { noticeProblem = await chat.setNotices(new, for: bot.id) }
            })) {
                ForEach(NoticeMode.allCases) { Text($0.name).tag($0) }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("notisval")
            note(noticeProblem ?? mode.note(bot.name))
        }
    }

    @ViewBuilder private var own: some View {
        if let initiatives, !initiatives.isEmpty {
            card {
                ForEach(initiatives) { item in
                    if item.id != initiatives.first?.id { line }
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(item.day())
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(Color.ink.opacity(0.65))
                            .frame(minWidth: 58, alignment: .leading)
                        Text(item.text).font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .accessibilityElement(children: .combine)
                }
            }
        } else {
            note("Inget än. När det är tunt letar \(bot.name) vidare på egen hand och säger till om den hittar något.")
        }
    }

    private func header(_ text: String) -> some View {
        Text(text).font(.system(size: 21, design: .serif)).padding(.top, 14).accessibilityAddTraits(.isHeader)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.footnote).foregroundStyle(Color.ink.opacity(0.75)).fixedSize(horizontal: false, vertical: true)
    }

    private var line: some View { Rectangle().fill(Color.ink.opacity(0.1)).frame(height: 1).padding(.leading, 16) }

    private func card(@ViewBuilder _ rows: () -> some View) -> some View {
        VStack(spacing: 0) { rows() }.background(.white, in: .rect(cornerRadius: 20))
    }

    private static var demo: [BotInitiative] {
        let now = Date.now.timeIntervalSince1970 * 1000
        return [BotInitiative(id: 1, ts: now, text: "Tunt på Blocket, så jag kollade Tradera också."),
                BotInitiative(id: 2, ts: now - 86_400_000, text: "Räknade ut vad en sådan skärm brukar kosta begagnad.")]
    }
}
