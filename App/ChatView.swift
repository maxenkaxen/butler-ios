import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct ChatView: View {
    let chat: ChatModel
    let keyboard: Bool
    var keyboardLift: CGFloat = 0
    private let voice = Voice.shared
    @State private var party = Beach.Party()
    @State private var projectText: String?
    @State private var inviteSheet = false
    @State private var showingMeeting = false
    @State private var importTarget: ChatDraft?
    @State private var picking = false
    @State private var picked: [PhotosPickerItem] = []
    @State private var importing = false
    @State private var filming = false
    @State private var flock = Flock()
    @State private var width: CGFloat = 0
    @State private var place = ScrollPosition(edge: .bottom)
    /// Sant medan tangentbordet är på väg upp.
    @State private var rising = false
    /// Hur mycket av chatten som syns.
    @State private var window: CGFloat = 0
    /// Sant när chatten står vid det senaste, alltså när Max inte läser högre upp.
    @State private var newest = true
    /// Falskt tills chatten har laddats, så att gamla meddelanden står på plats direkt i stället för att glida in.
    @State private var arrived = false
    /// Var texten i skrivfältet står på skärmen. Därifrån lyfter meddelandet.
    @State private var field: CGRect = .zero
    @State private var composerHeight: CGFloat = 80
    @State private var fieldHeight: CGFloat = 80
    /// Hur mycket skärmen följer fingret vid ett sidbyte.
    @State private var screenDrag: CGFloat = 0
    @FocusState private var typing: Bool
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var still

    private static let glide = Animation.smooth(duration: 0.45)
    private var photos: [Photo] { chat.draft.photos }
    private var text: String { chat.draft.text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var ready: Bool { !text.isEmpty || !photos.isEmpty }
    private static let most = 4
    private var listening: Bool { voice.inCall || voice.state == .listening }
    private var online: Bool { phase != .background || chat.holding }

    private var conversationStage: some View {
        stage
            .onChange(of: listening, initial: true) {
                guard listening else { return }
                typing = false
                chat.menuOpen = false
            }
            .onChange(of: voice.inCall) { if !voice.inCall { chat.markVisibleChat() } }
            .onChange(of: voice.leftover) {
                guard let note = voice.leftover else { return }
                if let id = note.project { chat.code.dictate(note.words, to: id) }
                else { chat.draft.append(note.words) }
                voice.leftover = nil
            }
            .sensoryFeedback(.impact(weight: .light), trigger: chat.rows.last?.id)
            .onChange(of: chat.menuOpen) { if chat.menuOpen { typing = false } }
            .onChange(of: chat.botDirectory) {
                if !chat.botDirectory { party = Beach.Party(); chat.splash = nil }
            }
            .onChange(of: chat.screen) {
                Haptics.tap()
                if !chat.conversation {
                    chat.leaveCurrentThreadForAutoTitle()
                    typing = false
                    Speaker.shared.stop()
                } else { chat.markVisibleChat() }
            }
            .onChange(of: chat.showOngoing) {
                Haptics.tap()
                if chat.showOngoing { chat.leaveCurrentThreadForAutoTitle() }
            }
    }

    var body: some View {
        conversationStage
            .sheet(item: Binding<Passage?>(get: { chat.passage }, set: { chat.passage = $0 }), onDismiss: {
                // Vänta tills väljaren är stängd innan nästa ark får öppnas.
                guard let text = projectText else { return }
                projectText = nil
                if chat.demo || chat.server != nil { chat.code.newProject(with: text) }
            }) { passage in
                PassageSheet(chat: chat, passage: passage) { projectText = $0 }
            }
            .sheet(isPresented: $inviteSheet) {
                InviteSheet(chat: chat, draft: chat.draft, choice: chat.draft.invite)
            }
            .sheet(isPresented: $showingMeeting) {
                if let id = chat.open { MeetingSheet(chat: chat, id: id) }
            }
            .sheet(isPresented: Binding<Bool>(get: { chat.creatingBot }, set: { chat.creatingBot = $0 })) {
                BotEditorSheet(chat: chat, existing: nil)
            }
            .sheet(item: Binding<BotProfile?>(get: { chat.editingBot }, set: { chat.editingBot = $0 })) { bot in
                BotEditorSheet(chat: chat, existing: bot)
            }
            .sheet(item: Binding<BotProfile?>(get: { chat.dutiesOf }, set: { chat.dutiesOf = $0 })) { bot in
                BotDutiesSheet(chat: chat, bot: bot)
            }
            .sheet(isPresented: Binding<Bool>(get: { chat.showOngoing }, set: { chat.showOngoing = $0 }), onDismiss: { chat.markVisibleChat() }) {
                ongoingSheet
            }
            .onChange(of: chat.visit) {
                chat.windPull = 0
                Speaker.shared.stop()
                arrived = false
                place = ScrollPosition(edge: .bottom)
                newest = true
                typing = chat.botThread && !chat.draft.invite.bots.isEmpty && !chat.demo
            }
            .onChange(of: phase, initial: true) {
                if phase == .inactive, voice.inCall, voice.state != .connecting { voice.pauseCall() }
                if phase == .background {
                    voice.leave()
                    Speaker.shared.stop()
                }
                chat.became(phase)
            }
            .task(id: online) { if online { await chat.follow() } }
            .task(id: phase) { if phase == .active { await chat.stayPresent() } }
            .task {
                if ProcessInfo.processInfo.arguments.contains("-rost") { await chat.playVoiceDemo() } else { await chat.playDemo() }
            }
    }

    private var stage: some View {
        ZStack {
            if chat.conversation {
                messages
                    .id(chat.visit)
                    .animation(.smooth(duration: 0.25), value: chat.visit)
                    .overlay {
                        // Utan meddelanden finns ingen rad att trycka på. Håll ytan
                        // bakom nivåvalet och skrivfältet, även när Orkan täcker hälsningen.
                        if keyboard && chat.rows.isEmpty && !chat.working {
                            Color.clear
                                .contentShape(Rectangle())
                                .onTapGesture { closeKeyboard() }
                                .accessibilityHidden(true)
                        }
                    }
                    .safeAreaBar(edge: .bottom, spacing: 0) {
                        composer
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { composerHeight = $0 }
                    }
                    .offset(x: screenDrag)
                    .transition(still ? AnyTransition.opacity : .move(edge: chat.botThread ? .trailing : .leading).combined(with: .opacity))
            } else if chat.botDirectory {
                BotsView(chat: chat, party: $party)
                    .offset(x: screenDrag)
                    .transition(still ? AnyTransition.opacity : .move(edge: .trailing).combined(with: .opacity))
            } else {
                CodeView(chat: chat, workspace: chat.code, keyboard: keyboard, keyboardLift: keyboardLift)
                    .offset(x: screenDrag)
                    .transition(still ? AnyTransition.opacity : .move(edge: chat.previousScreen == .bots ? .leading : .trailing).combined(with: .opacity))
            }
        }
        .clipped()
        // Himlen och sanden på stranden är tomma ytor. Utan det här börjar svepet bara på ett moln eller på vattnet.
        .contentShape(.rect)
        .animation(still ? nil : .snappy(duration: 0.32), value: chat.screen)
        .gesture(ScreenPan(screen: chat.screen, enabled: !chat.menuOpen && Voice.shared.state == .off, reserved: chat.windZone) { moved in
            guard !still else { return }
            switch chat.screen {
            case .chat: screenDrag = min(0, moved) * 0.35
            case .code: screenDrag = moved * 0.35
            case .bots: screenDrag = max(0, moved) * 0.35
            }
        } ended: { moved, speed in
            let next = ScreenPan.target(from: chat.screen, moved: moved, speed: speed)
            withAnimation(still ? nil : .snappy(duration: 0.32)) {
                if next != chat.screen {
                    if chat.screen == .bots, chat.botThread { chat.backToBots() }
                    else { chat.select(next) }
                }
                screenDrag = 0
            }
        })
        .overlay { if chat.screen == .bots { clouds } }
        .overlay(alignment: .top) {
            if let bot = chat.activeBot, chat.botThread {
                BotHeader(bot: bot, keyboard: keyboard) { chat.dutiesOf = bot }
                    .padding(.top, Beach.Header.of(keyboard: keyboard).foot + 6)
                    .offset(x: screenDrag)
                    .transition(.opacity)
                    .animation(still ? nil : .smooth(duration: 0.3), value: keyboard)
            }
        }
        .overlay(alignment: .top) { TopBar(chat: chat).padding(.top, 2) }
        .onChange(of: keyboard) { if !keyboard { chat.windPull = 0 } }
        // Fältet räknar från skärmens kant i stället för från hemstrecket, och från tangentbordet när det är uppe.
        .ignoresSafeArea(.container, edges: .bottom)
        .opacity(listening ? 0 : 1)
        .allowsHitTesting(!listening)
        .accessibilityHidden(listening)
        .animation(.smooth(duration: 0.35), value: listening)
        .overlay {
            if voice.state != .off { VoiceView(chat: chat, voice: voice, next: CGPoint(x: 18 + Flock.ring, y: field.minY - 58)) }
        }
    }

    /// Samma moln på stranden och överst i botens chatt, så att de kan glida emellan.
    private var clouds: some View {
        GeometryReader { area in
            let top = area.safeAreaInsets.top
            let size = CGSize(width: area.size.width, height: area.size.height + top + area.safeAreaInsets.bottom)
            FigureStage(figures: Beach.figures(
                chat.companions, talking: chat.botThread ? chat.open : nil, expression: { chat.expression(of: $0) }, keyboard: keyboard, size: size, top: top, meetings: chat.beachMeetings,
                party: party, splash: chat.splash, activities: chat.beachActivities))
                .frame(width: size.width, height: size.height)
                .offset(x: screenDrag, y: -top)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .transition(still ? AnyTransition.opacity : .move(edge: .trailing).combined(with: .opacity))
    }

    private var ongoingSheet: some View {
        OngoingView(chat: chat)
            .overlay(alignment: .top) {
                HStack {
                    Text("Pågår").font(.system(size: 26, design: .serif))
                    Spacer()
                    Button("Stäng") { chat.showOngoing = false }.buttonStyle(CardButton())
                }
                .padding(.horizontal, 22)
                .padding(.top, 12)
            }
            .presentationBackground(.thinMaterial)
            .presentationDragIndicator(.visible)
    }

    private func earlierMessages(_ reader: ScrollViewProxy) -> some View {
        Button {
            Task {
                if let anchor = await chat.loadEarlier() {
                    reader.scrollTo(anchor, anchor: .top)
                }
            }
        } label: {
            Group {
                if chat.loadingEarlier { ProgressView().tint(.white) }
                else { Text("Tidigare meddelanden").font(.footnote.weight(.medium)) }
            }
            .foregroundStyle(.white.opacity(0.82))
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(chat.loadingEarlier)
        .accessibilityLabel("Läs tidigare meddelanden")
    }

    /// Efter att ett ark har stängts kan iOS ha återställt skrivfältet
    /// innan SwiftUI fått tillbaka sitt fokus. Släpp även den aktiva redigeraren.
    private func closeKeyboard() {
        typing = false
        if keyboard {
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),
                                            to: nil, from: nil, for: nil)
        }
    }

    private var messages: some View {
        ScrollViewReader { reader in ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if chat.hasEarlier { earlierMessages(reader) }
                ForEach(chat.rows) { row in
                    Group { if row.mine {
                        MineRow(row: row, server: chat.server, from: row.id == chat.flying && !still ? Takeoff(rect: chat.spoken ?? field, spoken: chat.spoken != nil) : nil,
                                retry: { chat.retry(row) }, react: { chat.react($0, to: row) })
                    } else {
                        AnswerRow(row: row, chat: chat, server: chat.server, landing: row.id == chat.landing, flock: flock, width: width,
                                  landed: { chat.landed(row.id) }, react: { chat.react($0, to: row) },
                                  measured: { height in
                                      // Ett svar som är längre än skärmen läses uppifrån, inte från slutet.
                                      if newest, window > 0, height > window - composerHeight - 150 {
                                          withAnimation(still ? nil : Self.glide) { reader.scrollTo(row.id, anchor: .top) }
                                      }
                                  })
                    } }
                }
                if let last = chat.rows.last, !last.mine, !chat.working, !last.isOpener {
                    AnswerActions(chat: chat, row: last, busy: chat.busy) { chat.send("Gör om svaret") }
                        .padding(.top, -12)
                        .opacity(still || chat.landing == nil ? 1 : 0)
                        .animation(still ? nil : .smooth(duration: 0.3), value: chat.landing == nil)
                        .transition(.opacity)
                }
                if let last = chat.rows.last, !last.mine, !chat.working, chat.landing == nil, let replies = last.message.replies, !replies.isEmpty {
                    QuickReplies(replies: replies) { chat.send($0) }
                        .transition(.opacity)
                }
                if chat.working { workRow }
                Color.clear.frame(height: 1).id("chat-bottom")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .padding(.horizontal, 18)
            .padding(.top, 14)
            .padding(.bottom, 8)
            .animation(!still && chat.rows.count > 1 && arrived ? Self.glide : nil, value: chat.rows.last?.id)
            .animation(Self.glide, value: chat.working)
        }
        // Raderna kan nu passera bakom glaset. Den sista stannar ovanför skrivfältet.
        .defaultScrollAnchor(.bottom)
        .scrollPosition($place)
        // Ankaret följer bara med om listan redan står längst ner, och det gör den inte efter ett drag.
        // Den som trycker i fältet vill svara på det senaste, så då ska det alltid synas.
        // Bara när det öppnas: den som sedan läser högre upp ska inte ryckas ner av att fältet får en rad till.
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { before, height in
            window = height
            if abs(height - before) > 1, rising || newest {
                toBottom(reader, animated: !rising)
            }
        }
        .onChange(of: typing) {
            rising = typing
            if typing { toBottom(reader, animated: true) }
        }
        // Följer med både när tangentbordet åker upp och när det åker ner igen.
        .onChange(of: keyboard) {
            if keyboard && typing {
                toBottom(reader, animated: true)
            } else if !keyboard && newest {
                toBottom(reader, animated: true)
            }
        }
        .task(id: rising) {
            guard rising else { return }
            try? await Task.sleep(for: .seconds(0.8))
            if !Task.isCancelled { rising = false }
        }
        .scrollDismissesKeyboard(.interactively)
        // Högst upp blir chatten suddig och tonas bort innan den når klockan och batteriet.
        .safeAreaBar(edge: .top, spacing: 0) { Color.clear.frame(height: chat.botThread ? Beach.Header.of(keyboard: keyboard).height : 56) }
        .scrollBounceBehavior(.basedOnSize)
        .simultaneousGesture(TapGesture().onEnded { closeKeyboard() })
        .modifier(ChatEdges(newest: $newest, composerHeight: chat.rows.isEmpty ? 0 : composerHeight,
                            fieldHeight: fieldHeight, keyboard: keyboard, top: chat.botThread ? 62 + Beach.Header.of(keyboard: keyboard).height : 118, soft: chat.botThread ? 12 : 42))
        .onChange(of: chat.rows.last?.id) { before, _ in
            // Den som läser högre upp ska inte ryckas ner av ett svar, bara av att själv skicka något.
            if before != nil, chat.rows.last?.mine == true { toNewest(reader) }
            arrived = !chat.rows.isEmpty
        }
        .overlay {
            if chat.open == nil, !chat.botThread, chat.rows.isEmpty, !chat.draft.invite.cavalry {
                ChatGreeting(covered: composerHeight, pull: chat.windPull)
                    .transition(.opacity)
            }
        }
        .animation(still ? nil : .smooth(duration: 0.26), value: chat.draft.invite.cavalry)
        .overlay {
            ZStack {
                if let bot = chat.activeBot, chat.rows.isEmpty, !chat.working {
                    BotEmptyHero(bot: bot)
                        .padding(.bottom, composerHeight)
                        .padding(.top, Beach.Header.of(keyboard: keyboard).height)
                        .transition(.opacity)
                }
            }
            .animation(.smooth(duration: 0.3), value: chat.rows.isEmpty)
        }
        }
    }

    private func toBottom(_ reader: ScrollViewProxy, animated: Bool) {
        newest = true
        if animated && !still {
            withAnimation(.spring(duration: 0.32, bounce: 0)) {
                place.scrollTo(edge: .bottom)
            }
        } else {
            place.scrollTo(edge: .bottom)
        }
    }

    private func toNewest(_ reader: ScrollViewProxy) {
        newest = true
        withAnimation(still ? nil : Self.glide) {
            place.scrollTo(edge: .bottom)
        }
    }

    private var workRow: some View {
        Group {
            if let meeting = chat.meeting {
                Button { showingMeeting = true } label: {
                    HStack(spacing: 10) {
                        CouncilStars(count: meeting.members.count, handoff: meeting.current == "Sammanställer")
                            .frame(width: 76, height: 40)
                        Text(meeting.current).font(.system(.subheadline, design: .serif))
                    }.foregroundStyle(.white).contentShape(Rectangle())
                }.buttonStyle(Press()).accessibilityHint("Visa deltagarna eller stoppa samarbetet")
            } else {
                WorkLine(flock: flock, width: width, text: chat.doing)
            }
        }
            // Bubblan ovanför hinner glida undan innan flocken syns.
            .transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.3).delay(0.3)), removal: .identity))
    }

    @ViewBuilder private func moreActions(_ draft: ChatDraft) -> some View {
        if draft.invite.active {
            Button("Ändra samarbete", systemImage: "sparkles") {
                inviteSheet = true
            }.disabled(!photos.isEmpty || draft.importing)
        }
        if chat.level == nil && !draft.invite.cavalry {
            Button("Orkan", systemImage: "hurricane") {
                Haptics.orkanBurst()
                draft.invite.setOrkan(true)
            }.disabled(!photos.isEmpty || draft.importing)
        }
        if !draft.invite.active, chat.companions.contains(where: { $0.id != chat.open }) {
            Button("Bjud in bottar", systemImage: "person.2") { inviteSheet = true }
                .disabled(!photos.isEmpty || draft.importing)
        }
        if let bot = chat.activeBot {
            Button("Se uppdrag", systemImage: "list.bullet") { chat.dutiesOf = bot }
            Button("Ändra \(bot.name)", systemImage: "slider.horizontal.3") { chat.editingBot = bot }
            Button("Starta röstsamtal", systemImage: "phone.fill") { voice.startCall() }
        } else {
            Button("Starta röstsamtal", systemImage: "phone.fill") { voice.startCall() }
            Menu("Byt utsikt", systemImage: "mountain.2") { SceneryOptions(chat: chat) }
            Group {
                if CameraPicker.exists { Button("Kamera", systemImage: "camera") { importTarget = draft; filming = true } }
                Button("Bilder", systemImage: "photo.on.rectangle") { importTarget = draft; picking = true }
                Button("Filer", systemImage: "folder") { importTarget = draft; importing = true }
            }
            .disabled(photos.count >= Self.most || draft.importing || draft.invite.active)
        }
    }

    private var composer: some View {
        @Bindable var draft = chat.draft
        let excess = text.utf16.count - 8000
        let canOrkan = photos.isEmpty && !draft.importing
        return VStack(spacing: 8) {
            Group {
                if excess > 0 {
                    Text("Korta meddelandet med \(excess) tecken.").font(.footnote).foregroundStyle(.white)
                } else if let problem = voice.problem ?? chat.problem {
                    Text(problem).font(.footnote).foregroundStyle(.white)
                }
                CollaborationChoice(chat: chat, draft: draft, hideOrkan: keyboard && chat.level != nil && canOrkan) { inviteSheet = true }
                if draft.importing { ProgressView("Förbereder bilder").font(.footnote).tint(.white).foregroundStyle(.white) }
                if !photos.isEmpty { WaitingPhotos(photos: photos) { photo in draft.photos.removeAll { $0.id == photo.id } } }
                if keyboard, let level = chat.level {
                    LevelRow(
                        chosen: level,
                        choose: { chat.choose($0) },
                        orkan: draft.invite.cavalry,
                        allowOrkan: canOrkan,
                        detail: draft.invite.teamName,
                        zone: chat.windZone,
                        onOrkan: { draft.invite.setOrkan($0) },
                        onEditOrkan: { inviteSheet = true },
                        onPull: { chat.windPull = Double($0) }
                    )
                    .transition(.opacity)
                }
            }
            .padding(.horizontal, keyboard ? 8 : 34)
            .animation(still ? nil : .spring(duration: 0.32, bounce: 0), value: keyboard)
            Composer(draft: $draft.text, focus: $typing, prompt: chat.activeBot.map { "Skriv till \($0.name)" } ?? "Fråga vad som helst", identifier: "skriv",
                     addLabel: chat.activeBot == nil ? "Lägg till bild" : "Fler val", sendLabel: "Skicka", ready: ready || draft.importing, busy: chat.busy || draft.importing || excess > 0,
                     project: nil, destination: draft, measure: { field = $0 }, send: send) {
                moreActions(draft)
            }
            .modifier(ComposerInsets(keyboard: keyboard, lift: keyboardLift))
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { fieldHeight = $0 }
        }
        .animation(.smooth(duration: 0.25), value: photos)
        .animation(still ? nil : .smooth(duration: 0.25), value: keyboard)
        .photosPicker(isPresented: $picking, selection: $picked, maxSelectionCount: max(1, Self.most - photos.count), matching: .images)
        .onChange(of: picked) {
            guard !picked.isEmpty else { return }
            let items = picked
            picked = []
            prepare(items) { try? await $0.loadTransferable(type: Data.self) }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.image], allowsMultipleSelection: true) { result in
            let files = (try? result.get()) ?? []
            prepare(files) { file in
                await Task.detached(priority: .userInitiated) {
                    let allowed = file.startAccessingSecurityScopedResource()
                    defer { if allowed { file.stopAccessingSecurityScopedResource() } }
                    return try? Data(contentsOf: file)
                }.value
            }
        }
        .fullScreenCover(isPresented: $filming) { CameraPicker { data in prepare([data]) { $0 } }.ignoresSafeArea() }
    }

    private func prepare<Item>(_ items: [Item], read: @escaping (Item) async -> Data?) {
        guard let target = importTarget, target === chat.draft, !items.isEmpty else { return }
        importTarget = nil
        target.importing = true
        let remaining = max(0, Self.most - target.photos.count)
        if items.count > remaining { chat.problem = "Högst fyra bilder per meddelande." }
        Task {
            defer { target.importing = false }
            for item in items.prefix(remaining) {
                guard let data = await read(item), let photo = await Photo.prepare(data) else {
                    if chat.draft === target { chat.problem = "Bilden gick inte att läsa." }
                    continue
                }
                target.photos.append(photo)
            }
        }
    }

    private func send() {
        guard !chat.busy, !chat.draft.importing, ready, text.utf16.count <= 8000 else { return }
        chat.send(text, photos: photos, invite: chat.draft.invite)
        chat.draft.text = ""
        chat.draft.photos = []
    }
}

