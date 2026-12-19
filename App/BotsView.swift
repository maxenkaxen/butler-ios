import SwiftUI
import QuartzCore

/// Bottarna ligger som moln på sanden. Själva molnen ritas av FigureStage, här finns namnen, bubblan och trycken.
/// Håll in ett moln för att ordna det.
struct BotsView: View {
    let chat: ChatModel
    @Binding var party: Beach.Party
    @State private var hasDraft = false
    @State private var openedMeeting: BeachMeeting?
    @State private var copied = false
    @State private var deleting: BotProfile?
    @State private var resetting: BotProfile?
    @Environment(\.accessibilityReduceMotion) private var still

    /// Den som sagt något senast är den enda som pratar, annars blir stranden full av bubblor.
    private var speaker: BotProfile? { chat.companions.filter { $0.news != nil }.max { ($0.last?.ts ?? 0) < ($1.last?.ts ?? 0) } }

    var body: some View {
        GeometryReader { area in
            let top = area.safeAreaInsets.top
            let size = CGSize(width: area.size.width, height: area.size.height + top + area.safeAreaInsets.bottom)
            ZStack(alignment: .topLeading) {
                if chat.companions.isEmpty {
                    empty.position(x: size.width / 2, y: size.height * 0.87)
                } else {
                    let places = Array(zip(chat.companions, Beach.spots(chat.companions.count, in: size)))
                    water(size)
                    if chat.companions.count > 1 {
                        BeachGathering(party: $party, bots: chat.companions) {
                            if !chat.gather(party) { hasDraft = true }
                        }
                        .position(x: size.width / 2, y: max(top + 90, size.height * 0.204))
                    }
                    ForEach(places, id: \.0.id) { bot, spot in cloud(bot, at: spot) }
                    ForEach(chat.beachMeetings) { meeting in
                        BeachPost(meeting: meeting, bots: chat.companions, size: size) {
                            openedMeeting = meeting
                        }
                    }
                    if !party.choosing, let speaker, let words = speaker.news, let spot = places.first(where: { $0.0.id == speaker.id })?.1 {
                        bubble(words, from: speaker, at: spot, in: size)
                    }
                }
                if let problem = chat.problem {
                    Text(problem)
                        .font(.footnote)
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .shadow(color: .black.opacity(0.5), radius: 4)
                        .frame(width: size.width - 60)
                        .position(x: size.width / 2, y: top + 84)
                }
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .offset(y: -top)
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .task { if chat.companions.isEmpty { await chat.reloadMenu() } }
        // Uppdragen behövs för att kunna säga vad som försvinner med en bot.
        .task(id: chat.routineVersion) { await chat.routines.load(from: chat.server) }
        .onChange(of: chat.companions.map(\.id)) { _, ids in party.keep(ids) }
        .task(id: chat.splash?.at) {
            guard let splash = chat.splash else { return }
            do { try await Task.sleep(for: .milliseconds(2400)) } catch { return }
            if chat.splash == splash { chat.splash = nil }
        }
        .alert("Du har ett utkast", isPresented: $hasDraft) {
            Button("Öppna utkastet") {
                if let id = party.ids.first { chat.go(id, asBot: true) }
            }
            Button("Avbryt", role: .cancel) {}
        } message: {
            Text("Första boten har ett eget utkast. Du kan öppna det utan att bjuda in de andra.")
        }
        .sheet(item: $openedMeeting) { meeting in
            MeetingSheet(chat: chat, id: meeting.id)
        }
        .alert("Genvägar kopierade", isPresented: $copied) {
            Button("OK") {}
        } message: {
            Text("Håll in widgeten Bottarna på hemskärmen, välj Redigera widget och klistra in genvägarna. De används bara om synken saknas. Kopiera igen om du byter bottar.")
        }
        .alert("Rensa samtalet?", isPresented: Binding { resetting != nil } set: { if !$0 { resetting = nil } }, presenting: resetting) { bot in
            Button("Avbryt", role: .cancel) {}
            Button("Rensa", role: .destructive) { chat.resetBot(bot) }
        } message: { bot in
            Text("Meddelandena med \(bot.name) rensas. Uppdragen ligger kvar.")
        }
        .alert("Ta bort boten?", isPresented: Binding { deleting != nil } set: { if !$0 { deleting = nil } }, presenting: deleting) { bot in
            Button("Avbryt", role: .cancel) {}
            Button("Ta bort", role: .destructive) { chat.deleteBot(bot) }
        } message: { bot in
            Text(chat.farewell(bot))
        }
    }

    private var empty: some View {
        VStack(spacing: 14) {
            Text("Din första bot")
                .font(.system(size: 28, design: .serif))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.4), radius: 5, y: 1)
                .accessibilityAddTraits(.isHeader)
            Button("Skapa en bot") { chat.creatingBot = true }
                .buttonStyle(CardButton(dark: true))
        }
    }

