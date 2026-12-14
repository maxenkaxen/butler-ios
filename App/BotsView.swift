import SwiftUI

/// Bottar-fliken i sidomenyn: karaktärerna med sina skulpturala vita figurer + genväg till rutiner & bevakningar.
struct BotsTabView: View {
    let chat: ChatModel
    @State private var creating = false
    @State private var editing: BotProfile?
    @State private var deleting: BotProfile?
    @State private var resetting: BotProfile?
    @State private var showRoutines = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                Haptics.tap()
                creating = true
            } label: {
                Label("Ny karaktär", systemImage: "plus")
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 20))
            .padding(.bottom, 6)

            if chat.companions.isEmpty {
                Text("Skapa en egen karaktär – till exempel en pluggkompis, nyhetsbevakare eller coach som kan höra av sig automatiskt.")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.75))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
            } else {
                VStack(spacing: 4) {
                    ForEach(chat.companions) { bot in
                        BotMenuRow(
                            bot: bot,
                            place: chat.backdrop(of: bot.id).name,
                            selected: chat.open == bot.id
                        ) {
                            chat.go(bot.id)
                        }
                        .contextMenu {
                            Button("Ändra", systemImage: "slider.horizontal.3") { editing = bot }
                            Button("Rensa chatt", systemImage: "arrow.counterclockwise") { resetting = bot }
                            Button("Radera", systemImage: "trash", role: .destructive) { deleting = bot }
                        }
                    }
                }
            }

            Text("Övrigt")
                .font(.footnote.weight(.medium))
                .foregroundStyle(.white.opacity(0.68))
                .padding(.horizontal, 14)
                .padding(.top, 18)
                .padding(.bottom, 2)
                .accessibilityAddTraits(.isHeader)

            Button {
                Haptics.tap()
                showRoutines = true
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(.white.opacity(0.88))
                        .frame(width: 30, height: 30)
                        .background(.white.opacity(0.12), in: .circle)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Rutiner & bevakningar")
                            .font(.subheadline.weight(.medium))
                        Text("Morgonrapport, scheman och påminnelser")
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.65))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.55))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 18))
        }
        .sheet(isPresented: $creating) {
            BotEditorSheet(chat: chat, existing: nil)
        }
        .sheet(item: $editing) { bot in
            BotEditorSheet(chat: chat, existing: bot)
        }
        .sheet(isPresented: $showRoutines) {
            RoutinesSheet(chat: chat)
        }
        .alert("Rensa samtalet?", isPresented: Binding { resetting != nil } set: { if !$0 { resetting = nil } }, presenting: resetting) { bot in
            Button("Avbryt", role: .cancel) {}
            Button("Rensa", role: .destructive) { chat.resetBot(bot) }
        } message: { bot in
            Text("Meddelandena med \(bot.name) rensas, men själva karaktären ligger kvar.")
        }
        .alert("Radera karaktären?", isPresented: Binding { deleting != nil } set: { if !$0 { deleting = nil } }, presenting: deleting) { bot in
            Button("Avbryt", role: .cancel) {}
            Button("Radera", role: .destructive) { chat.deleteBot(bot) }
        } message: { bot in
            Text("\(bot.name) och hela dess samtal försvinner för alltid.")
        }
    }
}

private struct BotMenuRow: View {
    let bot: BotProfile
    let place: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                BotFigureView(shape: bot.botShape, expression: bot.expression, size: 38, animated: false)
                    .frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(bot.name)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        if let checkin = bot.checkin, !checkin.isEmpty {
                            HStack(spacing: 2) {
                                Image(systemName: "clock")
                                    .font(.system(size: 9, weight: .semibold))
                                Text(checkin)
                                    .font(.caption2.monospacedDigit())
                            }
                            .foregroundStyle(.white.opacity(0.72))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(.white.opacity(0.12), in: .capsule)
                        }
                    }
                    Text("\(place) · \(bot.brainChoice.name)")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.68))
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                if bot.unreadCount > 0 && !selected {
                    Circle().fill(.white).frame(width: 8, height: 8)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? Color.white.opacity(0.16) : .clear, in: .rect(cornerRadius: 18))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(bot.unreadCount > 0 && !selected ? "\(bot.name), oläst" : bot.name)
    }
}

/// Diskret, levande karaktärsbricka i toppen när man chattar med en bot.
struct BotHeaderPill: View {
    let bot: BotProfile
    let expression: BotExpression
    let tap: () -> Void

