import SwiftUI

/// Chatten ligger som ett kort ovanpå menyn och dras åt höger med fingret.
struct RootView: View {
    let chat: ChatModel
    @State private var drag: CGFloat = 0

    private static let spring = Animation.smooth(duration: 0.5)

    /// I en ny chatt och i röstläget är kameran uppe bland molnen. När något är skickat sjunker den ner.
    private var place: SkyScene.Place {
        if Voice.shared.inCall || Voice.shared.state == .listening { return .voice }
        if chat.screen == .code { return .code }
        return chat.open == nil && chat.rows.isEmpty ? .new : .chat
    }

    var body: some View {
        GeometryReader { space in
            let menu = min(330, space.size.width * 0.82)
            let x = min(menu, max(0, (chat.menuOpen ? menu : 0) + drag))
            let open = x / menu
            let bottomInset = space.safeAreaInsets.bottom
            let keyboard = bottomInset > 100
            let keyboardLift = ComposerInsets.progress(bottomInset: bottomInset)
            ZStack(alignment: .leading) {
                SkyView(scene: SkyScene(
                    place: place,
                    city: chat.screen == .code ? nil : chat.city,
                    menu: open,
                    typing: keyboard,
                    working: chat.screen == .code && chat.code.working,
                    thinking: chat.screen == .chat && !chat.showOngoing && chat.busy
                )).ignoresSafeArea()
                // Menyn och chatten sitter ihop och glider förbi som när kameran vrids åt sidan.
                SideMenu(chat: chat)
                    .frame(width: menu)
                    .offset(x: x - menu)
                    .opacity(open)
                    .accessibilityHidden(!chat.menuOpen)
                ChatView(chat: chat, keyboard: keyboard, keyboardLift: keyboardLift)
                    .allowsHitTesting(open == 0)
                    .opacity(1 - 0.5 * open)
                    .accessibilityHidden(chat.menuOpen)
                    .overlay {
                        Color.clear
                            .contentShape(.rect)
                            .ignoresSafeArea()
                            .allowsHitTesting(open > 0)
                            .onTapGesture { chat.menuOpen = false }
                            .accessibilityHidden(true)
                    }
                    .offset(x: x)
            }
            .animation(Self.spring, value: chat.menuOpen)
            .gesture(SidePan(open: chat.menuOpen, enabled: Voice.shared.state == .off && (chat.menuOpen || chat.screen == .chat)) { drag = $0 } ended: { moved, speed in
                let target = (chat.menuOpen ? menu : 0) + moved + speed * 0.18
                withAnimation(Self.spring) {
                    chat.menuOpen = target > menu / 2
                    drag = 0
                }
            })
        }
        .sensoryFeedback(.selection, trigger: chat.menuOpen)
        .sensoryFeedback(.impact(weight: .medium), trigger: Voice.shared.state)
        .onChange(of: chat.code.working) { if chat.code.working { Haptics.ignite() } }
        .onOpenURL { chat.follow($0) }
        .onReceive(NotificationCenter.default.publisher(for: .butlerOpenLink)) { note in
            if let url = note.object as? URL { chat.follow(url) }
        }
        .accessibilityAction(named: chat.menuOpen ? "Stäng menyn" : "Visa menyn") { chat.menuOpen.toggle() }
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
    private enum Tab { case chats, routines }
    let chat: ChatModel
    @State private var tab = Tab.chats
    @State private var renaming: ChatThread?
    @State private var title = ""
    @State private var deleting: ChatThread?
    @State private var resettingMain = false

    /// Fästa chattar ligger först, sedan Idag, Igår och Tidigare.
    nonisolated static func sections(_ threads: [ChatThread], calendar: Calendar = .current) -> [(name: String, threads: [ChatThread])] {
        var result: [(name: String, threads: [ChatThread])] = []
        let pinned = threads.filter(\.isPinned)
        if !pinned.isEmpty { result.append((name: "Fästa", threads: pinned)) }
        let rest = threads.filter { !$0.isPinned }
        let groups = Dictionary(grouping: rest) { thread in
            calendar.isDateInToday(thread.date) ? 0 : calendar.isDateInYesterday(thread.date) ? 1 : 2
        }
        result += ["Idag", "Igår", "Tidigare"].enumerated().compactMap { index, name in groups[index].map { (name: name, threads: $0) } }
        return result
    }

    var body: some View {
        VStack(spacing: 0) {
            Pills(choices: [(Tab.chats, "Chattar"), (.routines, "Rutiner")], choice: $tab, wide: true)
                .accessibilityElement(children: chat.menuOpen ? .contain : .ignore)
                .accessibilityHidden(!chat.menuOpen)
                .padding(.horizontal, 14)
                .padding(.top, 4)
            ScrollView {
                Group { if tab == .chats { chats } else { RoutinesView(chat: chat) } }
                    .padding(.horizontal, 14)
                    .padding(.top, 16)
                    .padding(.bottom, 20)
            }
            .id(tab)
            .scrollIndicators(.hidden)
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 14)
                    Color.black
                }
                .ignoresSafeArea(edges: .bottom)
            }
        }
        .task(id: chat.menuOpen && tab == .routines ? chat.routineVersion : nil) {
            if chat.menuOpen && tab == .routines { await chat.routines.load(from: chat.server) }
        }
        .task(id: chat.menuOpen && tab == .chats) {
            if chat.menuOpen && tab == .chats { await chat.ongoing.load(from: chat.server) }
        }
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
        .alert("Återställ huvudchatten?", isPresented: $resettingMain) {
            Button("Avbryt", role: .cancel) {}
            Button("Återställ", role: .destructive) { chat.resetMain() }
        } message: {
            Text("Meddelandena i huvudchatten rensas. Dina sparade minnen, rutiner och andra chattar ligger kvar.")
        }
    }

    private var chats: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                chat.menuOpen = false
                chat.showOngoing = true
            } label: {
                HStack {
                    Label("Pågår", systemImage: "clock.arrow.circlepath")
                    Spacer()
                    let waiting = chat.ongoing.snapshot?.cards?.filter { $0.state == .waiting }.count ?? 0
                    if waiting > 0 {
                        Text("\(waiting) väntar").font(.caption.weight(.medium))
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(.white.opacity(0.18), in: .capsule)
                    } else if chat.ongoing.runningCount > 0 {
                        Text("\(chat.ongoing.runningCount)").font(.caption.bold())
                    }
                    Image(systemName: "chevron.right").font(.caption.bold()).accessibilityHidden(true)
                }
                .font(.body.weight(.medium))
                .padding(.horizontal, 16)
                .frame(minHeight: 48)
                .contentShape(.rect)
            }
            .accessibilityLabel("Pågår")
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 20))
            .padding(.bottom, 4)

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
                .contextMenu {
                    Button("Återställ huvudchatten", systemImage: "arrow.counterclockwise", role: .destructive) {
                        resettingMain = true
                    }
                    .disabled(chat.busy && chat.open == Server.main)
                }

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
                    MenuRow(title: thread.title, place: chat.city(of: thread.id).name, unread: thread.unread > 0 && chat.open != thread.id, selected: chat.open == thread.id, pinned: thread.isPinned) { chat.go(thread.id) }
                        .contextMenu {
                            Button(thread.isPinned ? "Sluta fästa" : "Fäst", systemImage: thread.isPinned ? "pin.slash" : "pin") {
                                chat.togglePin(thread)
                            }
                            Button("Byt namn", systemImage: "pencil") {
                                title = thread.title
                                renaming = thread
                            }
                            Button("Radera", systemImage: "trash", role: .destructive) { deleting = thread }
                        }
                }
            }
        }
        .shadow(color: .black.opacity(0.3), radius: 5)
        .animation(.smooth(duration: 0.3), value: chat.threads)
    }
}

private struct MenuRow: View {
    let title: String
    var place: String?
    let unread: Bool
    let selected: Bool
    var pinned = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).lineLimit(1)
                    if let place { Text(place).font(.footnote).foregroundStyle(.white.opacity(0.8)) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if pinned {
                    Image(systemName: "pin.fill")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.75))
                        .accessibilityHidden(true)
                }
                if unread { Circle().fill(.white).frame(width: 8, height: 8).accessibilityLabel("Oläst") }
            }
            .padding(.horizontal, 14)
            .frame(minHeight: place == nil ? 46 : 54)
            .background(.white.opacity(selected ? 0.18 : 0), in: .rect(cornerRadius: 16))
            .contentShape(.rect(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
