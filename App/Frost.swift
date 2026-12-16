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
        background { FrostSurface(shape: shape, white: white) }
    }
}

private struct FrostSurface<S: InsettableShape>: View {
    let shape: S
    let white: Double
    @Environment(\.accessibilityReduceTransparency) private var solid

    var body: some View {
        ZStack {
            if !solid { shape.fill(.ultraThinMaterial).environment(\.colorScheme, .light) }
            shape.fill(Color(red: 0.98, green: 0.984, blue: 0.992).opacity(solid ? 1 : white))
            shape.strokeBorder(.white.opacity(0.6), lineWidth: 0.5)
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

/// Tre massiva tecken. Ögonen och pratbubblans punkter är hål så att glaset syns igenom.
struct SectionSign: Shape {
    let section: ChatModel.Screen

    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width, rect.height) / 24
        let box = CGRect(x: rect.midX - 12 * scale, y: rect.midY - 12 * scale, width: 24 * scale, height: 24 * scale)
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: box.minX + x * scale, y: box.minY + y * scale)
        }
        var shape = Path()
        switch section {
        case .chat:
            shape.move(to: point(12, 2.2))
            shape.addCurve(to: point(23, 11.6), control1: point(18.5, 2.2), control2: point(23, 6.1))
            shape.addCurve(to: point(12, 21), control1: point(23, 17.1), control2: point(18.3, 21))
            shape.addQuadCurve(to: point(8.7, 20.6), control: point(10.3, 21))
            shape.addCurve(to: point(3.4, 22.1), control1: point(7.4, 21.5), control2: point(5.5, 22.2))
            shape.addQuadCurve(to: point(2.9, 21.1), control: point(2.4, 22))
            shape.addQuadCurve(to: point(4, 18.1), control: point(3.8, 19.7))
            shape.addCurve(to: point(1, 11.6), control1: point(2.1, 16.4), control2: point(1, 14.2))
            shape.addCurve(to: point(12, 2.2), control1: point(1, 6.1), control2: point(5.5, 2.2))
            shape.closeSubpath()
            for x: CGFloat in [7.3, 12, 16.7] {
                let center = point(x, 11.7)
                shape.addEllipse(in: CGRect(x: center.x - 1.35 * scale, y: center.y - 1.35 * scale,
                                            width: 2.7 * scale, height: 2.7 * scale))
            }
        case .code:
            shape.move(to: point(6.7, 6.7))
            shape.addLine(to: point(1.7, 12))
            shape.addLine(to: point(6.7, 17.3))
            shape.move(to: point(14.1, 3.7))
            shape.addLine(to: point(9.9, 20.3))
            shape.move(to: point(17.3, 6.7))
            shape.addLine(to: point(22.3, 12))
            shape.addLine(to: point(17.3, 17.3))
            return shape.strokedPath(StrokeStyle(lineWidth: 2.85 * scale, lineCap: .round, lineJoin: .round))
        case .bots:
            // Samma sex kulor som molnet på stranden är byggt av.
            for (x, y, radius): (CGFloat, CGFloat, CGFloat) in [(-0.069, -0.498, 0.502), (0.369, -0.3, 0.528), (0.433, 0.189, 0.541),
                                                              (0.043, 0.446, 0.558), (-0.352, 0.275, 0.549), (-0.455, -0.163, 0.525)] {
                let ball = CGRect(x: box.midX + (x - radius) * 11.5 * scale, y: box.midY + (y - radius) * 11.5 * scale,
                                  width: radius * 23 * scale, height: radius * 23 * scale)
                shape = shape.union(Path(ellipseIn: ball))
            }
            var eyes = Path()
            eyes.move(to: point(5.2, 10.95))
            eyes.addCurve(to: point(9.55, 10.65), control1: point(5.95, 9.35), control2: point(8.45, 9.15))
            eyes.move(to: point(14, 10.05))
            eyes.addCurve(to: point(18.35, 9.85), control1: point(14.85, 8.55), control2: point(17.25, 8.35))
            shape.addPath(eyes.strokedPath(StrokeStyle(lineWidth: 2.28 * scale, lineCap: .round)))
        }
        return shape
    }
}

private struct SectionSwitch: View {
    let chat: ChatModel
    @Namespace private var glass
    @State private var hovered: ChatModel.Screen?
    @Environment(\.accessibilityReduceMotion) private var still

