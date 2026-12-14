import SwiftUI

/// Rutinerna i sidomenyn. Maxs egna ligger först.
struct RoutinesView: View {
    let chat: ChatModel
    @State private var changing: Routine?

    private var list: RoutineList { chat.routines }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !list.ready {
                note("Rutinerna kommer när Butlern har uppdaterats.")
            } else if let all = list.all {
                let mine = all.filter(\.mine)
                if let problem = list.problem { note(problem) }
                header("Dina")
                if mine.isEmpty { note("Du har inga egna rutiner än.") } else { group(mine) }
                if mine.contains(where: { $0.model != nil }) {
                    note("Be Butlern i en chatt om du vill ha en ny rutin. Den använder modellen du väljer där.")
                } else {
                    note("Be Butlern i chatten om du vill ha en ny rutin.")
                }
                header("Butlerns egna").padding(.top, 14)
                group(all.filter { !$0.mine })
            } else if let problem = list.problem {
                note(problem)
            } else {
                ProgressView().tint(.white).frame(maxWidth: .infinity).padding(.top, 40)
            }
        }
        .animation(.smooth(duration: 0.3), value: list.all)
        .sheet(item: $changing) { RoutineSheet(routine: $0, chat: chat) }
    }

    private func header(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 25, design: .serif))
            .shadow(color: .black.opacity(0.3), radius: 5)
            .padding(.horizontal, 8)
            .accessibilityAddTraits(.isHeader)
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.footnote)
            .shadow(color: .black.opacity(0.35), radius: 4)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 8)
    }

    private func group(_ routines: [Routine]) -> some View {
        VStack(spacing: 0) {
            ForEach(routines) { routine in
                if routine.id != routines.first?.id {
                    Rectangle().fill(Color.ink.opacity(0.1)).frame(height: 1).padding(.leading, 16)
                }
                RoutineRow(routine: routine, open: { changing = routine }) { on in
                    Task { await list.turn(routine, on: on, at: chat.server) }
                }
                .disabled(list.changes[routine.id] != nil)
            }
        }
        .paper()
    }
}

private struct RoutineRow: View {
    let routine: Routine
    let open: () -> Void
    let turn: (Bool) -> Void

    var body: some View {
        HStack(spacing: 10) {
            if routine.opens {
                Button(action: open) { words }
                    .buttonStyle(Press())
                    .accessibilityHint("Ändra eller ta bort")
            } else {
                words
            }
            if let on = routine.on {
                Toggle(routine.text, isOn: Binding { on } set: { turn($0) })
                    .labelsHidden()
                    .tint(Color.ink)
                    .environment(\.colorScheme, .light)
                    .disabled(routine.blocked != nil)
            } else if routine.opens {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.sign)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(routine.text).font(.subheadline.weight(.semibold)).lineLimit(3)
            Text(routine.blocked ?? routine.timing()).font(.footnote).foregroundStyle(Color.ink.opacity(0.75))
            RoutineModel(routine: routine)
        }
        .multilineTextAlignment(.leading)
        .opacity(routine.on == false ? 0.6 : 1)
        .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
        .contentShape(.rect)
    }
}

private struct RoutineModel: View {
    let routine: Routine

    var body: some View {
        if let name = routine.modelName {
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.caption.weight(.medium))
                if let lastRun = routine.lastRun {
                    Text(lastRun).font(.caption).fixedSize(horizontal: false, vertical: true)
                }
            }
            .foregroundStyle(Color.ink.opacity(0.7))
            .padding(.top, 2)
        }
    }
}

/// Ändrar eller tar bort en rutin.
struct RoutineSheet: View {
    let routine: Routine
    let chat: ChatModel
    @State private var text: String
    @State private var clock: Date
    @State private var days: Set<Int>
    @State private var once: Date
    @State private var earliest = Date.now
    @State private var busy = false
    @State private var removing = false
    @State private var problem: String?
    @Environment(\.dismiss) private var dismiss

    private static let names = ["måndag", "tisdag", "onsdag", "torsdag", "fredag", "lördag", "söndag"]
    private static let letters = ["M", "T", "O", "T", "F", "L", "S"]

