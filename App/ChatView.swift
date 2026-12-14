import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct ChatView: View {
    let chat: ChatModel
    let keyboard: Bool
    var keyboardLift: CGFloat = 0
    private let voice = Voice.shared
    @State private var draft = ""
    /// Bilderna som ska med i nästa meddelande.
    @State private var photos: [Photo] = []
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
    /// Hur mycket skärmen följer fingret när Max sveper mellan Chatt och Kod.
    @State private var screenDrag: CGFloat = 0
    @FocusState private var typing: Bool
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var still

    private static let glide = Animation.smooth(duration: 0.45)
    private var text: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var ready: Bool { !text.isEmpty || !photos.isEmpty }
    private static let most = 4
    private var listening: Bool { voice.inCall || voice.state == .listening }
    private var online: Bool { phase != .background || chat.holding }

    var body: some View {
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
                else { draft = draft.isEmpty ? note.words : draft + " " + note.words }
                voice.leftover = nil
            }
            .sensoryFeedback(.impact(weight: .light), trigger: chat.rows.last?.id)
            .onChange(of: chat.menuOpen) { if chat.menuOpen { typing = false } }
            .onChange(of: chat.screen) {
                Haptics.tap()
                if chat.screen == .code {
                    chat.leaveCurrentThreadForAutoTitle()
                    typing = false
                    Speaker.shared.stop()
                } else { chat.markVisibleChat() }
            }
            .onChange(of: chat.showOngoing) {
                Haptics.tap()
                if chat.showOngoing { chat.leaveCurrentThreadForAutoTitle() }
            }
            .sheet(item: Binding<BotProfile?>(get: { chat.editingBot }, set: { chat.editingBot = $0 })) { bot in
                BotEditorSheet(chat: chat, existing: bot)
            }
            .sheet(isPresented: Binding<Bool>(get: { chat.showOngoing }, set: { chat.showOngoing = $0 }), onDismiss: { chat.markVisibleChat() }) {
                ongoingSheet
            }
            .onChange(of: chat.visit) {
                draft = ""
                photos = []
                Speaker.shared.stop()
                arrived = false
                place = ScrollPosition(edge: .bottom)
                newest = true
                typing = chat.open == nil && !chat.demo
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
            if chat.screen == .chat {
                messages
                    .id(chat.visit)
                    .animation(.smooth(duration: 0.25), value: chat.visit)
                    .safeAreaBar(edge: .bottom, spacing: 0) {
                        composer
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { composerHeight = $0 }
                    }
                    .offset(x: screenDrag)
                    .transition(.move(edge: .leading).combined(with: .opacity))
            } else {
                CodeView(chat: chat, workspace: chat.code, keyboard: keyboard, keyboardLift: keyboardLift)
                    .offset(x: screenDrag)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .clipped()
        .animation(still ? nil : .snappy(duration: 0.32), value: chat.screen)
        .gesture(ScreenPan(screen: chat.screen, enabled: !chat.menuOpen && Voice.shared.state == .off) { moved in
            let clamped = chat.screen == .chat ? min(0, moved) : max(0, moved)
            screenDrag = clamped * 0.35
        } ended: { moved, speed in
            let next = ScreenPan.target(from: chat.screen, moved: moved, speed: speed)
            withAnimation(.snappy(duration: 0.32)) {
                chat.screen = next
                screenDrag = 0
            }
        })
        .overlay(alignment: .top) { TopBar(chat: chat).padding(.top, 2) }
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

    private var messages: some View {
        ScrollViewReader { reader in ScrollView {
            VStack(alignment: .leading, spacing: 18) {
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
                    AnswerActions(row: last, busy: chat.busy) { chat.send("Gör om svaret") }
                        .padding(.top, -12)
                        .opacity(still || chat.landing == nil ? 1 : 0)
                        .animation(still ? nil : .smooth(duration: 0.3), value: chat.landing == nil)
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
            .animation(chat.rows.count > 1 && arrived ? Self.glide : nil, value: chat.rows.map(\.id))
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
        .safeAreaBar(edge: .top, spacing: 0) { Color.clear.frame(height: 56) }
        .scrollBounceBehavior(.basedOnSize)
        .simultaneousGesture(TapGesture().onEnded { typing = false })
        .modifier(ChatEdges(newest: $newest, composerHeight: chat.rows.isEmpty ? 0 : composerHeight,
                            fieldHeight: fieldHeight, keyboard: keyboard, jump: { toNewest(reader) }))
        .onChange(of: chat.rows.map(\.id)) { before, _ in
            // Den som läser högre upp ska inte ryckas ner av ett svar, bara av att själv skicka något.
            if !before.isEmpty, chat.rows.last?.mine == true { toNewest(reader) }
            arrived = !chat.rows.isEmpty
        }
        .overlay {
            ZStack {
                if chat.open == nil, chat.rows.isEmpty {
                    BrainPicker(chat: chat).padding(.bottom, composerHeight).padding(.top, 56).transition(.opacity)
                } else if let bot = chat.activeBot, chat.rows.isEmpty, !chat.working {
                    BotEmptyHero(bot: bot, expression: chat.activeBotExpression) {
                        chat.editingBot = bot
                    }
                    .padding(.bottom, composerHeight)
                    .padding(.top, 56)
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
        WorkLine(flock: flock, width: width, text: chat.doing)
            // Bubblan ovanför hinner glida undan innan flocken syns.
            .transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.3).delay(0.3)), removal: .identity))
    }

    private var composer: some View {
        VStack(spacing: 8) {
            Group {
                if let problem = voice.problem ?? chat.problem { Text(problem).font(.footnote).foregroundStyle(.white) }
                if chat.open == nil, chat.rows.isEmpty, !ready, chat.brain == .auto { Suggestions { chat.send($0) }.transition(.opacity) }
                if !photos.isEmpty { WaitingPhotos(photos: photos) { photo in photos.removeAll { $0.id == photo.id } } }
            }
            .padding(.horizontal, keyboard ? 8 : 34)
            .animation(still ? nil : .spring(duration: 0.32, bounce: 0), value: keyboard)
            Composer(draft: $draft, focus: $typing, prompt: chat.activeBot.map { "Skriv till \($0.name)" } ?? "Fråga vad som helst", identifier: "skriv",
                     addLabel: chat.activeBot == nil ? "Lägg till bild" : "Fler val", sendLabel: "Skicka", ready: ready, busy: chat.busy,
                     project: nil, measure: { field = $0 }, send: send) {
                if let bot = chat.activeBot {
                    Button("Ändra \(bot.name)", systemImage: "slider.horizontal.3") { chat.editingBot = bot }
                    Button("Starta röstsamtal", systemImage: "phone.fill") { voice.startCall() }
                } else {
                    Button("Starta röstsamtal", systemImage: "phone.fill") { voice.startCall() }
                    Group {
                        if CameraPicker.exists { Button("Kamera", systemImage: "camera") { filming = true } }
                        Button("Bilder", systemImage: "photo.on.rectangle") { picking = true }
                        Button("Filer", systemImage: "folder") { importing = true }
                    }
                    .disabled(photos.count >= Self.most)
                }
            }
            .modifier(ComposerInsets(keyboard: keyboard, lift: keyboardLift))
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { fieldHeight = $0 }
        }
        .animation(.smooth(duration: 0.25), value: photos)
        .animation(.smooth(duration: 0.25), value: chat.brain)
        .photosPicker(isPresented: $picking, selection: $picked, maxSelectionCount: max(1, Self.most - photos.count), matching: .images)
        .onChange(of: picked) {
            guard !picked.isEmpty else { return }
            let items = picked
            picked = []
            Task { for item in items { await add(try? await item.loadTransferable(type: Data.self)) } }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.image], allowsMultipleSelection: true) { result in
            let files = (try? result.get()) ?? []
            Task {
                for file in files {
                    let allowed = file.startAccessingSecurityScopedResource()
                    await add(try? Data(contentsOf: file))
                    if allowed { file.stopAccessingSecurityScopedResource() }
                }
            }
        }
        .fullScreenCover(isPresented: $filming) { CameraPicker { data in Task { await add(data) } }.ignoresSafeArea() }
    }

    private func add(_ data: Data?) async {
        guard let data, let photo = await Photo.prepare(data) else {
            chat.problem = "Bilden gick inte att läsa."
            return
        }
        if photos.count < Self.most { photos.append(photo) }
    }

    private func send() {
        chat.send(text, photos: photos)
        draft = ""
        photos = []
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
    @State private var pen = 0.0
    @State private var height: CGFloat = 0
    @State private var fullHeight: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var still

    private var lines: Double { max(1, (Double((height + AnswerText.spacing) / AnswerText.lineHeight)).rounded()) }
    private var speed: Double { lines / Flock.writing(lines: lines) }
    private var parts: RichText.Parts { RichText.parts(row.message.text) }
    private var hasCode: Bool { parts.hasCode }
    private var animating: Bool { landing && !still && !hasCode && !row.message.text.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if hasCode {
                AnswerBlocks(parts: parts)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
                .modifier(Reactable(row: row, react: react))
            } else {
                Group {
                    if animating {
                        AnswerText(text: row.message.text).textRenderer(Written(pen: pen, width: width, speed: speed))
                    } else {
                        AnswerText(text: row.message.text)
                    }
                }
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
                    .modifier(Reactable(row: row, react: react))
            }
            ReactionBadge(reaction: row.message.reaction)
            if !parts.links.isEmpty {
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

/// Svep åt vänster i chatten för att öppna Kod och åt höger för att gå tillbaka.
struct ScreenPan: UIGestureRecognizerRepresentable {
    let screen: ChatModel.Screen
    let enabled: Bool
    let changed: (CGFloat) -> Void
    let ended: (CGFloat, CGFloat) -> Void

    static func target(from screen: ChatModel.Screen, moved: CGFloat, speed: CGFloat) -> ChatModel.Screen {
        switch screen {
        case .chat: (moved < -55 || speed < -350) ? .code : .chat
        case .code: (moved > 55 || speed > 350) ? .chat : .code
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var screen: ChatModel.Screen = .chat
        var enabled = true

        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard enabled, let pan = recognizer as? UIPanGestureRecognizer else { return false }
            let speed = pan.velocity(in: pan.view)
            guard abs(speed.x) > abs(speed.y) * 1.2 else { return false }
            return screen == .chat ? speed.x < 0 : speed.x > 0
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
        return pan
    }

    func updateUIGestureRecognizer(_ recognizer: UIPanGestureRecognizer, context: Context) {
        context.coordinator.screen = screen
        context.coordinator.enabled = enabled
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
