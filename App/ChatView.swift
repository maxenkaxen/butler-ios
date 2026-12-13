import SwiftUI

struct ChatView: View {
    let chat: ChatModel
    @State private var draft = ""
    @State private var flock = Flock()
    @State private var width: CGFloat = 0
    /// Var texten i skrivfältet står på skärmen. Därifrån lyfter meddelandet.
    @State private var field: CGRect = .zero
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var still

    private var text: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ForEach(chat.rows) { row in
                        if row.mine {
                            MineRow(row: row, from: row.id == chat.flying && !still ? field : nil) { chat.retry(row) }
                        } else {
                            AnswerRow(text: row.message.text, landing: row.id == chat.landing && !still, flock: flock, width: width) {
                                chat.landed(row.id)
                            }
                        }
                    }
                    if chat.working { workRow }
                    Color.clear.frame(height: 1).id("slut")
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
                .padding(.horizontal, 18)
                .padding(.top, 12)
            }
            .defaultScrollAnchor(.bottom)
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: chat.rows.last?.id) {
                withAnimation(.smooth(duration: 0.4)) { scroll.scrollTo("slut", anchor: .bottom) }
            }
            .onChange(of: chat.working) {
                withAnimation(.smooth(duration: 0.4)) { scroll.scrollTo("slut", anchor: .bottom) }
            }
        }
        .safeAreaInset(edge: .bottom) { composer }
        .background { Backdrop(soft: chat.rows.count > 4) }
        .sensoryFeedback(.impact(weight: .light), trigger: chat.rows.last?.id)
        .task(id: phase) { if phase == .active { await chat.follow() } }
        .task { await chat.playDemo() }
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
        .transition(.identity)
    }

    private var composer: some View {
        VStack(spacing: 8) {
            if let problem = chat.problem { Text(problem).font(.footnote).foregroundStyle(.white) }
            HStack(alignment: .bottom, spacing: 8) {
                TextField("Fråga Butlern", text: $draft, prompt: Text("Fråga Butlern").foregroundStyle(.white.opacity(0.85)), axis: .vertical)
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
                        .opacity(chat.working ? 0.5 : 1)
                        .disabled(chat.working)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .animation(.snappy(duration: 0.2), value: text.isEmpty)
            .padding(.leading, 18)
            .padding(.trailing, 8)
            .glass()
            // Testet handlar om förnyelsen, så datumet ska gå att se.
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
    private static let pad = CGSize(width: 16, height: 11)
    @State private var origin: CGRect?
    @State private var flight: CGFloat // 1 = i skrivfältet, 0 = på plats

    init(row: ChatRow, from: CGRect?, retry: @escaping () -> Void) {
        self.row = row
        self.retry = retry
        _origin = State(initialValue: from)
        _flight = State(initialValue: from == nil ? 0 : 1)
    }

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            Text(row.message.text)
                .foregroundStyle(Color(white: flight))
                .padding(.horizontal, Self.pad.width)
                .padding(.vertical, Self.pad.height)
                .background(.white.opacity(0.9 * (1 - flight)), in: .rect(cornerRadius: 22))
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
        .onAppear {
            guard flight > 0 else { return }
            withAnimation(.spring(duration: 0.55, bounce: 0.18)) { flight = 0 }
        }
    }
}

/// Butlerns svar, utan bubbla. När stararna landar tonas texten fram under dem.
struct AnswerRow: View {
    let text: String
    let landing: Bool
    let flock: Flock
    let width: CGFloat
    let landed: () -> Void
    @State private var shown = false

    var body: some View {
        AnswerText(text: text)
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
            .textSelection(.enabled)
            .opacity(landing && !shown ? 0 : 1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .topLeading) {
                if landing { FlockView(flock: flock, width: width) }
            }
            .transition(.identity)
            .task(id: landing) {
                guard landing else { return }
                flock.land(on: text, width: width)
                withAnimation(.easeInOut(duration: Flock.settle).delay(Flock.land)) { shown = true }
                try? await Task.sleep(for: .seconds(Flock.land + Flock.settle + 0.1))
                landed()
            }
    }
}
