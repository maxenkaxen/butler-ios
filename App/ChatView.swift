import SwiftUI

struct ChatView: View {
    let chat: ChatModel
    @State private var draft = ""
    @State private var flock = Flock()
    @State private var width: CGFloat = 0
    /// Höjden som syns mellan toppen och skrivfältet. Korta chattar fyller den nerifrån.
    @State private var visible: CGFloat = 0
    @State private var atBottom = true
    /// Var texten i skrivfältet står på skärmen. Därifrån lyfter meddelandet.
    @State private var field: CGRect = .zero
    @FocusState private var typing: Bool
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var still

    private static let glide = Animation.smooth(duration: 0.45)
    private var text: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var softness: Double { chat.rows.isEmpty ? 0 : chat.rows.count > 4 ? 1 : 0.5 }

    var body: some View {
        messages
            .id(chat.visit)
            .transition(.opacity)
            .animation(.smooth(duration: 0.25), value: chat.visit)
            .safeAreaInset(edge: .bottom) { composer }
            .background { Backdrop(chat: softness).animation(.smooth(duration: 0.6), value: softness) }
            .sensoryFeedback(.impact(weight: .light), trigger: chat.rows.last?.id)
            .onChange(of: chat.menuOpen) { if chat.menuOpen { typing = false } }
            .onChange(of: chat.visit) {
                draft = ""
                typing = chat.open == nil && !chat.demo
            }
            .onChange(of: phase) { if phase == .background { chat.leave() } }
            .task(id: phase) { if phase == .active { await chat.follow() } }
            .task(id: phase) { if phase == .active { await chat.stayPresent() } }
            .task { await chat.playDemo() }
    }

    private var messages: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ForEach(chat.rows) { row in
                        if row.mine {
                            MineRow(row: row, from: row.id == chat.flying && !still ? field : nil,
                                    retry: { chat.retry(row) }, react: { chat.react($0, to: row) })
                        } else {
                            AnswerRow(row: row, landing: row.id == chat.landing && !still, flock: flock, width: width,
                                      landed: { chat.landed(row.id) }, react: { chat.react($0, to: row) })
                        }
                    }
                    if chat.working { workRow }
                    Color.clear.frame(height: 1).id("slut")
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .frame(minHeight: visible, alignment: .bottom)
                .animation(chat.rows.count > 1 ? Self.glide : nil, value: chat.rows.map(\.id))
                .animation(Self.glide, value: chat.working)
            }
            .defaultScrollAnchor(.bottom, for: .initialOffset)
            .scrollDismissesKeyboard(.interactively)
            .scrollBounceBehavior(.basedOnSize)
            // Ramen slutar vid skrivfältet, till skillnad från rullningens egna mått som räknar kanterna olika.
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                visible = height
                // Tangentbordet eller ett högre skrivfält får inte täcka det senaste meddelandet.
                if atBottom { scroll.scrollTo("slut", anchor: .bottom) }
            }
            .onScrollGeometryChange(for: Bool.self) { $0.visibleRect.maxY > $0.contentSize.height - 60 } action: { _, now in
                atBottom = now
            }
            .onChange(of: chat.rows.map(\.id)) { before, _ in
                // Den som läser högre upp ska inte ryckas ner av ett svar, bara av att själv skicka något.
                guard before.isEmpty || atBottom || chat.rows.last?.mine == true else { return }
                withAnimation(before.isEmpty ? nil : Self.glide) { scroll.scrollTo("slut", anchor: .bottom) }
            }
            .onChange(of: chat.working) {
                if chat.working, atBottom { withAnimation(Self.glide) { scroll.scrollTo("slut", anchor: .bottom) } }
            }
            .overlay {
                if chat.open == nil, chat.rows.isEmpty { BrainPicker(chat: chat).transition(.opacity) }
            }
            .animation(.smooth(duration: 0.3), value: chat.rows.isEmpty)
        }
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
            if let problem = chat.problem { Text(problem).font(.footnote).foregroundStyle(.white) }
            HStack(alignment: .bottom, spacing: 8) {
                TextField("Fråga vad som helst", text: $draft, prompt: Text("Fråga vad som helst").foregroundStyle(.white.opacity(0.85)), axis: .vertical)
                    .focused($typing)
                    .foregroundStyle(.white)
                    .tint(.white)
                    .lineLimit(1...6)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { field = $0 }
                    .padding(.vertical, 14)
                if !text.isEmpty {
                    Button("Skicka", systemImage: "arrow.up", action: send)
                        .labelStyle(.iconOnly)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.black)
                        .frame(width: 36, height: 36)
                        .background(.white, in: .circle)
                        .padding(.bottom, 7)
                        .opacity(chat.busy ? 0.5 : 1)
                        .disabled(chat.busy)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .animation(.snappy(duration: 0.2), value: text.isEmpty)
            .padding(.leading, 18)
            .padding(.trailing, 8)
            .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 26))
            // Appen måste förnyas varje vecka, så datumet ska gå att se.
            if let expires = Signing.expires {
                Text("Förnyas senast \(expires.formatted(.dateTime.weekday(.wide).day().month().hour().minute().locale(Locale(identifier: "sv_SE"))))")
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.75))
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    private func send() {
        chat.send(text)
        draft = ""
    }
}

/// Max meddelande. Texten lyfter ur skrivfältet och blir en bubbla på vägen till sin plats.
struct MineRow: View {
    let row: ChatRow
    let retry: () -> Void
    let react: (String) -> Void
    @State private var origin: CGRect?
    @State private var flight: CGFloat // 1 = i skrivfältet, 0 = på plats

    init(row: ChatRow, from: CGRect?, retry: @escaping () -> Void, react: @escaping (String) -> Void) {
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
                    let start = origin ?? home
                    return content.offset(
                        x: origin == nil ? 0 : (start.minX - 16 - home.minX) * flight,
                        y: origin == nil ? 0 : (start.minY - 11 - home.minY) * flight)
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

/// Butlerns svar, utan bubbla. När stararna landar tonas texten fram under dem.
struct AnswerRow: View {
    let row: ChatRow
    let landing: Bool
    let flock: Flock
    let width: CGFloat
    let landed: () -> Void
    let react: (String) -> Void
    @State private var shown = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            AnswerText(text: row.message.text)
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
                .modifier(Reactable(row: row, react: react))
                .opacity(landing && !shown ? 0 : 1)
            ReactionBadge(reaction: row.message.reaction)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .topLeading) {
            if landing { FlockView(flock: flock, width: width) }
        }
        .transition(.identity)
        .animation(.spring(duration: 0.35, bounce: 0.35), value: row.message.reaction)
        .task(id: landing) {
            guard landing else { return }
            flock.land(on: row.message.text, width: width)
            withAnimation(.easeInOut(duration: Flock.settle).delay(Flock.land)) { shown = true }
            try? await Task.sleep(for: .seconds(Flock.land + Flock.settle + 0.1))
            landed()
        }
    }
}