    private var unread: Bool {
        chat.companions.contains { $0.unreadCount > 0 && ($0.id != chat.open || !chat.conversation) }
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(ChatModel.Screen.allCases, id: \.self) { tab in
                let selected = chat.screen == tab
                let notify = tab == .bots && unread
                Button {
                    withAnimation(still ? nil : .snappy(duration: 0.3)) { chat.select(tab) }
                } label: {
                    SectionSign(section: tab)
                        .fill(selected ? Color.white : Color.ink.opacity(0.82), style: FillStyle(eoFill: true))
                        .frame(width: tab == .code ? 24 : 21, height: tab == .code ? 24 : 21)
                        .frame(width: 54, height: 44)
                        .background {
                            if selected {
                                Capsule().fill(Color.ink).padding(.vertical, 2)
                                    .matchedGeometryEffect(id: "vald", in: glass)
                            }
                        }
                        .overlay(alignment: .topTrailing) {
                            if notify {
                                Circle().fill(selected ? .white : Color.ink)
                                    .frame(width: 6, height: 6).offset(x: -9, y: 8)
                            }
                        }
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .scaleEffect(hovered == tab && !still ? 1.13 : 1)
                .background {
                    if hovered == tab { Capsule().fill(.white.opacity(0.54)).shadow(color: .white, radius: 8) }
                }
                .dropDestination(for: AnswerTicket.self) { tickets, _ in
                    guard let ticket = tickets.first else { return false }
                    return chat.takeAlong(ticket, to: tab)
                } isTargeted: { target in
                    if target { hovered = tab; Haptics.tap() }
                    else if hovered == tab { hovered = nil }
                }
                .animation(still ? nil : .snappy(duration: 0.18), value: hovered)
                .accessibilityLabel(tab.title)
                .accessibilityValue(notify ? "Olästa svar" : "")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(.horizontal, 2)
        .frost(Capsule(), white: 0.3)
    }
}

struct TopBar: View {
    let chat: ChatModel
    @Environment(\.accessibilityReduceMotion) private var still

    private var news: Bool {
        chat.threads.contains { $0.unread > 0 && ($0.id != chat.open || !chat.conversation) }
    }

    @ViewBuilder private var leading: some View {
        if chat.screen == .bots && chat.botThread {
            Button { chat.backToBots() } label: {
                Image(systemName: "chevron.left").font(.body.weight(.semibold))
                    .foregroundStyle(Color.ink).roundButton()
            }
            .accessibilityLabel("Alla bottar")
        } else {
            Button { chat.menuOpen = true } label: {
                MenuSign()
                    .stroke(Color.ink, style: StrokeStyle(lineWidth: 1.9, lineCap: .round))
                    .frame(width: 15, height: 7)
                    .roundButton()
            }
            .overlay(alignment: .topTrailing) {
                if news { Circle().fill(.white).frame(width: 10, height: 10).overlay(Circle().stroke(Color.ink.opacity(0.45), lineWidth: 1)).offset(x: -1, y: 1) }
            }
            .accessibilityLabel(news ? "Meny, något är oläst" : "Meny")
        }
    }

    @ViewBuilder private var trailing: some View {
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
        } else if chat.botDirectory {
            Button { chat.creatingBot = true } label: {
                PlusSign().stroke(Color.ink, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .frame(width: 16, height: 16).roundButton()
            }
            .accessibilityLabel("Ny bot")
        } else if chat.screen == .bots, let bot = chat.activeBot {
            Button { chat.editingBot = bot } label: {
                Image(systemName: "slider.horizontal.3").font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Color.ink).roundButton()
            }
            .accessibilityLabel("Ändra \(bot.name)")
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
            Menu { SceneryOptions(chat: chat) } label: {
                Image(systemName: "mountain.2")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Color.ink).roundButton()
            }
            .accessibilityLabel("Byt utsikt")
            .accessibilityValue(chat.outlook.name)
        }
    }

    var body: some View {
        HStack {
            leading
            Spacer(minLength: 8)
            trailing
        }
        // I en bots chatt ligger figuren där flikarna annars är.
        .overlay { if !chat.botThread { SectionSwitch(chat: chat).transition(.opacity) } }
        .buttonStyle(Press())
        .padding(.horizontal, 16)
        .animation(still ? nil : .smooth(duration: 0.25), value: chat.open == nil)
        .animation(still ? nil : .smooth(duration: 0.25), value: chat.screen)
    }
}

struct SceneryOptions: View {
    let chat: ChatModel
    var body: some View {
        ForEach(Backdrop.allCases, id: \.self) { look in
            Button {
                Haptics.tap()
                chat.useOutlook(look)
            } label: {
                if look == chat.outlook { Label(look.name, systemImage: "checkmark") }
                else { Text(look.name) }
            }
        }
    }
}

/// Snabbfrågorna delar en rad och lämnar mer plats åt himlen.
struct Suggestions: View {
    let send: (String) -> Void
    var body: some View {
        HStack(spacing: 0) {
            item("Idag", "sun.max", "Vad händer idag?")
            item("Datorn", "desktopcomputer", "Hur mår datorn?")
            item("Jobb", "briefcase", "Hitta jobb nära mig")
        }
        .padding(.horizontal, 4)
        .frost(Capsule(), white: 0.26)
        .frame(maxWidth: 350)
    }

    private func item(_ label: String, _ symbol: String, _ question: String) -> some View {
        Button {
            Haptics.tap()
            send(question)
        } label: {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 14))
                Text(label).font(.footnote.weight(.medium)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .foregroundStyle(Color.ink)
            .contentShape(.rect)
        }
        .buttonStyle(Press())
        .accessibilityLabel(question)
    }
}

/// Kopiera, läs upp och gör om, under det senaste svaret.
struct AnswerActions: View {
    let chat: ChatModel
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
            if !row.message.text.isEmpty { TakeAlongButton(chat: chat, row: row) }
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