    var body: some View {
        Button(action: tap) {
            HStack(spacing: 8) {
                BotFigureView(shape: bot.botShape, expression: expression, size: 26, animated: true)
                Text(bot.name)
                    .font(.system(size: 16, weight: .medium, design: .serif))
                    .foregroundStyle(Color.ink)
                    .lineLimit(1)
            }
            .padding(.leading, 10)
            .padding(.trailing, 14)
            .frame(height: 44)
            .frost(Capsule(), white: 0.34)
            .contentShape(.capsule)
        }
        .buttonStyle(Press())
        .accessibilityLabel("\(bot.name), tryck för att ändra")
    }
}

/// Lugn välkomstbild i mitten av skärmen när ett samtal med en karaktär är tomt.
struct BotEmptyHero: View {
    let bot: BotProfile
    let expression: BotExpression
    let edit: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            BotFigureView(shape: bot.botShape, expression: expression, size: 92, animated: true)
            Text(bot.name)
                .font(.system(size: 30, design: .serif))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.35), radius: 6, y: 1)
            Text(bot.persona)
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.84))
                .multilineTextAlignment(.center)
                .lineLimit(4)
                .shadow(color: .black.opacity(0.35), radius: 4, y: 1)
                .padding(.horizontal, 28)
            if let checkin = bot.checkinSummary {
                Label(checkin, systemImage: "clock")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white.opacity(0.85))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(.black.opacity(0.22), in: .capsule)
            }
            Button("Ändra karaktär", action: edit)
                .font(.caption.weight(.medium))
                .foregroundStyle(.white.opacity(0.82))
                .padding(.top, 2)
        }
        .frame(maxWidth: 320)
    }
}

/// Ark för att skapa eller ändra en karaktär med live-förhandsvisning av figuren.
struct BotEditorSheet: View {
    let chat: ChatModel
    let existing: BotProfile?
    @State private var draft: BotDraft
    @State private var previewMood = BotExpression.happy
    @State private var busy = false
    @State private var removing = false
    @State private var problem: String?
    @Environment(\.dismiss) private var dismiss

    private static let previewCycle: [BotExpression] = [.happy, .idle, .curious, .wink, .thinking, .sleep]

