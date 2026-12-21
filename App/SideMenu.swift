import SwiftUI

/// Chatten ligger som ett kort ovanpå menyn och dras åt höger med fingret.
struct RootView: View {
    let chat: ChatModel
    @State private var drag: CGFloat = 0

    private static let spring = Animation.smooth(duration: 0.5)

    /// I en ny chatt, en tom botchatt med egen bakgrund och i röstläget är kameran uppe bland molnen. När något är skickat sjunker den ner.
    private var place: SkyScene.Place {
        if Voice.shared.inCall || Voice.shared.state == .listening { return .voice }
        if chat.screen == .code { return .code }
        if chat.onBeach { return .beach }
        if chat.open == nil && chat.chosenOutlook { return .chat }
        return (chat.open == nil || chat.activeBot != nil) && chat.rows.isEmpty ? .new : .chat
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
                    city: chat.conversation ? chat.city : nil,
                    menu: open,
                    typing: keyboard,
                    talking: chat.botThread,
                    work: chat.code.work,
                    thinking: chat.conversation && !chat.showOngoing && chat.busy,
                    splash: chat.botDirectory ? chat.splash : nil,
                    orkan: chat.conversation && chat.draft.invite.cavalry,
                    windPull: keyboard && chat.conversation ? chat.windPull : 0
                )).ignoresSafeArea()
                // Menyn och chatten sitter ihop och glider förbi som när kameran vrids åt sidan.
                SideMenu(chat: chat)
                    .frame(width: menu)
                    .offset(x: x - menu)
                    .opacity(open)
                    .accessibilityHidden(!chat.menuOpen)
                ChatView(chat: chat, keyboard: keyboard, keyboardLift: keyboardLift)
                    .allowsHitTesting(open == 0)
                    .opacity(1.0 - 0.5 * Double(open))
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
            .gesture(SidePan(open: chat.menuOpen, enabled: Voice.shared.state == .off && (chat.menuOpen || chat.screen == .chat), reserved: chat.windZone) { drag = $0 } ended: { moved, speed in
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
        // Molnens skuggor kompileras i förväg, så att Bottar öppnas utan hack.
        .task { await Task.detached(priority: .utility) { _ = FigureKit.shared }.value }
        .onOpenURL { chat.follow($0) }
        .sheet(isPresented: Binding(get: { chat.showCharm }, set: { chat.showCharm = $0 })) { CharmView() }
        .sheet(isPresented: Binding(get: { chat.showMemoryImport }, set: { chat.showMemoryImport = $0 })) { MemoryImportView() }
        .onAppear { if let url = LocalAlerts.takeLink() { chat.follow(url) } }
        .onReceive(NotificationCenter.default.publisher(for: .butlerOpenLink)) { _ in
            if let url = LocalAlerts.takeLink() { chat.follow(url) }
        }
        .accessibilityAction(named: chat.menuOpen ? "Stäng menyn" : "Visa menyn") { chat.menuOpen.toggle() }
    }
}

/// Ett svep i sidled. Lodräta drag lämnas direkt till chattens rullning.
struct SidePan: UIGestureRecognizerRepresentable {
    let open: Bool
    let enabled: Bool
    let reserved: WindZone
    let changed: (CGFloat) -> Void
    let ended: (CGFloat, CGFloat) -> Void

