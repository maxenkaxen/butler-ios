import SwiftUI

/// Rom. Den suddiga bilden ligger under texten så att den går att läsa, himlen och horisonten är skarpa så länge de är fria.
struct Backdrop: View {
    /// 0 = helt skarp, 0.5 = suddig bakom de nedersta raderna, 1 = helt suddig.
    var chat: Double

    var body: some View {
        Color.black.overlay { Image("Rom").resizable().scaledToFill() }
            .overlay {
                Color.clear
                    .overlay { Image("RomMjuk").resizable().scaledToFill() }
                    .mask {
                        LinearGradient(stops: [
                            .init(color: .black.opacity(max(0, chat * 2 - 1)), location: 0.42),
                            .init(color: .black.opacity(min(1, chat * 2)), location: 0.62),
                        ], startPoint: .top, endPoint: .bottom)
                    }
            }
            .clipped()
            .ignoresSafeArea()
            .accessibilityHidden(true)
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
        .background { Backdrop(chat: 1) }
    }
}

/// Modellen väljs innan första meddelandet och gäller sedan hela chatten.
struct BrainPicker: View {
    let chat: ChatModel
    @Namespace private var glass

    var body: some View {
        VStack(spacing: 20) {
            Text("Ny chatt")
                .font(.system(size: 30, design: .serif))
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 2) {
                ForEach(Brain.allCases) { brain in
                    let selected = chat.brain == brain
                    Button { withAnimation(.snappy(duration: 0.3)) { chat.brain = brain } } label: {
                        Text(brain.name)
                            .font(.subheadline.weight(selected ? .semibold : .regular))
                            .foregroundStyle(selected ? .black : .white)
                            .padding(.horizontal, 14)
                            .frame(height: 40)
                            .background {
                                if selected { Capsule().fill(.white.opacity(0.92)).matchedGeometryEffect(id: "vald", in: glass) }
                            }
                            .contentShape(.capsule)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(4)
            .glassEffect(.regular, in: .capsule)
            .sensoryFeedback(.selection, trigger: chat.brain)
        }
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.25), radius: 6)
        .frame(maxWidth: .infinity)
    }
}

/// Håll inne på ett meddelande för att reagera eller kopiera.
struct Reactable: ViewModifier {
    static let emojis = ["👍", "👎", "❤️", "😂", "😮", "🙏"]
    let row: ChatRow
    let react: (String) -> Void
    @State private var showing = false

    func body(content: Content) -> some View {
        content
            .contentShape(.rect)
            .onLongPressGesture(minimumDuration: 0.3) { if row.delivery == .sent { showing = true } }
            .sensoryFeedback(.impact(weight: .medium), trigger: showing) { _, now in now }
            .popover(isPresented: $showing, attachmentAnchor: .rect(.bounds), arrowEdge: .bottom) {
                HStack(spacing: 2) {
                    ForEach(Self.emojis, id: \.self) { emoji in
                        Button {
                            react(emoji)
                            showing = false
                        } label: {
                            Text(emoji)
                                .font(.system(size: 26))
                                .frame(width: 42, height: 44)
                                .background(Color.primary.opacity(row.message.reaction == emoji ? 0.18 : 0), in: .circle)
                        }
                        .accessibilityAddTraits(row.message.reaction == emoji ? .isSelected : [])
                    }
                    Button("Kopiera", systemImage: "doc.on.doc") {
                        UIPasteboard.general.string = row.message.text
                        showing = false
                    }
                    .labelStyle(.iconOnly)
                    .frame(width: 42, height: 44)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .presentationCompactAdaptation(.popover)
            }
            .accessibilityAction(named: "Reagera eller kopiera") { showing = true }
    }
}

struct ReactionBadge: View {
    let reaction: String?

    var body: some View {
        if let reaction {
            Text(reaction)
                .font(.system(size: 15))
                .padding(5)
                .glassEffect(.regular, in: .circle)
                .transition(.scale(scale: 0.3).combined(with: .opacity))
                .accessibilityLabel("Din reaktion \(reaction)")
        }
    }
}