    init(routine: Routine, chat: ChatModel) {
        self.routine = routine
        self.chat = chat
        _text = State(initialValue: routine.text)
        _clock = State(initialValue: routine.time.flatMap { Routine.date($0) } ?? .now)
        _days = State(initialValue: Set(routine.days ?? []))
        _once = State(initialValue: routine.once.map { Date(timeIntervalSince1970: $0 / 1000) } ?? .now)
    }

    private var own: Bool { routine.kind == "schema" }
    private var words: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var ready: Bool { !words.isEmpty && (routine.days == nil || !days.isEmpty) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                SheetBar(title: own ? "Ändra rutinen" : routine.text, ready: ready, busy: busy, done: save)
                if own {
                    TextField("Vad ska Butlern göra?", text: $text, axis: .vertical)
                        .lineLimit(1...6)
                        .padding(14)
                        .background(.white, in: .rect(cornerRadius: 14))
                } else if let detail = routine.detail {
                    Text(detail).foregroundStyle(Color.ink.opacity(0.8))
                }
                timing
                RoutineModel(routine: routine)
                if let problem { Text(problem).font(.subheadline.weight(.medium)) }
                if routine.removable {
                    Button("Ta bort") { removing = true }
                        .buttonStyle(CardButton(wide: true))
                        .disabled(busy)
                }
            }
            .padding(20)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
        .environment(\.locale, Routine.swedish)
        .interactiveDismissDisabled(busy)
        .presentationDetents(routine.editable ? [.large] : [.medium])
        .sheetPaper()
        .alert("Ta bort rutinen?", isPresented: $removing) {
            Button("Avbryt", role: .cancel) {}
            Button("Ta bort", role: .destructive, action: remove)
        } message: {
            Text("Butlern slutar med \"\(routine.text)\".")
        }
    }

    @ViewBuilder private var timing: some View {
        if routine.editable, routine.once != nil {
            DatePicker("När", selection: $once, in: earliest..., displayedComponents: [.date, .hourAndMinute])
                .padding(14)
                .background(.white, in: .rect(cornerRadius: 14))
        } else if routine.editable, routine.time != nil {
            VStack(spacing: 14) {
                DatePicker("Klockan", selection: $clock, displayedComponents: .hourAndMinute)
                    .datePickerStyle(.wheel)
                    .labelsHidden()
                    .frame(maxWidth: .infinity)
                if routine.days != nil { week }
            }
            .padding(14)
            .background(.white, in: .rect(cornerRadius: 14))
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Text(routine.timing()).font(.body.weight(.semibold))
                if routine.editable {
                    Text("Be Butlern i chatten om du vill ändra tiden.").font(.footnote).foregroundStyle(Color.ink.opacity(0.75))
                }
            }
        }
    }

    private var week: some View {
        HStack(spacing: 4) {
            ForEach(1...7, id: \.self) { day in
                let on = days.contains(day)
                Button { days = on ? days.subtracting([day]) : days.union([day]) } label: {
                    Text(Self.letters[day - 1])
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(on ? .white : Color.ink)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(on ? Color.ink : Color.ink.opacity(0.07), in: .rect(cornerRadius: 13))
                }
                .buttonStyle(Press())
                .accessibilityLabel(Self.names[day - 1])
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .sensoryFeedback(.selection, trigger: days)
    }

    private func save() {
        let edits = routine.edits(text: words, time: Routine.clock(clock), days: days.sorted(), once: once)
        guard !edits.isEmpty else { return dismiss() }
        if routine.once != nil, once <= .now {
            problem = "Välj en tid som inte redan har passerat."
            return
        }
        act { await chat.routines.change(routine, edits, at: chat.server) }
    }

    private func remove() {
        act { await chat.routines.remove(routine, at: chat.server) }
    }

    /// Arket stängs först när servern har gjort det.
    private func act(_ work: @escaping () async -> String?) {
        busy = true
        Task {
            problem = await work()
            busy = false
            if problem == nil { dismiss() }
        }
    }
}
