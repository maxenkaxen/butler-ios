import PhotosUI
import SwiftUI

struct ChatView: View {
    let chat: ChatModel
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
    @State private var microphone: CGRect = .zero
    /// Hur långt åt vänster meddelandena dragits för att visa klockslag (0–68).
    @State private var timeReveal: CGFloat = 0
    @FocusState private var typing: Bool
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var still

    private static let glide = Animation.smooth(duration: 0.45)
    private var text: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var ready: Bool { !text.isEmpty || !photos.isEmpty }
    private static let most = 4
    private var listening: Bool { voice.state == .listening }
    private var online: Bool { phase != .background || chat.holding }

    var body: some View {
        ZStack {
            if chat.screen == .chat {
                VStack(spacing: 0) {
                    messages
                        .id(chat.visit)
                        .transition(.opacity)
                        .animation(.smooth(duration: 0.25), value: chat.visit)
                    composer
                }
                .transition(.move(edge: .leading).combined(with: .opacity))
            } else {
                OngoingView(chat: chat)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .clipped()
        .animation(.snappy(duration: 0.32), value: chat.screen)
        .overlay(alignment: .top) {
            VStack(spacing: 6) {
                TopBar(chat: chat)
                if chat.screen == .chat, let thread = chat.currentThread {
                    ThreadPill(thread: thread)
                        .transition(.opacity.combined(with: .scale(scale: 0.94)))
                }
            }
            .padding(.top, 2)
            .animation(.smooth(duration: 0.22), value: chat.currentThread?.id)
            .animation(.smooth(duration: 0.22), value: chat.screen)
        }
        // Fältet räknar från skärmens kant i stället för från hemstrecket, och från tangentbordet när det är uppe.
        .ignoresSafeArea(.container, edges: .bottom)
        .opacity(listening ? 0 : 1)
        .allowsHitTesting(!listening)
        .animation(.smooth(duration: 0.35), value: listening)
        .overlay {
            if voice.state != .off { VoiceView(chat: chat, voice: voice, next: CGPoint(x: 18 + Flock.ring, y: field.minY - 58)) }
        }
        .onChange(of: voice.state) {
            guard listening else { return }
            typing = false
            chat.menuOpen = false
            chat.screen = .chat
            // Action button öppnade appen: då är det huvudchatten som gäller, inte tråden som råkade ligga framme.
            if voice.source == nil, Date.now.timeIntervalSince(chat.openedAt) < 4 { chat.go(Server.main) }
        }
        .onChange(of: voice.leftover) {
            guard let words = voice.leftover else { return }
            draft = words
            voice.leftover = nil
        }
        .sensoryFeedback(.impact(weight: .light), trigger: chat.rows.last?.id)
        .onChange(of: chat.menuOpen) { if chat.menuOpen { typing = false } }
        .onChange(of: chat.screen) { if chat.screen == .ongoing { typing = false } }
        .onChange(of: chat.visit) {
            draft = ""
            photos = []
            Speaker.shared.stop()
            arrived = false
            place = ScrollPosition(edge: .bottom)
            newest = true
            timeReveal = 0
            typing = chat.open == nil && !chat.demo
        }
        .onChange(of: phase, initial: true) {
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

    private var messages: some View {
        ScrollViewReader { reader in ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ForEach(chat.rows) { row in
                    Group { if row.mine {
                        MineRow(row: row, server: chat.server, from: row.id == chat.flying && !still ? Takeoff(rect: chat.spoken ?? field, spoken: chat.spoken != nil) : nil,
                                retry: { chat.retry(row) }, react: { chat.react($0, to: row) })
                    } else {
                        AnswerRow(row: row, chat: chat, server: chat.server, landing: row.id == chat.landing && !still, flock: flock, width: width,
                                  landed: { chat.landed(row.id) }, react: { chat.react($0, to: row) },
                                  measured: { height in
                                      // Ett svar som är längre än skärmen läses uppifrån, inte från slutet.
                                      if newest, height > window - 150 { withAnimation(Self.glide) { reader.scrollTo(row.id, anchor: .top) } }
                                  })
                    } }
                    .offset(x: -timeReveal)
                    .overlay(alignment: .trailing) {
                        if let ts = row.message.ts, timeReveal > 1 {
                            Text(MessageTime.label(ts))
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.white.opacity(0.82))
                                .shadow(color: .black.opacity(0.35), radius: 3)
                                .lineLimit(1)
                                .fixedSize()
                                .offset(x: 68 - timeReveal)
                                .opacity(min(1, Double(timeReveal) / 30))
                                .accessibilityHidden(true)
                        }
                    }
                    // Meddelandet blir suddigt medan det försvinner upp mot klockan.
                    .visualEffect { content, row in content.blur(radius: min(7, max(0, (134 - row.frame(in: .global).maxY) / 5))) }
                }
                if let last = chat.rows.last, !last.mine, !chat.working {
                    AnswerActions(row: last, busy: chat.busy) { chat.send("Gör om svaret") }
                        .padding(.top, -12)
                        .opacity(chat.landing == nil ? 1 : 0)
                        .animation(.smooth(duration: 0.3), value: chat.landing == nil)
                        .transition(.opacity)
                }
                if chat.working { workRow }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .padding(.horizontal, 18)
            .padding(.top, 14)
            .padding(.bottom, 8)
            .animation(chat.rows.count > 1 && arrived ? Self.glide : nil, value: chat.rows.map(\.id))
            .animation(Self.glide, value: chat.working)
        }
        // Rullningen slutar ovanför skrivfältet. Ankaret håller då kvar det senaste meddelandet av sig självt
        // när chatten laddas, när den växer och när tangentbordet kommer eller går.
        .defaultScrollAnchor(.bottom)
        .scrollPosition($place)
        // Ankaret följer bara med om listan redan står längst ner, och det gör den inte efter ett drag.
        // Den som trycker i fältet vill svara på det senaste, så då ska det alltid synas.
        // Bara när det öppnas: den som sedan läser högre upp ska inte ryckas ner av att fältet får en rad till.
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { before, height in
            window = height
            if rising, height < before - 1 { toNewest() }
        }
        // Ett nytt svar gör listan längre innan den har hunnit rulla. Det betyder inte att Max läser högre upp.
        .onScrollGeometryChange(for: Reading.self) { Reading(length: $0.contentSize.height, newest: $0.visibleRect.maxY > $0.contentSize.height - 80) }
            action: { before, now in if before.length == now.length { newest = now.newest } }
        .onChange(of: typing) {
            rising = typing
            if typing { toNewest() }
        }
        .task(id: rising) {
            guard rising else { return }
            try? await Task.sleep(for: .seconds(0.8))
            if !Task.isCancelled { rising = false }
        }
        .scrollDismissesKeyboard(.interactively)
        // Högst upp blir chatten suddig och tonas bort innan den når klockan och batteriet.
        .safeAreaBar(edge: .top, spacing: 0) { Color.clear.frame(height: 56) }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .scrollBounceBehavior(.basedOnSize)
        .simultaneousGesture(TapGesture().onEnded { typing = false })
        .mask {
            VStack(spacing: 0) {
                LinearGradient(stops: [.init(color: .clear, location: 0.5), .init(color: .black, location: 1)], startPoint: .top, endPoint: .bottom).frame(height: 118)
                Color.black
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 14)
            }
            .ignoresSafeArea(edges: .top)
        }
        .onChange(of: chat.rows.map(\.id)) { before, _ in
            // Den som läser högre upp ska inte ryckas ner av ett svar, bara av att själv skicka något.
            if !before.isEmpty, chat.rows.last?.mine == true { toNewest() }
            arrived = !chat.rows.isEmpty
        }
        .overlay {
            ZStack {
                if chat.open == nil, chat.rows.isEmpty { BrainPicker(chat: chat).transition(.opacity) }
            }
            .animation(.smooth(duration: 0.3), value: chat.rows.isEmpty)
        }
        .overlay(alignment: .bottomTrailing) {
            Group {
                if !newest, !chat.rows.isEmpty {
                    Button(action: toNewest) {
                        Image(systemName: "arrow.down")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Color.ink)
                            .frame(width: 40, height: 40)
                            .frost(Circle(), white: 0.48)
                            .contentShape(.circle)
                    }
                    .buttonStyle(Press())
                    .accessibilityLabel("Hoppa längst ner")
                    .padding(.trailing, 20)
                    .padding(.bottom, 12)
                    .transition(.scale(scale: 0.7).combined(with: .opacity))
                }
            }
            .animation(.snappy(duration: 0.22), value: newest)
        }
        .gesture(TimePan(enabled: !chat.menuOpen && Voice.shared.state == .off && !chat.rows.isEmpty) { moved in
            timeReveal = min(68, max(0, -moved * 0.7))
        } ended: {
            withAnimation(.spring(duration: 0.35, bounce: 0.15)) { timeReveal = 0 }
        }) }
    }