    private func water(_ size: CGSize) -> some View {
        Color.clear
            .frame(width: size.width, height: size.height * 0.135)
            .contentShape(.rect)
            .onTapGesture(coordinateSpace: .local) { point in
                guard !still, !party.choosing, size.width > 0, size.height > 0 else { return }
                Haptics.landed()
                chat.splash = Beach.Splash(x: Double(point.x / size.width), y: 0.40 + Double(point.y / size.height), at: CACurrentMediaTime())
            }
            .position(x: size.width / 2, y: size.height * 0.4675)
            .accessibilityHidden(true)
    }

    private func go(_ bot: BotProfile) {
        if party.choosing {
            guard party.ids.count < 3 || party.ids.contains(bot.id) else { Haptics.warning(); return }
            Haptics.tap()
            withAnimation(still ? nil : .snappy(duration: 0.25)) { party.toggle(bot.id) }
            return
        }
        withAnimation(still ? nil : .snappy(duration: 0.32)) { chat.go(bot.id, asBot: true) }
    }

    private func cloud(_ bot: BotProfile, at spot: Beach.Spot) -> some View {
        let height = spot.half * 2 + 34
        let dark = Daylight.at(Daylight.hour()).night > 0.5
        return Button { go(bot) } label: {
            Text(bot.name)
                .font(.system(.headline, design: .serif, weight: .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(dark ? .white : Color(red: 0.17, green: 0.11, blue: 0.07))
                .shadow(color: .black.opacity(dark ? 0.6 : 0), radius: 4, y: 1)
                .padding(.horizontal, 6)
                .frame(width: max(84, spot.half * 2.1), height: height, alignment: .bottom)
                .contentShape(.rect)
        }
        .buttonStyle(Press())
        .background {
            if let index = party.ids.firstIndex(of: bot.id) {
                Ellipse()
                    .stroke(.white.opacity(0.86), lineWidth: 1.6)
                    .background(Ellipse().fill(.white.opacity(0.27)).blur(radius: 5))
                    .shadow(color: .white, radius: 5)
                    .frame(width: spot.half * 2.03, height: spot.half * 0.56)
                    .overlay(alignment: .trailing) {
                        Image(systemName: index == 0 ? "star.fill" : "checkmark")
                            .font(.system(size: 10, weight: .bold)).foregroundStyle(Color.ink)
                            .frame(width: 22, height: 22).background(.white, in: Circle())
                            .offset(x: 4)
                    }
                    .offset(y: height * 0.5 - 36)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .accessibilityLabel(bot.name)
        .accessibilityAddTraits(party.ids.contains(bot.id) ? .isSelected : [])
        .accessibilityValue(bot.unreadCount > 0 ? "Har något nytt" : bot.stateName == "sleep" ? "Sover" : bot.stateName == "dots" || bot.stateName == "work" ? "Jobbar" : "")
        .contextMenu {
            Button("Se uppdrag", systemImage: "list.bullet") { chat.dutiesOf = bot }
            if !party.choosing {
                Menu("På stranden", systemImage: "beach.umbrella") {
                    Picker("Aktivitet", selection: Binding<BeachActivity?>(
                        get: { chat.beachActivities[bot.id] },
                        set: { chat.beachActivity($0, for: bot.id) }
                    )) {
                        Text("Följ dygnet").tag(Optional<BeachActivity>.none)
                        ForEach(BeachActivity.allCases, id: \.self) { item in
                            Text(item.title).tag(Optional(item))
                        }
                    }
                }
            }
            Button("Kopiera genvägar till widgeten", systemImage: "square.on.square") {
                let order = [bot] + chat.companions.filter { $0.id != bot.id }
                let list = order.map { ShelfBot(id: $0.id, name: "", shape: $0.botShape.rawValue, news: false) }
                UIPasteboard.general.setItems([["public.utf8-plain-text": BotShelf.shortcuts(list)]],
                    options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(300)])
                copied = true
            }
            Button("Ändra", systemImage: "slider.horizontal.3") { chat.editingBot = bot }
            Button("Rensa chatt", systemImage: "arrow.counterclockwise") { resetting = bot }
            Button("Ta bort", systemImage: "trash", role: .destructive) { deleting = bot }
        }
        .position(x: spot.x, y: spot.foot + 30 - height / 2)
    }

    /// Bubblan ligger i en ruta vars kant möter molnet, så att texten får växa bort från det.
    private func bubble(_ words: String, from bot: BotProfile, at spot: Beach.Spot, in size: CGSize) -> some View {
        let width: CGFloat = 150, room: CGFloat = 130
        let corner = (big: CGFloat(19), small: CGFloat(5))
        let center: CGPoint = switch spot.side {
        case .above: CGPoint(x: min(size.width - width / 2 - 10, max(width / 2 + 10, spot.x)), y: spot.foot - spot.half * 2.15 - room / 2)
        case .left: CGPoint(x: spot.x - spot.half - 2 - width / 2, y: spot.foot - spot.half * 0.28 - room / 2)
        case .right: CGPoint(x: spot.x + spot.half + 2 + width / 2, y: spot.foot - spot.half * 0.28 - room / 2)
        }
        let edge: Alignment = switch spot.side {
        case .above: .bottom
        case .left: .bottomTrailing
        case .right: .bottomLeading
        }
        return Button { go(bot) } label: {
            Text(words)
                .font(.subheadline)
                .foregroundStyle(Color.ink)
                .multilineTextAlignment(.leading)
                .lineLimit(4)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .frost(UnevenRoundedRectangle(
                    topLeadingRadius: corner.big,
                    bottomLeadingRadius: spot.side == .right ? corner.small : corner.big,
                    bottomTrailingRadius: spot.side == .left ? corner.small : corner.big,
                    topTrailingRadius: corner.big
                ), white: 0.72)
        }
        .buttonStyle(Press())
        .accessibilityLabel("\(bot.name) säger: \(words)")
        .frame(width: width, height: room, alignment: edge)
        .position(center)
        .transition(.scale(scale: 0.8).combined(with: .opacity))
    }
}

/// Namnet under figuren i botens chatt. Trycket visar vad boten sköter.
struct BotHeader: View {
    let bot: BotProfile
    let keyboard: Bool
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            VStack(spacing: 1) {
                Text(bot.name).font(.system(size: keyboard ? 18 : 23, design: .serif))
                if !keyboard { Text("Se uppdrag").font(.footnote.weight(.medium)).opacity(0.85) }
            }
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.5), radius: 5, y: 1)
            .padding(.horizontal, 18)
            .frame(minHeight: keyboard ? 28 : 46)
            .contentShape(.rect)
        }
        .buttonStyle(Press())
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityLabel("\(bot.name), se uppdrag")
    }
}