    init(open: Bool, enabled: Bool, reserved: WindZone, changed: @escaping (CGFloat) -> Void, ended: @escaping (CGFloat, CGFloat) -> Void) {
        self.open = open
        self.enabled = enabled
        self.reserved = reserved
        self.changed = changed
        self.ended = ended
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var open = false
        var enabled = true
        var reserved: WindZone?

        func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            let start = touch.location(in: recognizer.view?.window)
            return open || reserved?.contains(start) != true
        }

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
        context.coordinator.reserved = reserved
        return pan
    }

    func updateUIGestureRecognizer(_ recognizer: UIPanGestureRecognizer, context: Context) {
        context.coordinator.open = open
        context.coordinator.enabled = enabled
        context.coordinator.reserved = reserved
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
    @State private var searching = false
    @State private var query = ""
    @FocusState private var searchFocus: Bool

    nonisolated static func matches(_ thread: ChatThread, place: String, query: String) -> Bool {
        let haystack = [thread.title, thread.last ?? "", place].joined(separator: " ")
        return query.split(whereSeparator: \.isWhitespace).allSatisfy { haystack.localizedStandardContains(String($0)) }
    }

    private var filtered: [ChatThread] {
        guard searching, !query.isEmpty else { return chat.threads }
        return chat.threads.filter { Self.matches($0, place: chat.backdrop(of: $0.id).name, query: query) }
    }

    private func closeSearch() {
        searchFocus = false
        searching = false
        query = ""
    }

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
            ScrollView {
                chats
                    .padding(.horizontal, 14)
                    .padding(.top, 16)
                    .padding(.bottom, 20)
            }
            .scrollDismissesKeyboard(.interactively)
            .scrollIndicators(.hidden)
            .onChange(of: chat.menuOpen) { if !chat.menuOpen { closeSearch() } }
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 14)
                    Color.black
                }
                .ignoresSafeArea(edges: .bottom)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if chat.noticesLost {
                Label("Notiserna når inte fram. Öppna webbversionen av Butlern på hemskärmen, så slås de på igen.", systemImage: "bell.slash")
                    .font(.footnote)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 28)
                    .accessibilityIdentifier("notiser-borta")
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

    private var shortcuts: some View {
        HStack(spacing: 8) {
            if searching {
                HStack(spacing: 9) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.white.opacity(0.7))
                    TextField("Sök i chattar", text: $query)
                        .focused($searchFocus)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .submitLabel(.search)
                        .accessibilityLabel("Sök i rubrik, senaste text och plats")
                        .accessibilityIdentifier("chattsok")
                        .onAppear { searchFocus = true }
                    Button { closeSearch() } label: {
                        Image(systemName: "xmark").font(.footnote.weight(.semibold))
                            .frame(width: 44, height: 48)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Stäng sökningen")
                }
                .tint(.white)
                .padding(.leading, 14)
                .glassEffect(.regular, in: .rect(cornerRadius: 20))
            } else {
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
                Button { chat.showCharm = true } label: {
                    Image(systemName: "applewatch").font(.body.weight(.medium))
                        .frame(width: 44, height: 48)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel("Klocka och charm")
                Button { chat.showMemoryImport = true } label: {
                    Image(systemName: "brain").font(.body.weight(.medium))
                        .frame(width: 44, height: 48)
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel("Importera minnen")
                if !chat.threads.isEmpty {
                    Button { searching = true } label: {
                        Image(systemName: "magnifyingglass").font(.body.weight(.medium))
                            .frame(width: 48, height: 48)
                            .contentShape(.circle)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .accessibilityLabel("Sök i chattar")
                }
            }
        }
        .padding(.bottom, 10)
    }

    private var chats: some View {
        let threads = filtered
        return LazyVStack(alignment: .leading, spacing: 4) {
            shortcuts
            if searching && threads.isEmpty {
                Text("Inga chattar hittades")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.75))
                    .padding(14)
            }

            if !chat.threadsReady {
                Text("Egna chattar kommer när Butlern har uppdaterats.")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.75))
                    .padding(14)
            }
            ForEach(Self.sections(threads), id: \.name) { section in
                Text(section.name)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.white.opacity(0.7))
                    .padding(.horizontal, 14)
                    .padding(.top, 18)
                    .padding(.bottom, 2)
                    .accessibilityAddTraits(.isHeader)
                ForEach(section.threads) { thread in
                    MenuRow(title: thread.title, place: chat.backdrop(of: thread.id).name, unread: thread.unread > 0 && chat.open != thread.id, selected: chat.open == thread.id, pinned: thread.isPinned) { chat.go(thread.id) }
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