/// Platsen som ett meddelande lyfter från: skrivfältet eller de stora orden i röstläget.
struct Takeoff: Equatable {
    let rect: CGRect
    let spoken: Bool
}

/// Max meddelande. Texten lyfter ur skrivfältet och blir en bubbla på vägen till sin plats.
struct MineRow: View {
    let row: ChatRow
    let server: Server?
    let retry: () -> Void
    let react: (String) -> Void
    @State private var origin: Takeoff?
    @State private var flight: CGFloat // 1 = i skrivfältet, 0 = på plats
    private static let small = UIFont.preferredFont(forTextStyle: .subheadline).pointSize / UIFont.preferredFont(forTextStyle: .body).pointSize

    init(row: ChatRow, server: Server?, from: Takeoff?, retry: @escaping () -> Void, react: @escaping (String) -> Void) {
        self.row = row
        self.server = server
        self.retry = retry
        self.react = react
        _origin = State(initialValue: from)
        _flight = State(initialValue: from == nil ? 0 : 1)
    }

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            if !row.photos.isEmpty { PhotoPile(photos: row.photos, server: server, mine: true) }
            if !row.message.text.isEmpty {
                PromptText(text: row.message.text, spoken: origin?.spoken == true, flight: flight)
                    .modifier(Reactable(row: row, react: react))
                    .overlay(alignment: .bottomLeading) { ReactionBadge(reaction: row.message.reaction).offset(x: -12, y: 12) }
                    .padding(.bottom, row.message.reaction == nil ? 0 : 10)
                    .visualEffect { [flight, origin, small = Self.small] content, proxy in
                        let home = proxy.frame(in: .global)
                        let start = origin?.rect ?? home
                        // Orden i röstläget är större än i bubblan och krymper på vägen. I skrivfältet är de lite mindre.
                        let full = origin?.spoken == true ? start.width / max(1, home.width - 32) : small
                        let scale = 1 + (full - 1) * flight
                        return content
                            .scaleEffect(scale, anchor: .topLeading)
                            .offset(
                                x: origin == nil ? 0 : (start.minX - 16 * full - home.minX) * flight,
                                y: origin == nil ? 0 : (start.minY - 11 * full - home.minY) * flight)
                    }
            }
            if row.message.source == "klocka" {
                WatchSourceBadge()
                    .padding(.trailing, 6)
            }
            if row.delivery == .failed {
                Button("Skickades inte. Försök igen", action: retry)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.white)
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.leading, row.photos.isEmpty ? 48 : 0)
        .zIndex(1)
        .transition(.identity)
        .animation(.spring(duration: 0.35, bounce: 0.35), value: row.message.reaction)
        .onAppear {
            guard flight > 0 else { return }
            withAnimation(.spring(duration: 0.55, bounce: 0.18)) { flight = 0 }
        }
    }
}

