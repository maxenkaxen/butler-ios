import SwiftUI

struct Backdrop: View {
    var soft: Bool
    var body: some View {
        Color.black.overlay {
            Image(soft ? "RomMjuk" : "Rom").resizable().scaledToFill()
        }
        .clipped()
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

extension View {
    /// Apples glas där det finns, annars vanlig oskärpa.
    @ViewBuilder func glass() -> some View {
        if #available(iOS 26, *) {
            glassEffect(.regular.interactive(), in: .rect(cornerRadius: 26))
        } else {
            background(.ultraThinMaterial, in: .rect(cornerRadius: 26))
        }
    }
}

struct PairView: View {
    let chat: ChatModel
    @State private var busy = false

    var body: some View {
        VStack(spacing: 18) {
            Text("Skriv /app till Butlern i iMessage, kopiera länken och klistra in den här.")
                .font(.system(size: 20, design: .serif))
                .multilineTextAlignment(.center)
            PasteButton(payloadType: String.self) { links in
                guard let link = links.first else { return }
                Task { @MainActor in
                    busy = true
                    await chat.pair(link)
                    busy = false
                }
            }
            .buttonBorderShape(.capsule)
            .disabled(busy)
            if busy { ProgressView() }
            if let problem = chat.problem { Text(problem).font(.callout).multilineTextAlignment(.center) }
        }
        .foregroundStyle(.white)
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { Backdrop(soft: true) }
    }
}

struct ChatView: View {
    let chat: ChatModel
    @State private var draft = ""
    @State private var sending = false
    @Environment(\.scenePhase) private var phase

    private var text: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                ForEach(chat.messages) { MessageRow(message: $0) }
                if let working = chat.working {
                    Text(working)
                        .font(.system(size: 18, design: .serif).italic())
                        .foregroundStyle(.white.opacity(0.8))
                        .contentTransition(.opacity)
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .animation(.smooth, value: chat.messages)
            .animation(.smooth, value: chat.working)
        }
        .defaultScrollAnchor(.bottom)
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom) { composer }
        .background { Backdrop(soft: chat.messages.count > 4) }
        .sensoryFeedback(.impact(weight: .light), trigger: chat.messages.last?.id)
        .task(id: phase) { if phase == .active { await chat.follow() } }
    }

    private var composer: some View {
        VStack(spacing: 8) {
            if let problem = chat.problem { Text(problem).font(.footnote).foregroundStyle(.white) }
            HStack(alignment: .bottom, spacing: 8) {
                TextField("Fråga Butlern", text: $draft, axis: .vertical)
                    .lineLimit(1...6)
                    .padding(.vertical, 14)
                if !text.isEmpty {
                    Button("Skicka", systemImage: "arrow.up", action: send)
                        .labelStyle(.iconOnly)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.black)
                        .frame(width: 36, height: 36)
                        .background(.white, in: .circle)
                        .padding(.bottom, 8)
                        .disabled(sending)
                }
            }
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
        let message = text
        sending = true
        Task {
            if await chat.send(message), text == message { draft = "" }
            sending = false
        }
    }
}

struct MessageRow: View {
    let message: Message

    var body: some View {
        if message.role == "user" {
            Text(message.text)
                .foregroundStyle(.black)
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
                .background(.white.opacity(0.9), in: .rect(cornerRadius: 22))
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.leading, 48)
        } else {
            Text(message.text)
                .font(.system(size: 18, design: .serif))
                .lineSpacing(4)
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
