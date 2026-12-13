import SwiftUI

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
        .background { SkyView(scene: SkyScene(place: .new)).ignoresSafeArea() }
    }
}

/// Några val bredvid varandra, där det valda är mörkt.
struct Pills<Choice: Hashable>: View {
    let choices: [(Choice, String)]
    @Binding var choice: Choice
    var wide = false
    @Namespace private var glass

    var body: some View {
        HStack(spacing: 2) {
            ForEach(choices, id: \.0) { value, name in
                let selected = choice == value
                Button { withAnimation(.snappy(duration: 0.3)) { choice = value } } label: {
                    Text(name)
                        .font(.subheadline.weight(selected ? .semibold : .regular))
                        .foregroundStyle(selected ? .white : Color.ink.opacity(0.8))
                        .padding(.horizontal, 14)
                        .frame(maxWidth: wide ? .infinity : nil)
                        .frame(height: 40)
                        .background {
                            if selected { Capsule().fill(Color.ink).matchedGeometryEffect(id: "vald", in: glass) }
                        }
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(2)
        .frost(Capsule(), white: 0.3)
        .sensoryFeedback(.selection, trigger: choice)
    }
}

/// Modellen väljs innan första meddelandet och gäller sedan hela chatten.
struct BrainPicker: View {
    @Bindable var chat: ChatModel

    var body: some View {
        VStack(spacing: 20) {
            Text("Ny chatt")
                .font(.system(size: 30, design: .serif))
                .shadow(color: .black.opacity(0.25), radius: 6)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 10) {
                Pills(choices: Brain.allCases.map { ($0, $0.name) }, choice: $chat.brain)
                if !chat.brain.models.isEmpty {
                    ModelOptions(models: chat.brain.models, picked: chat.model.map { [$0.id] } ?? [], disabled: []) { chat.model = $0 }
                        .id(chat.brain)
                        .transition(.asymmetric(insertion: .scale(scale: 0.92, anchor: .top).combined(with: .opacity), removal: .opacity))
                }
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity)
    }
}

/// Kortet som vecklas ut under företaget, både i en ny chatt och i Kod.
struct ModelOptions: View {
    let models: [BrainModel]
    let picked: [String]
    let disabled: [String]
    let choose: (BrainModel) -> Void

    var body: some View {
        VStack(spacing: 2) {
            ForEach(models) { model in
                let selected = picked.contains(model.id)
                Button { withAnimation(.snappy(duration: 0.25)) { choose(model) } } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(model.name).font(.subheadline.weight(.semibold))
                            Text(model.note).font(.footnote).foregroundStyle(Color.ink.opacity(0.75))
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "checkmark")
                            .font(.subheadline.weight(.semibold))
                            .opacity(selected ? 1 : 0)
                            .accessibilityHidden(true)
                    }
                    .padding(.horizontal, 14)
                    .frame(minHeight: 52)
                    .background(.white.opacity(selected ? 0.75 : 0), in: .rect(cornerRadius: 18))
                    .contentShape(.rect)
                }
                .buttonStyle(Press())
                .disabled(disabled.contains(model.id))
                .opacity(disabled.contains(model.id) ? 0.45 : 1)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(6)
        .frame(width: 300)
        .paper()
        .sensoryFeedback(.selection, trigger: picked)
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
                        UIPasteboard.general.string = RichText.plain(row.message.text)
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
