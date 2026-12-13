import SwiftUI

/// Chatten ligger som ett kort ovanpå menyn och dras åt höger med fingret.
struct RootView: View {
    let chat: ChatModel
    @State private var drag: CGFloat = 0

    private static let spring = Animation.spring(duration: 0.42, bounce: 0.12)

    var body: some View {
        GeometryReader { space in
            let menu = min(330, space.size.width * 0.82)
            let x = min(menu, max(0, (chat.menuOpen ? menu : 0) + drag))
            let open = x / menu
            ZStack(alignment: .leading) {
                SideMenu(chat: chat)
                    .frame(width: menu)
                    .offset(x: (open - 1) * 60)
                    .opacity(0.2 + 0.8 * open)
                    .accessibilityHidden(!chat.menuOpen)
                ChatView(chat: chat)
                    .allowsHitTesting(open == 0)
                    .overlay {
                        Color.black.opacity(0.28 * open)
                            .ignoresSafeArea()
                            .allowsHitTesting(open > 0)
                            .onTapGesture { chat.menuOpen = false }
                            .accessibilityHidden(true)
                    }
                    .mask { RoundedRectangle(cornerRadius: 46 * min(1, open * 4), style: .continuous).ignoresSafeArea() }
                    .shadow(color: .black.opacity(0.35 * open), radius: 24)
                    .scaleEffect(1 - 0.05 * open, anchor: .leading)
                    .offset(x: x)
            }
            .animation(Self.spring, value: chat.menuOpen)
            .gesture(SidePan(open: chat.menuOpen, enabled: Voice.shared.state == .off) { drag = $0 } ended: { moved, speed in
                let target = (chat.menuOpen ? menu : 0) + moved + speed * 0.18
                withAnimation(Self.spring) {
                    chat.menuOpen = target > menu / 2
                    drag = 0
                }
            })
        }
        .background { Backdrop(chat: 1).overlay(.black.opacity(0.35)).ignoresSafeArea() }
        .sensoryFeedback(.selection, trigger: chat.menuOpen)
        .sensoryFeedback(.impact(weight: .medium), trigger: Voice.shared.state)
        .onOpenURL { chat.follow($0) }
        .accessibilityAction(named: chat.menuOpen ? "Stäng menyn" : "Visa chattar") { chat.menuOpen.toggle() }
    }
}

/// Ett svep i sidled. Lodräta drag lämnas direkt till chattens rullning.
struct SidePan: UIGestureRecognizerRepresentable {
    let open: Bool
    let enabled: Bool
    let changed: (CGFloat) -> Void
    let ended: (CGFloat, CGFloat) -> Void

    init(open: Bool, enabled: Bool, changed: @escaping (CGFloat) -> Void, ended: @escaping (CGFloat, CGFloat) -> Void) {
        self.open = open
        self.enabled = enabled
        self.changed = changed
        self.ended = ended
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var open = false
        var enabled = true

        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard enabled, let pan = recognizer as? UIPanGestureRecognizer else { return false }
            let speed = pan.velocity(in: pan.view)
            return abs(speed.x) > abs(speed.y) * 1.2 && (open ? speed.x < 0 : speed.x > 0)
        }

        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other is UIPanGestureRecognizer
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        context.coordinator.open = open
        context.coordinator.enabled = enabled
        return pan
    }

    func updateUIGestureRecognizer(_ recognizer: UIPanGestureRecognizer, context: Context) {
        context.coordinator.open = open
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

struct SideMenu: View {
    let chat: ChatModel
    @State private var renaming: ChatThread?
    @State private var title = ""
    @State private var deleting: ChatThread?

    /// Trådarna ligger under Idag, Igår och Tidigare.
    nonisolated static func sections(_ threads: [ChatThread], calendar: Calendar = .current) -> [(name: String, threads: [ChatThread])] {
        let groups = Dictionary(grouping: threads) { thread in
            calendar.isDateInToday(thread.date) ? 0 : calendar.isDateInYesterday(thread.date) ? 1 : 2
        }
        return ["Idag", "Igår", "Tidigare"].enumerated().compactMap { index, name in groups[index].map { (name: name, threads: $0) } }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 4) {
                Button { chat.go(nil) } label: {
                    Label("Ny chatt", systemImage: "square.and.pencil")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 20))
                .disabled(!chat.threadsReady)
                .opacity(chat.threadsReady ? 1 : 0.5)
                .padding(.bottom, 10)

                MenuRow(title: "Huvudchatten", unread: chat.mainUnread > 0, selected: chat.open == Server.main) { chat.go(Server.main) }

                if !chat.threadsReady {
                    Text("Egna chattar kommer när Butlern har uppdaterats.")
                        .font(.footnote)
                        .foregroundStyle(.white.opacity(0.75))
                        .padding(14)
                }
                ForEach(Self.sections(chat.threads), id: \.name) { section in
                    Text(section.name)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.white.opacity(0.7))
                        .padding(.horizontal, 14)
                        .padding(.top, 18)
                        .padding(.bottom, 2)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(section.threads) { thread in
                        MenuRow(title: thread.title, unread: thread.unread > 0 && chat.open != thread.id, selected: chat.open == thread.id) { chat.go(thread.id) }
                            .contextMenu {
                                Button("Byt namn", systemImage: "pencil") {
                                    title = thread.title
                                    renaming = thread
                                }
                                Button("Radera", systemImage: "trash", role: .destructive) { deleting = thread }
                            }
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .animation(.smooth(duration: 0.3), value: chat.threads)
        }
        .scrollIndicators(.hidden)
        .safeAreaInset(edge: .bottom) {
            // Appen måste förnyas varje vecka, så datumet ska gå att se.
            if let expires = Signing.expires {
                Text("Förnyas senast \(expires.formatted(.dateTime.weekday(.wide).day().month().hour().minute().locale(Locale(identifier: "sv_SE"))))")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.7))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 28)
            }
        }
        .foregroundStyle(.white)
        .alert("Byt namn", isPresented: Binding { renaming != nil } set: { if !$0 { renaming = nil } }, presenting: renaming) { thread in
            TextField("Namn", text: $title)
            Button("Avbryt", role: .cancel) {}
            Button("Spara") { chat.rename(thread, to: title) }
        }
        .alert("Radera chatten?", isPresented: Binding { deleting != nil } set: { if !$0 { deleting = nil } }, presenting: deleting) { thread in
            Button("Avbryt", role: .cancel) {}
            Button("Radera", role: .destructive) { chat.delete(thread) }
        } message: { thread in
            Text("\(thread.title) försvinner för alltid.")
        }
    }
}

private struct MenuRow: View {
    let title: String
    let unread: Bool
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Text(title)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if unread { Circle().fill(.white).frame(width: 8, height: 8).accessibilityLabel("Oläst") }
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 46)
            .background(.white.opacity(selected ? 0.18 : 0), in: .rect(cornerRadius: 16))
            .contentShape(.rect(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
