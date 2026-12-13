import SwiftUI

struct ChatView: View {
    let chat: ChatModel
    private let voice = Voice.shared
    @State private var draft = ""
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
    @FocusState private var typing: Bool
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var still

    private static let glide = Animation.smooth(duration: 0.45)
    private var text: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var listening: Bool { voice.state == .listening }
    private var online: Bool { phase != .background || chat.holding }

    var body: some View {
        VStack(spacing: 0) {
            messages
                .id(chat.visit)
                .transition(.opacity)
                .animation(.smooth(duration: 0.25), value: chat.visit)
            composer
        }
        // Fältet räknar från skärmens kant i stället för från hemstrecket, och från tangentbordet när det är uppe.
        .ignoresSafeArea(.container, edges: .bottom)
        .opacity(listening ? 0 : 1)
        .allowsHitTesting(!listening)
        .animation(.smooth(duration: 0.35), value: listening)
        .overlay {
            if voice.state != .off { VoiceView(chat: chat, voice: voice, next: CGPoint(x: 18 + Flock.ring, y: field.minY - 59)) }
        }
        .onChange(of: voice.state) {
            guard listening else { return }
            typing = false
            chat.menuOpen = false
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
        .onChange(of: chat.visit) {
            draft = ""
            arrived = false
            place = ScrollPosition(edge: .bottom)
            newest = true
            typing = chat.open == nil && !chat.demo
        }
        .onChange(of: phase, initial: true) {
            if phase == .background { voice.leave() }
            chat.became(phase)
        }
        .task(id: online) { if online { await chat.follow() } }
        .task(id: phase) { if phase == .active { await chat.stayPresent() } }
        .task {
            if ProcessInfo.processInfo.arguments.contains("-rost") { await chat.playVoiceDemo() } else { await chat.playDemo() }
        }
    }

    private var messages: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ForEach(chat.rows) { row in
                    Group { if row.mine {
                        MineRow(row: row, from: row.id == chat.flying && !still ? Takeoff(rect: chat.spoken ?? field, spoken: chat.spoken != nil) : nil,
                                retry: { chat.retry(row) }, react: { chat.react($0, to: row) })
                    } else {
                        AnswerRow(row: row, landing: row.id == chat.landing && !still, flock: flock, width: width,
                                  landed: { chat.landed(row.id) }, react: { chat.react($0, to: row) },
                                  measured: { top, height in
                                      // Ett svar som är längre än skärmen läses uppifrån, inte från slutet.
                                      if newest, height > window - 120 { withAnimation(Self.glide) { place.scrollTo(y: top) } }
                                  })
                    } }
                    // Meddelandet blir suddigt medan det försvinner upp mot klockan.
                    .visualEffect { content, row in content.blur(radius: min(7, max(0, (98 - row.frame(in: .global).maxY) / 5))) }
                }
                if chat.working { workRow }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .coordinateSpace(.named("chatt"))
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
        .safeAreaBar(edge: .top, spacing: 0) { Color.clear.frame(height: 22) }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .scrollBounceBehavior(.basedOnSize)
        .simultaneousGesture(TapGesture().onEnded { typing = false })
        .mask {
            VStack(spacing: 0) {
                LinearGradient(stops: [.init(color: .clear, location: 0.5), .init(color: .black, location: 1)], startPoint: .top, endPoint: .bottom).frame(height: 86)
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
    }

    private func toNewest() { withAnimation(Self.glide) { place.scrollTo(edge: .bottom) } }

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
            HStack(alignment: .bottom, spacing: 8) {
                TextField("Fråga vad som helst", text: $draft, prompt: Text("Fråga vad som helst").foregroundStyle(.white.opacity(0.85)), axis: .vertical)
                    .focused($typing)
                    .accessibilityIdentifier("skriv")
                    .foregroundStyle(.white)
                    .tint(.white)
                    .lineLimit(1...6)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { field = $0 }
                    .padding(.vertical, 9)
                if text.isEmpty {
                    Button("Prata", systemImage: "mic.fill") { voice.start(from: CGPoint(x: microphone.midX, y: microphone.midY)) }
                        .labelStyle(.iconOnly)
                        .font(.system(size: 16))
                        .foregroundStyle(.white.opacity(0.9))
                        .frame(width: 44, height: 40)
                        .contentShape(.circle)
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { microphone = $0 }
                        .transition(.opacity)
                } else {
                    Button("Skicka", systemImage: "arrow.up", action: send)
                        .labelStyle(.iconOnly)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.black)
                        .frame(width: 30, height: 30)
                        .background(.white, in: .circle)
                        .contentShape(Rectangle().inset(by: -7))
                        .padding(.bottom, 5)
                        .padding(.trailing, 3)
                        .opacity(chat.busy ? 0.5 : 1)
                        .disabled(chat.busy)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .animation(.snappy(duration: 0.2), value: text.isEmpty)
            .padding(.leading, 16)
            .padding(.trailing, 2)
            .glassEffect(.clear.interactive(), in: .rect(cornerRadius: 20))
        }
        .padding(.horizontal, 40)
        // Alltid samma avstånd: ändras det när tangentbordet kommer tappar rullningen det senaste meddelandet.
        .padding(.bottom, 26)
    }

    private func send() {
        chat.send(text)
        draft = ""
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
    let retry: () -> Void
    let react: (String) -> Void
    @State private var origin: Takeoff?
    @State private var flight: CGFloat // 1 = i skrivfältet, 0 = på plats

    init(row: ChatRow, from: Takeoff?, retry: @escaping () -> Void, react: @escaping (String) -> Void) {
        self.row = row
        self.retry = retry
        self.react = react
        _origin = State(initialValue: from)
        _flight = State(initialValue: from == nil ? 0 : 1)
    }

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            Text(row.message.text)
                .foregroundStyle(Color(white: flight))
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
                .background(.white.opacity(0.9 * (1 - flight)), in: .rect(cornerRadius: 22))
                .modifier(Reactable(row: row, react: react))
                .overlay(alignment: .bottomLeading) { ReactionBadge(reaction: row.message.reaction).offset(x: -12, y: 12) }
                .padding(.bottom, row.message.reaction == nil ? 0 : 10)
                .visualEffect { [flight, origin] content, proxy in
                    let home = proxy.frame(in: .global)
                    let start = origin?.rect ?? home
                    // Orden i röstläget är större än i bubblan och krymper på vägen.
                    let full = origin?.spoken == true ? start.width / max(1, home.width - 32) : 1
                    let scale = 1 + (full - 1) * flight
                    return content
                        .scaleEffect(scale, anchor: .topLeading)
                        .offset(
                            x: origin == nil ? 0 : (start.minX - 16 * full - home.minX) * flight,
                            y: origin == nil ? 0 : (start.minY - 11 * full - home.minY) * flight)
                }
            if row.delivery == .failed {
                Button("Skickades inte. Försök igen", action: retry)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.white)
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.leading, 48)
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
    let landing: Bool
    let flock: Flock
    let width: CGFloat
    let landed: () -> Void
    let react: (String) -> Void
    let measured: (CGFloat, CGFloat) -> Void
    @State private var top: CGFloat = 0
    @State private var pen = 0.0
    @State private var height: CGFloat = 0

    private var lines: Double { max(1, (Double((height + AnswerText.spacing) / AnswerText.lineHeight)).rounded()) }
    private var speed: Double { lines / Flock.writing(lines: lines) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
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
            ReactionBadge(reaction: row.message.reaction)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named("chatt")).minY } action: { top = $0 }
        .overlay(alignment: .topLeading) {
            if landing { FlockView(flock: flock, width: width, height: height) }
        }
        .transition(.identity)
        .animation(.spring(duration: 0.35, bounce: 0.35), value: row.message.reaction)
        .task(id: landing) {
            guard landing else { return }
            // Höjden är mätt först när raden har ritats en gång.
            for _ in 0..<20 where height == 0 { try? await Task.sleep(for: .milliseconds(10)) }
            measured(top, height)
            flock.land(on: row.message.text, lines: lines, width: width)
            let time = Flock.writing(lines: lines)
            withAnimation(.linear(duration: time + Flock.settle)) { pen = lines + speed * Flock.settle }
            try? await Task.sleep(for: .seconds(time + 0.3 + Flock.outro))
            landed()
        }
    }
}