/// Butlerns svar, utan bubbla. Stararna flyger längs raderna och lämnar orden efter sig.
struct AnswerRow: View {
    let row: ChatRow
    let chat: ChatModel
    let server: Server?
    let landing: Bool
    let flock: Flock
    let width: CGFloat
    let landed: () -> Void
    let react: (String) -> Void
    let measured: (CGFloat) -> Void
    @State private var folded = false
    @GestureState(resetTransaction: Transaction(animation: .snappy(duration: 0.22))) private var pinch: CGFloat = 1
    @State private var pen = 0.0
    @State private var height: CGFloat = 0
    @State private var fullHeight: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var still

    private var lines: Double { max(1, (Double((height + AnswerText.spacing) / AnswerText.lineHeight)).rounded()) }
    private var speed: Double { lines / Flock.writing(lines: lines) }
    private var parts: RichText.Parts { RichText.parts(row.message.text) }
    private var canFold: Bool { folded || (!landing && lines > 12) }
    private var pinchScale: CGFloat {
        guard !still, canFold else { return 1 }
        return folded ? min(1.05, max(1, 1 + (pinch - 1) * 0.2)) : max(0.90, min(1, 1 + (pinch - 1) * 0.4))
    }

    private func fold(_ value: Bool) {
        guard canFold, value != folded else { return }
        Haptics.tap()
        withAnimation(still ? nil : .smooth(duration: 0.32)) { folded = value }
    }