    init(chat: ChatModel, existing: BotProfile?) {
        self.chat = chat
        self.existing = existing
        if let existing {
            _draft = State(initialValue: BotDraft(bot: existing, backdrop: chat.backdrop(of: existing.id)))
        } else {
            _draft = State(initialValue: BotDraft())
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                SheetBar(title: existing == nil ? "Ny karaktär" : existing!.name, ready: draft.valid, busy: busy, done: save)

                // Live-förhandsvisning av karaktären på mörk stämningsyta – tryck för att testa uttryck!
                VStack(spacing: 10) {
                    Button {
                        Haptics.tap()
                        let next = ((Self.previewCycle.firstIndex(of: previewMood) ?? 0) + 1) % Self.previewCycle.count
                        previewMood = Self.previewCycle[next]
                    } label: {
                        BotFigureView(shape: draft.shape, expression: previewMood, size: 96, animated: true)
                            .frame(maxWidth: .infinity)
                            .frame(height: 132)
                            .background(
                                LinearGradient(
                                    colors: [Color(red: 0.11, green: 0.15, blue: 0.22), Color(red: 0.17, green: 0.23, blue: 0.30)],
                                    startPoint: .top, endPoint: .bottom
                                ),
                                in: .rect(cornerRadius: 22)
                            )
                    }
                    .buttonStyle(.plain)
                    Text("Tryck på figuren för att se dess uttryck")
                        .font(.caption)
                        .foregroundStyle(Color.ink.opacity(0.6))
                }

                // Formväljare
                section("Form") {
                    HStack(spacing: 8) {
                        ForEach(BotShape.allCases) { shape in
                            let picked = draft.shape == shape
                            Button {
                                Haptics.tap()
                                draft.shape = shape
                            } label: {
                                VStack(spacing: 6) {
                                    BotFigureView(shape: shape, expression: picked ? .happy : .idle, size: 34, animated: false)
                                        .frame(width: 46, height: 46)
                                        .background(Color(red: 0.12, green: 0.16, blue: 0.23), in: .rect(cornerRadius: 14))
                                        .overlay {
                                            if picked {
                                                RoundedRectangle(cornerRadius: 14)
                                                    .stroke(Color.ink, lineWidth: 2)
                                            }
                                        }
                                    Text(shape.label)
                                        .font(.caption2.weight(picked ? .semibold : .regular))
                                        .foregroundStyle(Color.ink.opacity(picked ? 1 : 0.7))
                                }
                                .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                // Namn & Personlighet
                section("Namn") {
                    TextField("Till exempel Pluggkompisen eller Träningscoachen", text: $draft.name)
                        .padding(14)
                        .background(.white, in: .rect(cornerRadius: 14))
                }

                section("Roll & personlighet") {
                    TextField("Beskriv hur den pratar och vad den ska hjälpa dig med…", text: $draft.persona, axis: .vertical)
                        .lineLimit(4...8)
                        .padding(14)
                        .background(.white, in: .rect(cornerRadius: 14))
                    if let note = draft.validationNote, !draft.name.isEmpty || !draft.persona.isEmpty {
                        Text(note).font(.caption).foregroundStyle(Color.ink.opacity(0.65))
                    }
                }

                // Plats & AI-modell
                section("Bakgrundsplats") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 98), spacing: 8)], spacing: 8) {
                        ForEach(Backdrop.allCases, id: \.self) { place in
                            let picked = draft.backdrop == place
                            Button {
                                Haptics.tap()
                                draft.backdrop = place
                            } label: {
                                Text(place.name)
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(picked ? .white : Color.ink)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .background(picked ? Color.ink : .white, in: .rect(cornerRadius: 12))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                section("AI-modell") {
                    HStack(spacing: 8) {
                        ForEach(Brain.allCases) { choice in
                            let picked = draft.brain == choice
                            Button {
                                Haptics.tap()
                                draft.brain = choice
                            } label: {
                                Text(choice.name)
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(picked ? .white : Color.ink)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .background(picked ? Color.ink : .white, in: .rect(cornerRadius: 12))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                // Valfri automatisk rutin (hör av sig en viss tid varje dag)
                VStack(alignment: .leading, spacing: 10) {
                    Toggle("Hör av sig automatiskt varje dag", isOn: $draft.hasCheckin)
                        .font(.subheadline.weight(.medium))
                        .tint(Color.ink)
                    if draft.hasCheckin {
                        HStack {
                            Text("Klockslag").font(.subheadline).foregroundStyle(Color.ink.opacity(0.75))
                            Spacer()
                            DatePicker("Klockslag", selection: $draft.checkinClock, displayedComponents: .hourAndMinute)
                                .labelsHidden()
                        }
                        Text("Karaktären skriver ett kort eget meddelande vid den tiden varje dag och skickar en notis till din telefon.")
                            .font(.caption)
                            .foregroundStyle(Color.ink.opacity(0.65))
                    }
                }
                .padding(16)
                .background(.white, in: .rect(cornerRadius: 16))

                if let problem {
                    Text(problem)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }

                if let existing {
                    Button("Radera \(existing.name)", role: .destructive) {
                        removing = true
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(.white, in: .rect(cornerRadius: 14))
                }
            }
            .padding(20)
        }
        .scrollDismissesKeyboard(.interactively)
        .sheetPaper()
        .alert("Radera \(existing?.name ?? "karaktären")?", isPresented: $removing) {
            Button("Avbryt", role: .cancel) {}
            Button("Radera", role: .destructive) {
                if let existing { chat.deleteBot(existing) }
                dismiss()
            }
        } message: {
            Text("Karaktären och hela dess samtal försvinner för alltid.")
        }
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.footnote.weight(.medium))
                .foregroundStyle(Color.ink.opacity(0.75))
            content()
        }
    }

    private func save() {
        guard draft.valid, !busy else { return }
        busy = true
        problem = nil
        Task {
            let error = await chat.saveBot(draft, existing: existing)
            busy = false
            if let error {
                problem = error
            } else {
                Haptics.landed()
                dismiss()
            }
        }
    }
}

/// Öppnar dina befintliga rutiner & bevakningar snyggt i ett eget ark från Bottar-fliken.
struct RoutinesSheet: View {
    let chat: ChatModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Rutiner")
                        .font(.system(size: 28, design: .serif))
                    Spacer()
                    Button("Klar") { dismiss() }
                        .buttonStyle(CardButton(dark: true))
                }
                .padding(.top, 8)
                RoutinesView(chat: chat)
            }
            .padding(20)
        }
        .background(
            LinearGradient(
                colors: [Color(red: 0.14, green: 0.20, blue: 0.28), Color(red: 0.21, green: 0.27, blue: 0.34)],
                startPoint: .top, endPoint: .bottom
            )
            .ignoresSafeArea()
        )
        .foregroundStyle(.white)
        .task { await chat.routines.load(from: chat.server) }
    }
}