    private func toNewest() {
        newest = true
        withAnimation(Self.glide) { place.scrollTo(edge: .bottom) }
    }

    private var workRow: some View {
        Group {
            if still {
                WorkText(text: chat.doing ?? "Tänker").foregroundStyle(.white)
            } else {
                Color.clear.overlay(alignment: .topLeading) { FlockView(flock: flock, width: width) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: Flock.rowHeight)
        .onAppear {
            flock.start()
            flock.say(chat.doing, width: width)
        }
        .onChange(of: chat.doing) { flock.say(chat.doing, width: width) }
        .accessibilityElement()
        .accessibilityLabel(chat.doing ?? "Butlern tänker")
        // Bubblan ovanför hinner glida undan innan flocken syns.
        .transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.3).delay(0.3)), removal: .identity))
    }

    private var composer: some View {
        VStack(spacing: 8) {
            if let problem = voice.problem ?? chat.problem { Text(problem).font(.footnote).foregroundStyle(.white) }
            if chat.open == nil, chat.rows.isEmpty, !ready, chat.brain == .auto { Suggestions { chat.send($0) }.transition(.opacity) }
            if !photos.isEmpty { WaitingPhotos(photos: photos) { photo in photos.removeAll { $0.id == photo.id } } }
            // Måtten är tagna från Harks skrivfält: 46 högt och 34 in från kanterna.
            HStack(alignment: .bottom, spacing: 0) {
                TextField("Fråga vad som helst", text: $draft, prompt: Text("Fråga vad som helst").fontWeight(.medium).foregroundStyle(Color.hint), axis: .vertical)
                    .focused($typing)
                    .accessibilityIdentifier("skriv")
                    .font(.subheadline)
                    .foregroundStyle(Color.ink)
                    .tint(Color.ink)
                    .lineLimit(1...6)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { field = $0 }
                    .padding(.vertical, 13)
                addButton
                if ready { sendButton } else { talkButton }
            }
            .animation(.snappy(duration: 0.2), value: ready)
            .padding(.leading, 15)
            .frost(RoundedRectangle(cornerRadius: 23, style: .circular), white: 0.76)
        }
        .animation(.smooth(duration: 0.25), value: photos)
        .animation(.smooth(duration: 0.25), value: chat.brain)
        .padding(.horizontal, 34)
        // Alltid samma avstånd: ändras det när tangentbordet kommer tappar rullningen det senaste meddelandet.
        .padding(.bottom, 34)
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

    private var addButton: some View {
        Menu {
            if CameraPicker.exists { Button("Kamera", systemImage: "camera") { filming = true } }
            Button("Bilder", systemImage: "photo.on.rectangle") { picking = true }
            Button("Filer", systemImage: "folder") { importing = true }
        } label: {
            PlusSign().stroke(Color.sign, lineWidth: 2).frame(width: 13.7, height: 13.7)
                .padding(.trailing, 6)
                .frame(width: 40, height: 46, alignment: .trailing)
                .contentShape(.rect)
        }
        .disabled(photos.count >= Self.most)
        .accessibilityLabel("Lägg till bild")
    }

    private var talkButton: some View {
        Button { voice.start(from: CGPoint(x: microphone.midX, y: microphone.midY)) } label: {
            MicSign().stroke(Color.sign, lineWidth: 2).frame(width: 16, height: 16)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { microphone = $0 }
                .offset(x: -2.6)
                .frame(width: 40, height: 46)
                .contentShape(.rect)
        }
        .buttonStyle(Press())
        .accessibilityLabel("Prata")
        .transition(.opacity)
    }

    private var sendButton: some View {
        Button(action: send) {
            Image(systemName: "arrow.up")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(Color.ink, in: .circle)
                .frame(width: 40, height: 46)
                .contentShape(.rect)
        }
        .buttonStyle(Press())
        .accessibilityLabel("Skicka")
        .opacity(chat.busy ? 0.5 : 1)
        .disabled(chat.busy)
        .transition(.scale.combined(with: .opacity))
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

private struct Reading: Equatable {
    let length: CGFloat
    let newest: Bool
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
                Text(row.message.text)
                    .foregroundStyle(Color(white: origin?.spoken == true ? flight : 0))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 11)
                    .background(.white.opacity(0.9 * (1 - flight)), in: .rect(cornerRadius: 22))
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

    private var lines: Double { max(1, (Double((height + AnswerText.spacing) / AnswerText.lineHeight)).rounded()) }
    private var speed: Double { lines / Flock.writing(lines: lines) }
    private var blocks: [RichText.Block] { RichText.blocks(row.message.text) }
    private var hasCode: Bool { blocks.contains { if case .code = $0 { return true }; return false } }
    private var webLinks: [RichText.LinkItem] { RichText.webLinks(row.message.text) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if hasCode {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                        switch block {
                        case .text(let part):
                            AnswerText(text: part)
                                .foregroundStyle(.white)
                                .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
                        case .code(let language, let body):
                            CodeCard(language: language, code: body)
                        }
                    }
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
                .modifier(Reactable(row: row, react: react))
            } else {
                Group {
                    if landing {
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
            if !webLinks.isEmpty {
                LinkChips(items: webLinks)
                    .padding(.top, 4)
                    .opacity(landing ? 0 : 1)
                    .allowsHitTesting(!landing)
                    .animation(.smooth(duration: 0.4), value: landing)
            }
            if !row.photos.isEmpty {
                PhotoPile(photos: row.photos, server: server)
                    .opacity(landing ? 0 : 1)
                    .animation(.smooth(duration: 0.4), value: landing)
            }
            ForEach(row.message.cards ?? []) { card in
                CardView(card: card, chat: chat)
                    .padding(.top, 8)
                    .opacity(landing ? 0 : 1)
                    .allowsHitTesting(!landing)
                    .animation(.smooth(duration: 0.4), value: landing)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .topLeading) {
            if landing, !hasCode { FlockView(flock: flock, width: width, height: height) }
        }
        .transition(.identity)
        .animation(.spring(duration: 0.35, bounce: 0.35), value: row.message.reaction)
        .task(id: landing) {
            guard landing else { return }
            if hasCode {
                landed()
                return
            }
            // Höjden är mätt först när raden har ritats en gång.
            for _ in 0..<20 where height == 0 { try? await Task.sleep(for: .milliseconds(10)) }
            measured(height)
            flock.land(on: row.message.text, lines: lines, width: width)
            let time = Flock.writing(lines: lines)
            withAnimation(.linear(duration: time + Flock.settle)) { pen = lines + speed * Flock.settle }
            try? await Task.sleep(for: .seconds(time + 0.3 + Flock.outro))
            landed()
        }
    }
}

/// Ett svep åt vänster i chatten som visar klockslagen på högerkanten, som i iMessage.
struct TimePan: UIGestureRecognizerRepresentable {
    let enabled: Bool
    let changed: (CGFloat) -> Void
    let ended: () -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var enabled = true

        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard enabled, let pan = recognizer as? UIPanGestureRecognizer else { return false }
            let speed = pan.velocity(in: pan.view)
            return abs(speed.x) > abs(speed.y) * 1.2 && speed.x < 0
        }

        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            guard other is UIPanGestureRecognizer else { return false }
            // Låt vågräta listor (kodrutor och länkar) rulla i sidled utan att tidssvepet tar över.
            if let scroll = other.view as? UIScrollView, scroll.contentSize.width > scroll.bounds.width + 1 { return false }
            return true
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        context.coordinator.enabled = enabled
        return pan
    }

    func updateUIGestureRecognizer(_ recognizer: UIPanGestureRecognizer, context: Context) {
        context.coordinator.enabled = enabled
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .changed: changed(recognizer.translation(in: recognizer.view).x)
        case .ended, .cancelled, .failed: ended()
        default: break
        }
    }
}