    private var animating: Bool { landing && !still && !parts.hasCode && !row.message.text.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Group {
                if animating {
                    AnswerText(text: row.message.text).textRenderer(Written(pen: pen, width: width, speed: speed))
                } else {
                    AnswerText(text: parts.chatText).lineLimit(folded ? 3 : nil)
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
            .modifier(Reactable(row: row, react: react, takeAlong: row.isOpener ? nil : {
                let ticket = AnswerTicket(row: row.id, visit: chat.visit)
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(260))
                    chat.takeAlong(ticket, to: .bots)
                }
            }))
            .scaleEffect(pinchScale, anchor: .top)
            .simultaneousGesture(
                MagnifyGesture()
                    .updating($pinch) { value, state, _ in
                        if canFold && !still { state = value.magnification }
                    }
                    .onEnded { value in
                        if value.magnification < 0.84 { fold(true) }
                        if value.magnification > 1.16 { fold(false) }
                    }
            )
            if canFold {
                Button { fold(!folded) } label: {
                    Label(folded ? "Visa hela svaret" : "Fäll ihop", systemImage: folded ? "chevron.down" : "chevron.up")
                        .font(.footnote.weight(.medium)).foregroundStyle(.white.opacity(0.9))
                        .frame(minHeight: 36).contentShape(.rect)
                }.buttonStyle(Press())
            }
            ReactionBadge(reaction: row.message.reaction)
            if row.message.source == "klocka" {
                WatchSourceBadge()
                    .opacity(animating ? 0 : 1)
                    .animation(still ? nil : .smooth(duration: 0.4), value: animating)
            }
            if !folded, !parts.links.isEmpty {
                LinkChips(items: parts.links)
                    .padding(.top, 4)
                    .opacity(animating ? 0 : 1)
                    .allowsHitTesting(!animating)
                    .animation(still ? nil : .smooth(duration: 0.4), value: animating)
            }
            if !row.photos.isEmpty {
                PhotoPile(photos: row.photos, server: server)
                    .opacity(animating ? 0 : 1)
                    .allowsHitTesting(!animating)
                    .animation(still ? nil : .smooth(duration: 0.4), value: animating)
            }
            ForEach(row.message.cards ?? []) { card in
                CardView(card: card, chat: chat)
                    .padding(.top, 8)
                    .opacity(animating ? 0 : 1)
                    .allowsHitTesting(!animating)
                    .animation(still ? nil : .smooth(duration: 0.4), value: animating)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { fullHeight = $0 }
        .overlay(alignment: .topLeading) {
            if animating { FlockView(flock: flock, width: width, height: height) }
        }
        .transition(.identity)
        .animation(.spring(duration: 0.35, bounce: 0.35), value: row.message.reaction)
        .task(id: landing) {
            guard landing else { return }
            defer { landed() }
            // Mät även svar som saknar animation, inklusive bilder, kod och länkar.
            for _ in 0..<20 where fullHeight == 0 || (animating && height == 0) {
                do { try await Task.sleep(for: .milliseconds(10)) } catch { return }
            }
            guard !Task.isCancelled else { return }
            measured(max(height, fullHeight))
            guard animating else { return }
            flock.land(on: row.message.text, lines: lines, width: width)
            let time = Flock.writing(lines: lines)
            withAnimation(.linear(duration: time + Flock.settle)) { pen = lines + speed * Flock.settle }
            try? await Task.sleep(for: .seconds(time + 0.3 + Flock.outro))
        }
    }
}

private struct WatchSourceBadge: View {
    var body: some View {
        Image(systemName: "applewatch")
            .font(.caption2)
            .foregroundStyle(.white.opacity(0.75))
            .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
            .accessibilityLabel("Från klockan")
    }
}

/// Chatt, Kod och Bottar ligger i samma ordning som de tre ikonerna.
struct ScreenPan: UIGestureRecognizerRepresentable {
    let screen: ChatModel.Screen
    let enabled: Bool
    let reserved: WindZone
    let changed: (CGFloat) -> Void
    let ended: (CGFloat, CGFloat) -> Void

