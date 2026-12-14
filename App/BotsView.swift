import SwiftUI

/// Karaktärerna svävar över stranden. Håll in en figur för att ordna den.
struct BotsView: View {
    let chat: ChatModel
    @State private var deleting: BotProfile?
    @State private var resetting: BotProfile?
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        GeometryReader { area in
            ScrollView {
                VStack(spacing: 18) {
                    if let problem = chat.problem {
                        Text(problem).font(.footnote).multilineTextAlignment(.center)
                    }
                    if chat.companions.isEmpty {
                        empty
                    } else {
                        collection(width: area.size.width)
                    }
                }
                .foregroundStyle(.white)
                .padding(.top, max(24, min(90, area.size.height * 0.095)))
                .padding(.horizontal, 18)
                .padding(.bottom, 64)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .safeAreaBar(edge: .top, spacing: 0) { Color.clear.frame(height: 56) }
            .scrollEdgeEffectStyle(.soft, for: .top)
            .refreshable { await chat.reloadMenu() }
        }
        .task { if chat.companions.isEmpty { await chat.reloadMenu() } }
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
            Text("\(bot.name), samtalet och karaktärens egna scheman försvinner för alltid.")
        }
    }

    private var empty: some View {
        VStack(spacing: 18) {
            BotFigureView(shape: .cloud, expression: .happy, size: 96, animated: true)
            Text("Din första bot")
                .font(.system(size: 30, design: .serif))
                .shadow(color: .black.opacity(0.35), radius: 5, y: 1)
                .accessibilityAddTraits(.isHeader)
            Button("Skapa en karaktär") { chat.creatingBot = true }
                .buttonStyle(CardButton(dark: true))
        }
        .padding(.top, 16)
    }

    private func collection(width: CGFloat) -> some View {
        let bots = chat.companions
        let capacity = typeSize.isAccessibilitySize ? 1 : max(2, min(4, Int((width - 20) / 112)))
        let count = max(1, min(capacity, bots.count))
        let columns = Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: count)
        return LazyVGrid(columns: columns, alignment: .center, spacing: 30) {
            ForEach(bots) { bot in
                Button {
                    withAnimation(still ? nil : .snappy(duration: 0.32)) { chat.go(bot.id, asBot: true) }
                } label: {
                    BotPortrait(bot: bot, mood: chat.botMoods[bot.id], large: count == 1)
                }
                .buttonStyle(Press())
                .accessibilityLabel(bot.name)
                .accessibilityValue(bot.unreadCount > 0 ? "Oläst svar" : "")
                .contextMenu {
                    Button("Ändra", systemImage: "slider.horizontal.3") { chat.editingBot = bot }
                    Button("Rensa chatt", systemImage: "arrow.counterclockwise") { resetting = bot }
                    Button("Radera", systemImage: "trash", role: .destructive) { deleting = bot }
                }
            }
        }
        .frame(maxWidth: CGFloat(count) * 145)
        .padding(.top, bots.count <= count ? 32 : 0)
    }
}

private struct BotPortrait: View {
    let bot: BotProfile
    let mood: String?
    let large: Bool

    var body: some View {
        VStack(spacing: 12) {
            BotFigureView(shape: bot.botShape, expression: BotExpression.from(state: bot.stateName, mood: mood),
                          size: large ? 92 : 72, animated: true, delay: bot.motionOffset)
                .overlay(alignment: .topTrailing) {
                    if bot.unreadCount > 0 {
                        Circle().fill(.white).frame(width: 9, height: 9)
                            .overlay(Circle().stroke(Color.ink.opacity(0.25), lineWidth: 1))
                            .shadow(color: .black.opacity(0.32), radius: 3)
                            .offset(x: 4, y: -2)
                    }
                }
            Text(bot.name)
                .font(.system(.headline, design: .serif, weight: .medium))
                .lineLimit(2)
                .minimumScaleFactor(0.84)
                .multilineTextAlignment(.center)
                .shadow(color: .black.opacity(0.8), radius: 4, y: 1)
                .shadow(color: .black.opacity(0.35), radius: 1, y: 1)
        }
        .frame(maxWidth: .infinity)
        .contentShape(.rect)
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
            Text("Be den i chatten om du vill lägga in ett schema eller en tyst bakgrundsuppgift.")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.72))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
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

                // Tips om schemalagda uppgifter direkt i chatten
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "clock.badge.checkmark")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Color.ink.opacity(0.7))
                        .padding(.top, 2)
                    Text("Scheman och påminnelser sköts direkt i chatten. Säg bara till karaktären vad den ska göra och när – den kan även köra uppgifter tyst i bakgrunden utan att störa.")
                        .font(.caption)
                        .foregroundStyle(Color.ink.opacity(0.72))
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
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

/// Öppnar dina befintliga rutiner & bevakningar snyggt i ett eget ark från sidomenyn.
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
        .task(id: chat.routineVersion) { await chat.routines.load(from: chat.server) }
        .refreshable { await chat.routines.load(from: chat.server) }
    }
}
