import SwiftUI

extension Color {
    /// Det frostade är ljust även på natten, så det som ligger ovanpå är alltid mörkt.
    static let ink = Color(red: 0.114, green: 0.114, blue: 0.122)
    static let hint = Color(red: 0.455, green: 0.471, blue: 0.482)
    static let sign = Color(red: 0.486, green: 0.506, blue: 0.525)
}

extension View {
    /// Ljust, frostat glas med himlen svagt igenom. Vitt är hur mycket av himlen som täcks.
    func frost(_ shape: some InsettableShape, white: Double) -> some View {
        background {
            ZStack {
                shape.fill(.ultraThinMaterial).environment(\.colorScheme, .light)
                shape.fill(Color(red: 0.98, green: 0.984, blue: 0.992).opacity(white))
                shape.strokeBorder(.white.opacity(0.6), lineWidth: 0.5)
            }
        }
    }
}

struct PlusSign: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.midX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
            path.move(to: CGPoint(x: rect.minX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        }
    }
}

/// En mikrofon som ligger i en skål.
struct MicSign: Shape {
    func path(in rect: CGRect) -> Path {
        let unit = rect.width / 16
        return Path { path in
            path.addRoundedRect(
                in: CGRect(x: rect.minX + 5.5 * unit, y: rect.minY + 1.1 * unit, width: 5 * unit, height: 9 * unit),
                cornerSize: CGSize(width: 2.5 * unit, height: 2.5 * unit))
            path.move(to: CGPoint(x: rect.minX + 1.2 * unit, y: rect.minY + 8.4 * unit))
            path.addArc(center: CGPoint(x: rect.midX, y: rect.minY + 8.4 * unit), radius: 6.8 * unit,
                        startAngle: .degrees(180), endAngle: .degrees(0), clockwise: true)
        }
    }
}

/// Två streck, det undre kortare.
struct MenuSign: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
            path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.64, y: rect.maxY))
        }
    }
}

/// Knappen ger efter lite när man trycker.
struct Press: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.snappy(duration: 0.18), value: configuration.isPressed)
    }
}

private extension View {
    func roundButton() -> some View { frame(width: 44, height: 44).frost(Circle(), white: 0.3).contentShape(.circle) }
}

/// Samma plats för ny chatt och nytt projekt.
struct TopBar: View {
    @Bindable var chat: ChatModel

    private var news: Bool {
        chat.threads.contains { $0.unread > 0 && ($0.id != chat.open || chat.screen == .code) }
            || chat.companions.contains { $0.unreadCount > 0 && ($0.id != chat.open || chat.screen == .code) }
    }

    var body: some View {
        HStack {
            Button { chat.menuOpen = true } label: {
                MenuSign()
                    .stroke(Color.ink, style: StrokeStyle(lineWidth: 1.9, lineCap: .round))
                    .frame(width: 15, height: 7)
                    .roundButton()
            }
            .overlay(alignment: .topTrailing) {
                if news { Circle().fill(.white).frame(width: 10, height: 10).offset(x: -1, y: 1) }
            }
            .accessibilityLabel(news ? "Meny, något är oläst" : "Meny")
            Spacer(minLength: 8)
            if chat.screen == .code {
                Button {
                    if chat.code.selected == nil { chat.code.newProject() }
                    else { chat.code.back() }
                } label: {
                    Image(systemName: chat.code.selected == nil ? "folder.badge.plus" : "folder")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(Color.ink)
                        .roundButton()
                }
                .disabled(!chat.code.ready || chat.code.saving || (chat.code.loading && chat.code.selected == nil))
                .accessibilityLabel(chat.code.selected == nil ? "Nytt projekt" : "Alla projekt")
            } else if chat.threadsReady, (chat.open != nil || !chat.rows.isEmpty) {
                Button { chat.go(nil) } label: {
                    Image(systemName: "square.and.pencil")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(Color.ink)
                        .offset(y: -1)
                        .roundButton()
                }
                .accessibilityLabel("Ny chatt")
                .transition(.opacity)
            } else {
                Color.clear.frame(width: 44, height: 44)
            }
        }
        .overlay {
            if chat.screen == .chat, let bot = chat.activeBot {
                BotHeaderPill(bot: bot, expression: chat.activeBotExpression) {
                    chat.editingBot = bot
                }
            } else {
                Pills(choices: [(ChatModel.Screen.chat, "Chatt"), (.code, "Kod")], choice: $chat.screen)
            }
        }
        .buttonStyle(Press())
        .padding(.horizontal, 16)
        .animation(.smooth(duration: 0.25), value: chat.open == nil)
        .animation(.smooth(duration: 0.25), value: chat.screen)
    }
}

/// Förslag i en ny chatt. De skickas direkt.
struct Suggestions: View {
    let send: (String) -> Void
    private static let rows = [["Vad händer idag?", "Hur mår datorn?"], ["Hitta jobb nära mig"]]

    var body: some View {
        VStack(spacing: 8) {
            ForEach(Self.rows, id: \.self) { row in
                HStack(spacing: 8) {
                    ForEach(row, id: \.self) { text in
                        Button { send(text) } label: {
                            Text(text)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(Color.ink)
                                .padding(.horizontal, 16)
                                .frame(minHeight: 44)
                                .frost(Capsule(), white: 0.3)
                                .contentShape(.capsule)
                        }
                    }
                }
            }
        }
        .buttonStyle(Press())
        .padding(.bottom, 6)
    }
}

/// Kopiera, läs upp och gör om, under det senaste svaret.
struct AnswerActions: View {
    let row: ChatRow
    let busy: Bool
    let redo: () -> Void
    @State private var copied = false

    private var reading: Bool { Speaker.shared.row == row.id }

    var body: some View {
        HStack(spacing: 0) {
            Button(copied ? "Kopierat" : "Kopiera", systemImage: copied ? "checkmark" : "square.on.square") {
                UIPasteboard.general.string = RichText.plain(row.message.text)
                copied = true
            }
            .accessibilityLabel(copied ? "Kopierat" : "Kopiera")
            .disabled(row.message.text.isEmpty)
            Button(reading ? "Sluta läsa" : "Läs upp", systemImage: reading ? "stop.fill" : "speaker.wave.2") { Speaker.shared.toggle(row) }
                .accessibilityLabel(reading ? "Sluta läsa" : "Läs upp")
                .disabled(row.message.text.isEmpty)
            Button("Gör om svaret", systemImage: "arrow.clockwise", action: redo)
                .accessibilityLabel("Gör om svaret")
                .disabled(busy)
        }
        .labelStyle(Sign())
        .buttonStyle(Press())
        .sensoryFeedback(.success, trigger: copied) { _, now in now }
        .task(id: copied) {
            guard copied else { return }
            try? await Task.sleep(for: .seconds(1.6))
            copied = false
        }
        .padding(.leading, -12)
    }

    private struct Sign: LabelStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.icon
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.white)
                .contentTransition(.symbolEffect(.replace))
                .shadow(color: .black.opacity(0.35), radius: 3, y: 1)
                .frame(width: 44, height: 40)
                .contentShape(.rect)
        }
    }
}