    static func target(from screen: ChatModel.Screen, moved: CGFloat, speed: CGFloat) -> ChatModel.Screen {
        let step: Int
        if abs(moved) > 55 { step = moved < 0 ? 1 : -1 }
        else if abs(speed) > 350 { step = speed < 0 ? 1 : -1 }
        else { return screen }
        return ChatModel.Screen(rawValue: screen.rawValue + step) ?? screen
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var screen: ChatModel.Screen = .chat
        var enabled = true
        var reserved: WindZone?

        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            let start = touch.location(in: recognizer.view?.window)
            return reserved?.contains(start) != true
        }

        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard enabled, let pan = recognizer as? UIPanGestureRecognizer else { return false }
            let speed = pan.velocity(in: pan.view)
            guard abs(speed.x) > abs(speed.y) * 1.2 else { return false }
            switch screen {
            case .chat: return speed.x < 0
            case .code: return true
            case .bots: return speed.x > 0
            }
        }

        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            guard other is UIPanGestureRecognizer else { return false }
            // Låt vågräta listor (kodrutor och länkar) rulla i sidled utan att svepet tar över.
            if let scroll = other.view as? UIScrollView, scroll.contentSize.width > scroll.bounds.width + 1 { return false }
            return true
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        context.coordinator.screen = screen
        context.coordinator.enabled = enabled
        context.coordinator.reserved = reserved
        return pan
    }

    func updateUIGestureRecognizer(_ recognizer: UIPanGestureRecognizer, context: Context) {
        context.coordinator.screen = screen
        context.coordinator.enabled = enabled
        context.coordinator.reserved = reserved
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let moved = recognizer.translation(in: recognizer.view).x
        switch recognizer.state {
        case .changed: changed(moved)
        case .ended: ended(moved, recognizer.velocity(in: recognizer.view).x)
        case .cancelled, .failed: ended(0, 0)
        default: break
        }
    }
}