/// Det som står i en bots chatt innan något har sagts.
struct BotEmptyHero: View {
    let bot: BotProfile

    var body: some View {
        VStack(spacing: 12) {
            Text(bot.line)
                .font(.system(size: 20, design: .serif))
                .lineLimit(5)
            Text("Säg vad \(bot.name) ska göra och när, så sköter den resten.")
                .font(.footnote)
                .opacity(0.8)
        }
        .foregroundStyle(.white)
        .multilineTextAlignment(.center)
        .shadow(color: .black.opacity(0.45), radius: 5, y: 1)
        .padding(.horizontal, 24)
        .frame(maxWidth: 340)
    }
}

/// Ark för att skapa eller ändra en bot. Figuren lever medan man väljer.
struct BotEditorSheet: View {
    let chat: ChatModel
    let existing: BotProfile?
    @State private var draft: BotDraft
    @State private var previewMood = BotExpression.happy
    @State private var taps = 0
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
                SheetBar(title: existing?.name ?? "Ny bot", ready: draft.valid, busy: busy, done: save)

                Button {
                    Haptics.tap()
                    taps += 1
                    let next = ((Self.previewCycle.firstIndex(of: previewMood) ?? 0) + 1) % Self.previewCycle.count
                    previewMood = Self.previewCycle[next]
                } label: {
                    BotFigureView(shape: draft.shape, expression: previewMood, size: 112, animated: true, hops: taps)
                        .frame(maxWidth: .infinity)
                        .frame(height: 172)
                        .background { SandPatch() }
                        .clipShape(.rect(cornerRadius: 22))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Figuren \(draft.shape.label)")
                .accessibilityHint("Visar ett annat uttryck")

                section("Form") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 12) {
                        ForEach(BotShape.allCases) { shape in
                            let picked = draft.shape == shape
                            Button {
                                Haptics.tap()
                                draft.shape = shape
                            } label: {
                                VStack(spacing: 5) {
                                    BotFigureView(shape: shape, expression: picked ? .happy : .idle, size: 58)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 86)
                                        .background { SandPatch() }
                                        .clipShape(.rect(cornerRadius: 16))
                                        .overlay { if picked { RoundedRectangle(cornerRadius: 16).stroke(Color.ink, lineWidth: 2.5) } }
                                    Text(shape.label)
                                        .font(.caption.weight(picked ? .semibold : .regular))
                                        .foregroundStyle(Color.ink.opacity(picked ? 1 : 0.75))
                                }
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(picked ? .isSelected : [])
                        }
                    }
                }

                section("Namn") {
                    TextField("Till exempel Loppan", text: $draft.name)
                        .padding(14)
                        .background(.white, in: .rect(cornerRadius: 14))
                }

                section("Vad den ska göra") {
                    TextField("Vad den håller koll på och hur den låter", text: $draft.persona, axis: .vertical)
                        .lineLimit(4...8)
                        .padding(14)
                        .background(.white, in: .rect(cornerRadius: 14))
                    if let note = draft.validationNote, !draft.name.isEmpty || !draft.persona.isEmpty {
                        Text(note).font(.caption).foregroundStyle(Color.ink.opacity(0.65))
                    }
                }

                section("Bakgrund i chatten") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 98), spacing: 8)], spacing: 8) {
                        ForEach(Backdrop.allCases, id: \.self) { place in
                            let picked = draft.backdrop == place
                            Button {
                                Haptics.tap()
                                draft.backdrop = place
                            } label: {
                                Text(place == .sky ? "Stranden" : place.name)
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

                if existing == nil {
                    section("Nivå") {
                        LevelRow(chosen: draft.level, choose: {
                            draft.level = $0
                            draft.scheduleLevel = $0
                        })
                        Text(draft.level.note).font(.caption).foregroundStyle(Color.ink.opacity(0.7))
                    }
                } else {
                    section("Nivå i chatten") {
                        LevelRow(chosen: draft.level, choose: { draft.level = $0 })
                        Text(draft.level.note).font(.caption).foregroundStyle(Color.ink.opacity(0.7))
                    }
                    section("Nivå på schema") {
                        LevelRow(chosen: draft.scheduleLevel, choose: { draft.scheduleLevel = $0 })
                        Text("Används när boten kör schemalagda uppgifter, oavsett vad du väljer i chatten.").font(.caption).foregroundStyle(Color.ink.opacity(0.7))
                    }
                }

                Text("Tider sköter du i chatten. Säg vad boten ska göra och när.")
                    .font(.caption)
                    .foregroundStyle(Color.ink.opacity(0.75))

                if let problem {
                    Text(problem)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }

                if let existing {
                    Button("Ta bort \(existing.name)", role: .destructive) {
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
        .alert("Ta bort \(existing?.name ?? "boten")?", isPresented: $removing) {
            Button("Avbryt", role: .cancel) {}
            Button("Ta bort", role: .destructive) {
                if let existing { chat.deleteBot(existing) }
                dismiss()
            }
        } message: {
            Text(existing.map { chat.farewell($0) } ?? "")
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

/// En bit av stranden bakom figurerna i arket, i samma ljus som ute.
struct SandPatch: View {
    var body: some View {
        let night = Double(Daylight.at(Daylight.hour()).night)
        func mix(_ day: (Double, Double, Double), _ dark: (Double, Double, Double)) -> Color {
            Color(red: day.0 + (dark.0 - day.0) * night, green: day.1 + (dark.1 - day.1) * night, blue: day.2 + (dark.2 - day.2) * night)
        }
        return LinearGradient(stops: [
            .init(color: mix((0.20, 0.62, 0.68), (0.07, 0.17, 0.30)), location: 0),
            .init(color: mix((0.62, 0.80, 0.76), (0.15, 0.24, 0.35)), location: 0.34),
            .init(color: mix((0.93, 0.79, 0.63), (0.27, 0.27, 0.37)), location: 0.42),
            .init(color: mix((0.88, 0.72, 0.55), (0.23, 0.23, 0.32)), location: 1),
        ], startPoint: .top, endPoint: .bottom)
    }
}

private struct BeachPost: View {
    let meeting: BeachMeeting
    let bots: [BotProfile]
    let size: CGSize
    let open: () -> Void
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        let sites = Beach.spots(bots.count, in: size)
        let pair = meeting.bots.compactMap { id in bots.firstIndex { $0.id == id } }
        if pair.count >= 2 {
            let from = sites[pair[0]], to = sites[pair[1]]
            let returning = meeting.meeting.current == "Sammanställer"
            TimelineView(.animation(minimumInterval: 1.0 / 20, paused: still)) { tick in
                let t = tick.date.timeIntervalSinceReferenceDate
                let part = still ? 0.5 : 0.5 + 0.16 * sin(t * 1.7)
                let f = returning ? 1 - part : part
                let x = from.x * (1-f) + to.x * f
                let y = (from.foot - from.half) * (1-f) + (to.foot - to.half) * f
                Button(action: open) {
                    Image(systemName: returning ? "envelope.fill" : "ellipsis.bubble.fill")
                        .font(.title3).foregroundStyle(.white).shadow(radius: 3)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .accessibilityLabel("Visa samarbetet")
                .position(x: x, y: y - 25)
            }
        }
    }
}

private struct BeachGathering: View {
    @Binding var party: Beach.Party
    let bots: [BotProfile]
    let start: () -> Void
    @Environment(\.accessibilityReduceMotion) private var still

    private var hint: String {
        guard let id = party.ids.first, let host = bots.first(where: { $0.id == id }) else {
            return "Välj två eller tre bottar"
        }
        if party.ids.count == 1 { return "\(host.name) leder. Välj en till." }
        return "\(host.name) leder samtalet"
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                if !party.choosing {
                    Button {
                        Haptics.tap()
                        party.begin()
                    } label: {
                        Label("Samla bottar", systemImage: "person.2")
                            .font(.subheadline.weight(.medium))
                            .frame(height: 44).padding(.horizontal, 16)
                            .frost(Capsule(), white: 0.32)
                    }
                } else {
                    Button { party = Beach.Party() } label: {
                        Image(systemName: "xmark").font(.subheadline.weight(.medium))
                            .frame(width: 42, height: 42).frost(Circle(), white: 0.38)
                    }.accessibilityLabel("Avbryt val")
                    if party.ready {
                        Button(action: start) {
                            Label("Prata tillsammans", systemImage: "bubble.left.and.bubble.right")
                                .font(.subheadline.weight(.medium))
                                .frame(height: 44).padding(.horizontal, 16)
                                .frost(Capsule(), white: 0.74)
                        }
                    } else {
                        Text(hint).font(.subheadline.weight(.medium))
                            .frame(height: 44).padding(.horizontal, 14)
                            .frost(Capsule(), white: 0.5)
                    }
                }
            }
            .foregroundStyle(Color.ink)
            .buttonStyle(Press())
            if party.ready {
                Text(hint).font(.footnote.weight(.medium)).foregroundStyle(.white).shadow(radius: 4)
            }
        }
        .lineLimit(1).minimumScaleFactor(0.75)
        .animation(still ? nil : .snappy(duration: 0.26), value: party)
    }
}
