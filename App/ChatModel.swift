import Foundation
import Observation
import SwiftUI
import WidgetKit

/// Ber iOS om några sekunder till, så att något som är på väg hinner fram när appen sveps bort.
@MainActor
final class Errand {
    private var id = UIBackgroundTaskIdentifier.invalid

    init() {
        id = UIApplication.shared.beginBackgroundTask(withName: "skicka") { [weak self] in
            MainActor.assumeIsolated { self?.end() }
        }
    }

    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}

/// Bara i minnet. Bildläsning och diktering hör till samma utkast även efter ett chattbyte.
@MainActor @Observable
final class ChatDraft {
    var text = ""
    var photos: [Photo] = []
    var importing = false
    var dictating = false
    var invite = CouncilInvite()
    var hasContent: Bool { !text.isEmpty || !photos.isEmpty || importing || dictating || invite.active }

    func append(_ words: String) {
        text += (text.isEmpty || text.last?.isWhitespace == true ? "" : " ") + words
    }
}

@MainActor @Observable
final class ChatModel {
    enum Screen: Int, Hashable, CaseIterable {
        case chat, code, bots
        var title: String {
            switch self {
            case .chat: "Chatt"
            case .code: "Kod"
            case .bots: "Bottar"
            }
        }
    }

    private(set) var server: Server?
    var problem: String?
    let demo: Bool
    /// Den förra fliken avgör åt vilket håll innehållet glider.
    private(set) var previousScreen = Screen.chat
    var screen = Screen.chat {
        didSet { if oldValue != screen { previousScreen = oldValue } }
    }
    private(set) var botThread = false
    private var returnChat: String?
    var creatingBot = false
    var splash: Beach.Splash?
    let windZone = WindZone()
    var windPull = 0.0

    /// En favorit följer med mellan besöken. Tar aldrig över när boten arbetar eller har något nytt.
    private(set) var beachActivities: [String: BeachActivity] = [:]

    func beachActivity(_ activity: BeachActivity?, for id: String) {
        guard beachActivities[id] != activity else { return }
        beachActivities[id] = activity
        if !demo { UserDefaults.standard.set(beachActivities.mapValues(\.rawValue), forKey: "strandval") }
    }

    /// Första boten håller i samtalet. Bjud aldrig in andra till ett redan skrivet utkast.
    func gather(_ party: Beach.Party) -> Bool {
        guard party.ready, let host = party.ids.first,
              party.ids.allSatisfy({ id in companions.contains { $0.id == id } }),
              drafts[host]?.hasContent != true, !(open == host && draft.hasContent) else { return false }
        go(host, asBot: true)
        draft.invite = CouncilInvite(bots: Array(party.ids.dropFirst()))
        return true
    }
    var botDirectory: Bool { screen == .bots && !botThread }
    var conversation: Bool { screen == .chat || (screen == .bots && botThread) }

    func select(_ tab: Screen) {
        if tab == .chat, botThread {
            go(returnChat)
        } else if tab == .bots, screen == .bots, botThread {
            backToBots()
        } else {
            screen = tab
        }
    }

    /// En bot har sitt eget samtal. Den vanliga chatten finns kvar när man lämnar det.
    func backToBots() {
        if botThread { go(returnChat) }
        screen = .bots
    }
    var passage: Passage?

    func insertPassage(_ text: String, into target: String?) -> Bool {
        let before = target == open ? draft.text : drafts[target ?? ""]?.text ?? ""
        let next = Passage.append(text, to: before)
        guard next.utf16.count <= 8000 else { return false }
        let isBot = companions.contains { $0.id == target }
        go(target, asBot: isBot)
        draft.text = next
        return true
    }

    var showOngoing = false
    /// Provskärmen för Bluetooth-charmen (`butlern://charm`).
    var showCharm = false
    var showMemoryImport = false
    let code = CodeWorkspace()

    // Chatten som är öppen
    /// En tråds id, eller nil för en ny chatt som inte har något meddelande än.
    private(set) var open: String? = nil
    /// Räknas upp när Max byter chatt, så att svar till en chatt han har lämnat inte hamnar i fel chatt.
    private(set) var visit = 0
    private(set) var rows: [ChatRow] = []
    private static let pageSize = 80
    private var olderChats: Set<String> = []
    private(set) var loadingEarlier = false
    var hasEarlier: Bool { self.open.map { olderChats.contains($0) } ?? false }
    private(set) var draft = ChatDraft()
    @ObservationIgnored private var drafts: [String: ChatDraft] = [:]
    @ObservationIgnored private var recentChats: [String] = []
    private var clearing: Set<String> = []
    private(set) var working = false
    /// Vad Butlern gör just nu, om han har sagt det.
    private(set) var doing: String?
    /// Raden som stararna ska landa på.
    private(set) var landing: ChatRow.ID?
    /// Raden som just lyfte från skrivfältet.
    private(set) var flying: ChatRow.ID?
    /// Var orden stod på skärmen om Max pratade in meddelandet.
    private(set) var spoken: CGRect?
    private(set) var creating = false
    /// Nivån i en ny chatt: den som Max valde senast.
    private var fresh = ChatLevel.vind
    /// Nivån i det som är öppet. Nil i den gamla huvudchatten, där Butlern väljer själv.
    var level: ChatLevel? {
        guard let open else { return fresh }
        if botThread { return activeBot.map { $0.level ?? .vind } }
        return threads.first { $0.id == open }?.level
    }

    /// Mejl som Max har ändrat men inte skickat än.
    private(set) var edits: [Card.ID: Mail] = [:]
    let routines = RoutineList()
    private(set) var routineVersion = 0
    let ongoing = OngoingList()

    // Bakgrunder (himmel och hav + de fem städerna)
    private var backdrops: [String: Backdrop] = (UserDefaults.standard.dictionary(forKey: "städer") as? [String: String] ?? [:]).compactMapValues(Backdrop.init)
    private var nextBackdrop = Backdrop.sky
    var outlook: Backdrop { self.open.map { backdrop(of: $0) } ?? nextBackdrop }
    private(set) var chosenOutlook = false

    func useOutlook(_ value: Backdrop) {
        if let open { keep(value, for: open) }
        else { nextBackdrop = value; chosenOutlook = true }
    }
    func backdrop(of thread: String) -> Backdrop { backdrops[thread] ?? (bots.contains { $0.id == thread } ? .sky : Backdrop.of(thread)) }
    /// Bottarna bor på stranden. En bot som fått en stad som bakgrund visar den i stället.
    var onBeach: Bool { screen == .bots && (!botThread || city == nil) }
    /// Staden i den öppna chatten, eller nil när bakgrunden är himmel och hav.
    var city: City? { outlook.city }

    /// Väljer den bakgrund som det var längst sedan Max fick, inklusive Himmel & hav.
    static func pickNextBackdrop(after recent: [Backdrop], excluding current: Backdrop? = nil) -> Backdrop {
        let candidates = Backdrop.allCases.filter { $0 != current }
        let pool = candidates.isEmpty ? Backdrop.allCases : candidates
        return pool.max { (recent.firstIndex(of: $0) ?? .max) < (recent.firstIndex(of: $1) ?? .max) } ?? .sky
    }

    // Sidomenyn
    var menuOpen = false
    private(set) var threads: [ChatThread] = []
    private(set) var bots: [BotProfile] = [] {
        didSet { if bots != oldValue { shelve() } }
    }

    /// Ger widgeten bottarnas namn, form och olästmarkering.
    private func shelve() {
        let shelf = bots.filter { !$0.isMainButler }.map {
            ShelfBot(id: $0.id, name: $0.name, shape: $0.botShape.rawValue, news: $0.unreadCount > 0)
        }
        if !demo && BotShelf.save(shelf) { WidgetCenter.shared.reloadTimelines(ofKind: BotShelf.kind) }
    }
    private(set) var meetings: [String: CouncilMeeting] = [:]
    private var meetingVersion = 0
    var meeting: CouncilMeeting? { self.open.flatMap { meetings[$0] } }
    var beachMeetings: [BeachMeeting] {
        meetings.keys.sorted().compactMap { id in
            guard let meeting = meetings[id] else { return nil }
            let ids = meeting.members.compactMap(\.bot)
            guard ids.count >= 2 else { return nil }
            return BeachMeeting(id: id, bots: ids, meeting: meeting)
        }
    }

    func stopCouncil(_ id: String) {
        guard let server, meetings[id] != nil else { return }
        Task {
            do { try await server.stopCouncil(id) }
            catch { show(error) }
        }
    }

    var editingBot: BotProfile?
    /// Boten vars uppdrag visas.
    var dutiesOf: BotProfile?
    private let levelWrites = LevelWrites()
    @ObservationIgnored private var moodExpiry: [String: Task<Void, Never>] = [:]
    private(set) var botMoods: [String: String] = [:]
    /// Falskt så länge servern är för gammal för trådar.
    private(set) var threadsReady = true
    /// Servern skickar notiser men telefonen visar dem inte.
    private(set) var noticesLost = false
    private var cache: [String: [ChatRow]] = [:]

    var companions: [BotProfile] { bots.filter { !$0.isMainButler } }
    var activeBot: BotProfile? { self.open.flatMap { id in companions.first { $0.id == id } } }
    var activeBotExpression: BotExpression {
        if working { return .thinking }
        return activeBot.map { expression(of: $0) } ?? .idle
    }
    func expression(of bot: BotProfile) -> BotExpression {
        if working, botThread, bot.id == self.open { return .thinking }
        return BotExpression.from(state: bot.stateName, mood: botMoods[bot.id])
    }
    /// Spontan öppningsrad som Butlern skrev först i en ny chatt, innan Max har svarat.
    private(set) var pendingOpener: String?
    /// Nya chattar som ännu inte fått en automatisk rubrik när Max lämnar dem.
    @ObservationIgnored private var freshThreads: Set<String> = []
    @ObservationIgnored private var menuReload: Task<Void, Never>?
    @ObservationIgnored private var ongoingReload: Task<Void, Never>?
    @ObservationIgnored private var openerTask: Task<Void, Never>?
    @ObservationIgnored private var initialOpenerTried = false
    /// Räknas upp när något händer i den öppna chatten, så att en hämtning som hann bli gammal görs om.
    @ObservationIgnored private var heard = 0

    // Appens läge
    private var visible = false
    private(set) var openedAt = Date.distantPast
    /// Sant medan ön är igång och iOS låter appen köra i bakgrunden.
    private(set) var holding = false
    private var began = Date.now

    var paired: Bool { server != nil || demo }
    var busy: Bool { working || creating || (sending && !demo) || clearing.contains(open ?? "") }
    private var sending: Bool { rows.last?.delivery == .sending }

    init(demo: Bool = false) {
        self.demo = demo
        if !demo { fresh = .latest }
        if !demo {
            let saved = UserDefaults.standard.dictionary(forKey: "strandval") as? [String: Int]
            beachActivities = saved?.compactMapValues(BeachActivity.init(rawValue:)) ?? [:]
            server = Keychain.load()
            // Nycklar från äldre versioner gick bara att läsa med upplåst telefon. Sparas om så att de får den nya regeln.
            if let server { Keychain.save(server) }
            // Ett samtal sparas i den egna chatt som är öppen, annars skapar servern en ny chatt.
            Voice.shared.chatForCall = { [weak self] in
                guard let self, let open = self.open, self.threads.contains(where: { $0.id == open }) else { return nil }
                return open
            }
            Voice.shared.onCallSavedChat = { [weak self] id, openChat in
                guard let self else { return }
                Task {
                    await self.reloadMenu()
                    if openChat { self.go(id) }
                }
            }
        }
    }

    // MARK: Anslutning

    /// Startade iOS appen innan telefonen hade låsts upp efter en omstart gick nyckeln inte att läsa då.
    func wake() {
        if server == nil, !demo { server = Keychain.load() }
    }

    func pair(_ link: String) async {
        guard let candidate = Server(link: link) else {
            problem = "Det där är inte länken från Butlern. Skriv /app till honom och kopiera hela länken."
            return
        }
        do {
            let found = try await candidate.threads()
            guard Keychain.save(candidate) else {
                problem = "Telefonen kunde inte spara anslutningen. Lås upp den och försök igen."
                return
            }
            threads = found
            threadsReady = true
            problem = nil
            server = candidate
        } catch { show(error) }
    }

    /// Följer servern så länge appen syns och ansluter igen om det bryts.
    func follow() async {
        guard let server, !demo else { return }
        while !Task.isCancelled {
            do {
                let lines = try await server.events()
                guard !Task.isCancelled, self.server == server else { return }
                try await refresh()
                await reloadMenu()
                if !initialOpenerTried {
                    initialOpenerTried = true
                    if open == nil, rows.isEmpty { requestOpener() }
                }
                if menuOpen { routineVersion += 1 }
                if showOngoing { reloadOngoingSoon() }
                if screen == .code { code.reloadSoon(from: server) }
                problem = nil
                for try await line in lines {
                    guard !Task.isCancelled, self.server == server else { return }
                    guard let event = ServerEvent(line: line) else { continue }
                    handle(event)
                    if event.type == "ongoing" { reloadOngoingSoon() }
                    if event.type == "code", screen == .code || holding { code.reloadSoon(from: server) }
                    if event.type == "threads" || event.type == "bots" || event.type == "message" {
                        let read = reading && event.message?.role == "assistant" && event.bot == open
                        reloadMenuSoon(read: read ? open : nil)
                    }
                }
            } catch {
                guard !Task.isCancelled, self.server == server else { return }
                show(error)
                if self.server == nil { return }
            }
            try? await Task.sleep(for: .seconds(2))
        }
    }

    func stayPresent() async {
        while !Task.isCancelled {
            await server?.present(true)
            try? await Task.sleep(for: .seconds(45))
        }
    }

    func became(_ phase: ScenePhase) {
        switch phase {
        case .active:
            if !visible { openedAt = .now }
            visible = true
            LocalAlerts.clearDelivered()
            // Svar som kom medan appen låg i bakgrunden ses först nu.
            if holding, reading, let server, let open { Task { await server.markRead(open) } }
            Island.shared.clear()
        case .inactive:
            // Skickas meddelandet fortfarande har servern inget att svara på än. Då startar väntan i deliver.
            if visible, working || sending, let open {
                Island.shared.start(chat: open, doing: doing, since: began, server: working ? server : nil, title: activeBot?.name)
            } else if visible, let project = code.activeProject {
                let since = project.updated > 0 ? Date(timeIntervalSince1970: project.updated / 1000) : .now
                Island.shared.start(chat: project.id, doing: project.status, since: since, server: server, title: project.title, kind: "code")
            }
        case .background:
            visible = false
            leaveCurrentThreadForAutoTitle()
            if working || sending {
                holding = true
                Island.shared.carry { [weak self] in self?.doing } expired: { [weak self] in self?.holding = false }
            } else if code.activeProject != nil {
                holding = true
                Island.shared.carry { [weak self] in self?.code.activeProject?.status } expired: { [weak self] in self?.holding = false }
            }
            guard let server else { return }
            let errand = Errand()
            Task {
                await server.present(false)
                errand.end()
            }
        @unknown default: break
        }
    }

    /// Max tryckte på ön, en widget, Kontrollcenter eller en notis.
    func follow(_ link: URL) {
        guard link.scheme == "butlern", let host = link.host() else { return }
        switch host {
        case "open":
            menuOpen = false
            showOngoing = false
            select(.chat)
        case "beach":
            menuOpen = false
            showOngoing = false
            backToBots()
        case "voice":
            menuOpen = false
            showOngoing = false
            select(.chat)
            if !Voice.shared.inCall { Voice.shared.startCall() }
        case "ongoing":
            leaveCurrentThreadForAutoTitle()
            menuOpen = false
            select(.chat)
            showOngoing = true
        case "charm":
            menuOpen = false
            showCharm = true
        case "chat", "bot":
            guard link.pathComponents.count == 2,
                  link.lastPathComponent.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }) else { return }
            let id = link.lastPathComponent
            go(id, asBot: id != Server.main && !id.hasPrefix("trad_"))
        case "code":
            guard link.pathComponents.count == 2,
                  link.lastPathComponent.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }) else { return }
            leaveCurrentThreadForAutoTitle()
            menuOpen = false
            showOngoing = false
            screen = .code
            let id = link.lastPathComponent
            Task { await code.openById(id, at: server) }
        default: break
        }
    }

    /// Ber servern sätta en kort, passande rubrik när Max lämnar en nyskapad chatt.
    func leaveCurrentThreadForAutoTitle() {
        guard let current = open, current != Server.main, freshThreads.remove(current) != nil, let server, !demo else { return }
        Task { await server.autoTitle(current) }
    }

    /// Hämtar den öppna chatten och vad Butlern gör i den.
    private func refresh() async throws {
        guard let server, let open else { return }
        let here = visit
        do {
            var messages: [Message] = []
            var knownThrough = 0
            var turn: (String?, String?) = (nil, nil)
            for _ in 0..<3 {
                let before = heard
                knownThrough = rows.last(where: { $0.delivery == .sent })?.message.id ?? 0
                messages = try await server.messages(open, limit: Self.pageSize + 1)
                guard here == visit, self.server == server, !Task.isCancelled else { return }
                if open == Server.main {
                    let status = try await server.mainStatus()
                    turn = (status?.turn, status?.doing)
                } else if open.hasPrefix("trad_") {
                    let thread = try await server.threads().first { $0.id == open }
                    turn = (thread?.turn, thread?.doing)
                } else {
                    let bot = try await server.bots().first { $0.id == open }
                    turn = (bot?.turn, bot?.doing)
                }
                guard here == visit, self.server == server, !Task.isCancelled else { return }
                if before == heard { break }
            }
            latest(messages, knownThrough: knownThrough)
            // Är sista raden ett svar så är turen klar, även om läget hann hämtas strax innan.
            if rows.last?.mine == true, turn.0 == "dots" || turn.0 == "work" {
                landing = nil
                working = true
                doing = turn.1 ?? (turn.0 == "work" ? "Jobbar på det" : nil)
            } else { rest() }
            if reading { await server.markRead(open) }
        } catch ServerError.missing {
            // Tråden raderades på ett annat ställe.
            if here == visit {
                if botThread { backToBots() } else { go(nil) }
            }
        }
    }

    /// Händelserna från servern får aldrig vänta på menyn, då kommer svaret för sent på dåligt nät.
    private func reloadMenuSoon(read: String?) {
        guard let server else { return }
        let marked = read.map { chat in Task { await server.markRead(chat) } }
        menuReload?.cancel()
        menuReload = Task {
            await marked?.value
            try? await Task.sleep(for: .milliseconds(200))
            if !Task.isCancelled { await reloadMenu() }
        }
    }

    private var reading: Bool { visible && conversation && !showOngoing && !Voice.shared.inCall }

    func markVisibleChat() {
        guard reading, let open, !demo else { return }
        reloadMenuSoon(read: open)
    }

    func reloadMenu() async {
        guard let server else { return }
        let version = meetingVersion
        let levels = levelWrites.version
        async let incoming = server.threads()
        if var fetchedBots = try? await server.bots(), !Task.isCancelled, self.server == server {
            for i in fetchedBots.indices {
                let id = fetchedBots[i].id
                if levelWrites.keepLocal(.chat(id), since: levels), let current = bots.first(where: { $0.id == id }) {
                    fetchedBots[i].level = current.level
                }
                if levelWrites.keepLocal(.schedule(id), since: levels), let current = bots.first(where: { $0.id == id }) {
                    fetchedBots[i].scheduleLevel = current.scheduleLevel
                }
            }
            bots = fetchedBots
            if version == meetingVersion { for bot in bots { meetings[bot.id] = bot.meeting } }
        }
        do {
            var list = try await incoming
            guard !Task.isCancelled, self.server == server else { return }
            for i in list.indices {
                let id = list[i].id
                if levelWrites.keepLocal(.chat(id), since: levels), let current = threads.first(where: { $0.id == id }) {
                    list[i].level = current.level
                }
            }
            threads = list
            if version == meetingVersion {
                for thread in list { meetings[thread.id] = thread.meeting }
                let known = Set(list.map(\.id) + bots.map(\.id))
                meetings = meetings.filter { known.contains($0.key) }
            }
            threadsReady = true
        } catch ServerError.missing { if self.server == server { threadsReady = false } } catch {}
        if let lost = try? await server.noticesLost(), !Task.isCancelled, self.server == server { noticesLost = lost }
    }

    /// Byter direkt i appen och tillbaka om servern säger nej.
    func setNotices(_ mode: NoticeMode, for id: String) async -> String? {
        guard let index = bots.firstIndex(where: { $0.id == id }) else { return nil }
        let before = bots[index].notices
        guard mode != before else { return nil }
        bots[index].notices = mode
        guard !demo else { return nil }
        guard let server else { return "Inte ansluten till servern." }
        do {
            try await server.setNotices(id, mode)
            return nil
        } catch {
            if let index = bots.firstIndex(where: { $0.id == id }), bots[index].notices == mode { bots[index].notices = before }
            return "Det gick inte att ändra just nu."
        }
    }

    private func reloadOngoingSoon() {
        guard let server, showOngoing || menuOpen else { return }
        ongoingReload?.cancel()
        ongoingReload = Task {
            try? await Task.sleep(for: .milliseconds(150))
            if !Task.isCancelled, showOngoing || menuOpen { await ongoing.load(from: server) }
        }
    }

    /// Ett uttryck hör till svaret. En blinkning ska inte hålla kvar boten hela kvällen.
    private func mood(_ value: String?, for id: String) {
        moodExpiry.removeValue(forKey: id)?.cancel()
        botMoods[id] = value
        guard value != nil else { return }
        moodExpiry[id] = Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled, let self else { return }
            self.botMoods[id] = nil
            self.moodExpiry[id] = nil
        }
    }

    func handle(_ event: ServerEvent) {
        if event.type == "meeting", let id = event.bot {
            meetingVersion += 1
            meetings[id] = event.meeting
            if id == open, let meeting = event.meeting, working { doing = meeting.current }
            return
        }
        if event.type == "routines" { routineVersion += 1; return }
        if event.type == "mood", let bot = event.bot, let mood = event.mood {
            self.mood(mood, for: bot)
            return
        }
        if event.type == "state", event.turn == "dots", let bot = event.bot { mood(nil, for: bot) }
        if let card = event.card { return put(card) }
        guard let open, event.bot == open else { return }
        if event.type != "doing" { heard += 1 }
        switch event.type {
        case "message":
            if let message = event.message { receive(message, quiet: event.quiet == true) }
        case "reaction":
            if let id = event.id, let index = rows.firstIndex(where: { $0.message.id == id }) { rows[index].message.reaction = event.reaction }
        case "state":
            switch event.turn {
            case "dots":
                landing = nil
                working = true
                doing = nil
                began = .now
            case "work":
                // Svaret kan redan ha kommit, då ska flocken inte lyfta igen.
                guard landing == nil else { return }
                working = true
                doing = event.doing ?? doing ?? "Jobbar på det"
            default: rest()
            }
        case "doing":
            if working, let text = event.text { doing = text }
        default: break
        }
    }

    private func receive(_ message: Message, quiet: Bool = false) {
        guard !rows.contains(where: { $0.delivery == .sent && $0.message.id == message.id }) else { return }
        if message.role == "user", let index = rows.firstIndex(where: { $0.delivery != .sent && $0.matches(message) }) {
            rows[index].message = message
            rows[index].delivery = .sent
            return
        }
        let row = ChatRow(message)
        if message.role == "assistant" {
            if activeBot != nil, botMoods[message.bot] == nil { mood("happy", for: message.bot) }
            if working, conversation, !showOngoing, !Voice.shared.inCall { landing = row.id }
            if visible { Haptics.landed() }
            if !visible, !demo, !quiet { Island.shared.answer(message.text.isEmpty ? "Du fick en bild" : RichText.plain(message.text), for: target(message.bot)) }
            rest()
        }
        rows.append(row)
    }

    /// Behåll inlästa sidor vid återanslutning om historiken fortfarande hänger ihop.
    func latest(_ messages: [Message], knownThrough: Int) {
        guard let open else { return }
        let recent = Array(messages.suffix(Self.pageSize))
        var previous: [ChatRow] = []
        if messages.count > Self.pageSize {
            if let first = recent.first, let overlap = rows.firstIndex(where: { $0.message.id == first.id }) {
                previous = rows.prefix(overlap).filter { $0.delivery == .sent && $0.message.id > 0 }
            }
            if previous.isEmpty { olderChats.insert(open) }
        } else {
            olderChats.remove(open)
        }
        merge(recent, previous: previous, knownThrough: knownThrough)
    }

    func loadEarlier() async -> ChatRow.ID? {
        guard hasEarlier, !loadingEarlier, let server, let open,
              let first = rows.first, first.message.id > 0 else { return nil }
        let here = visit
        loadingEarlier = true
        defer { if here == visit { loadingEarlier = false } }
        do {
            let page = try await server.messages(open, limit: Self.pageSize + 1, before: first.message.id)
            guard here == visit, self.server == server, !Task.isCancelled, rows.first?.id == first.id else { return nil }
            return prepend(page) ? first.id : nil
        } catch {
            if here == visit, self.server == server, !Task.isCancelled { show(error) }
            return nil
        }
    }

    func prepend(_ page: [Message]) -> Bool {
        guard let open, let first = rows.first?.message.id else { return false }
        // En äldre server kan ha ignorerat gränsen. Visa aldrig samma meddelanden två gånger.
        let earlier = page.filter { $0.bot == open && $0.id < first }
        if earlier.count <= Self.pageSize { olderChats.remove(open) }
        guard !earlier.isEmpty else { return false }
        rows.insert(contentsOf: earlier.suffix(Self.pageSize).map { ChatRow($0) }, at: 0)
        return true
    }

    /// Byter till serverns meddelanden utan att rader som redan syns får nya nycklar.
    func merge(_ messages: [Message], previous: [ChatRow] = [], knownThrough: Int = 0) {
        let newest = messages.last?.id ?? 0
        var waiting = rows.filter { $0.delivery != .sent }
        // Det som kom medan listan hämtades är nyare än listan och ska vara kvar.
        let arrived = rows.filter { $0.delivery == .sent && $0.message.id > max(newest, knownThrough) }
        let known = Dictionary(rows.filter { $0.delivery == .sent && $0.message.id > 0 }.map { ($0.message.id, $0) }, uniquingKeysWith: { first, _ in first })
        var openerRow = rows.first { $0.isOpener && $0.message.id < 0 }
        let saved = messages.map { message -> ChatRow in
            var row: ChatRow
            if let old = known[message.id] {
                row = old
            } else if message.role == "assistant", let opener = openerRow, opener.message.text == message.text {
                row = opener
                openerRow = nil
            } else if message.role == "user", let index = waiting.firstIndex(where: { $0.matches(message) }) {
                row = waiting.remove(at: index)
                row.delivery = .sent
            } else {
                return ChatRow(message)
            }
            row.message = message
            return row
        }
        rows = previous + saved + arrived + waiting
    }

    // MARK: Chattar

    /// Öppnar en tråd, eller börjar en ny chatt när chat är nil.
    func go(_ chat: String?, asBot: Bool = false) {
        menuOpen = false
        showOngoing = false
        let openingBot = chat.map { id in asBot || companions.contains { $0.id == id } } ?? false
        if openingBot && !botThread { returnChat = open }
        if !openingBot { returnChat = nil }
        botThread = openingBot
        screen = openingBot ? .bots : .chat
        guard chat == nil || chat != open else { return }
        leaveCurrentThreadForAutoTitle()
        openerTask?.cancel()
        openerTask = nil
        pendingOpener = nil
        let departing = open ?? ""
        if draft.hasContent || (openingBot && open == nil) || (open == nil && rows.contains(where: { $0.delivery != .sent })) {
            drafts[departing] = draft
        } else {
            drafts[departing] = nil
        }
        if let open {
            cache[open] = rows.map { row in
                guard row.delivery == .sent, row.message.files?.isEmpty == false, !row.picked.isEmpty else { return row }
                var saved = row
                saved.picked = []
                return saved
            }
            recentChats.removeAll { $0 == open }
            recentChats.append(open)
            // Släpp äldre bilder och meddelanden. Osända rader och utkast får alltid ligga kvar.
            while recentChats.count > 8 {
                let old = recentChats.removeFirst()
                if cache[old]?.allSatisfy({ $0.delivery == .sent }) == true { cache[old] = nil }
            }
        } else if drafts[""] != nil {
            cache[""] = rows
        }
        visit += 1
        open = chat
        loadingEarlier = false
        let restored = drafts.removeValue(forKey: chat ?? "")
        draft = restored ?? ChatDraft()
        rows = cache.removeValue(forKey: chat ?? "") ?? []
        landing = nil
        flying = nil
        spoken = nil
        creating = chat == nil && sending
        problem = nil
        rest()
        if chat == nil, restored != nil {
            pendingOpener = rows.first(where: { $0.isOpener })?.message.text
        } else if chat == nil {
            if !demo { fresh = .latest }
            // En ny chatt får bakgrunden (himmel & hav eller en stad) som det är längst sedan han fick.
            let recent = threads.map { backdrop(of: $0.id) }
            chosenOutlook = false
            nextBackdrop = Self.pickNextBackdrop(after: recent, excluding: nextBackdrop)
            requestOpener()
        }
        guard chat != nil, !demo else { return }
        Task {
            do {
                try await refresh()
                await reloadMenu()
            } catch { show(error) }
        }
    }

    /// Låter Butlern ibland skriva först när en helt ny chatt öppnas.
    func requestOpener() {
        openerTask?.cancel()
        openerTask = nil
        pendingOpener = nil
        guard open == nil, rows.isEmpty, !draft.hasContent, let server, !demo else { return }
        let here = visit
        openerTask = Task {
            guard let text = try? await server.opener(), !Task.isCancelled else { return }
            guard here == visit, open == nil, rows.isEmpty else { return }
            applyOpener(text)
        }
    }

    /// Visar Butlerns öppningsrad i en ny chatt utan att skapa någon skräpchatt på servern än.
    func applyOpener(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, open == nil, rows.isEmpty, !draft.hasContent else { return }
        pendingOpener = trimmed
        let row = ChatRow(opener: trimmed)
        if visible {
            landing = row.id
            Haptics.landed()
        }
        rows = [row]
    }

    private func keep(_ backdrop: Backdrop, for thread: String) {
        backdrops[thread] = backdrop
        if !demo { UserDefaults.standard.set(backdrops.mapValues(\.rawValue), forKey: "städer") }
    }

    func setBackdrop(_ backdrop: Backdrop, for id: String) {
        keep(backdrop, for: id)
    }

    func saveBot(_ draft: BotDraft, existing: BotProfile?) async -> String? {
        guard draft.valid else { return draft.validationNote ?? "Kontrollera fälten." }
        if demo {
            let id = existing?.id ?? "bot-\(UUID().uuidString.prefix(6))"
            let saved = BotProfile(
                id: id, name: draft.cleanName, shape: draft.shape.rawValue, persona: draft.cleanPersona,
                level: draft.level, scheduleLevel: draft.scheduleLevel
            )
            if let index = bots.firstIndex(where: { $0.id == id }) { bots[index] = saved }
            else { bots.append(saved) }
            keep(draft.backdrop, for: id)
            if existing == nil { go(id, asBot: true) }
            return nil
        }
        guard let server else { return "Inte ansluten till servern." }
        do {
            let saved: BotProfile
            if let existing {
                _ = await levelWrites.saving(.chat(existing.id))?.value
                _ = await levelWrites.saving(.schedule(existing.id))?.value
                guard self.server == server else { return "Anslutningen har ändrats." }
                saved = try await server.updateBot(existing.id, draft.body())
            } else {
                saved = try await server.createBot(draft.body())
            }
            guard self.server == server else { return "Anslutningen har ändrats." }
            keep(draft.backdrop, for: saved.id)
            if let index = bots.firstIndex(where: { $0.id == saved.id }) { bots[index] = saved }
            else { bots.append(saved) }
            await reloadMenu()
            guard self.server == server else { return "Anslutningen har ändrats." }
            if existing == nil { go(saved.id, asBot: true) }
            return nil
        } catch ServerError.refused(let reason) {
            return reason
        } catch {
            return "Det gick inte att spara boten just nu."
        }
    }

    /// Det Max får veta innan han tar bort en bot.
    func farewell(_ bot: BotProfile) -> String {
        var words = "\(bot.name) och hela samtalet försvinner för alltid."
        guard let all = routines.all else { return words + " Det boten sköter stängs av eller tas bort." }
        let duties = all.filter { $0.bot == bot.id }
        let built = duties.filter { !$0.mine && $0.on == true }.map(\.text), own = duties.filter(\.mine).map(\.text)
        if !built.isEmpty { words += " Det här stängs av: \(built.formatted(.list(type: .and).locale(Routine.swedish)))." }
        if !own.isEmpty { words += " Det här tas bort: \(own.formatted(.list(type: .and).locale(Routine.swedish)))." }
        return words
    }

    /// Byter nivå i det som är öppet. Samma nivå används i nästa nya chatt.
    func choose(_ level: ChatLevel) {
        guard level != self.level else { return }
        guard let open else {
            fresh = level
            if !demo { ChatLevel.latest = level }
            return
        }
        let isBot = botThread
        let key = LevelWrites.Key.chat(open)
        let before = self.level
        if isBot {
            guard let index = bots.firstIndex(where: { $0.id == open }) else { return }
            if bots[index].scheduleLevel == nil {
                let schedule = bots[index].effectiveScheduleLevel
                bots[index].scheduleLevel = schedule
            }
            bots[index].level = level
        } else {
            guard let index = threads.firstIndex(where: { $0.id == open }) else { return }
            threads[index].level = level
            if !demo { ChatLevel.latest = level }
        }
        guard let server else { return }
        levelWrites.save(level, for: key, from: before) { next in
            if isBot { _ = try await server.updateBot(open, ["level": next.rawValue]) }
            else { _ = try await server.setLevel(open, next) }
        } failed: { [weak self] saved, error in
            guard let self, self.server == server else { return }
            if isBot {
                if let index = self.bots.firstIndex(where: { $0.id == open }) { self.bots[index].level = saved }
            } else if let index = self.threads.firstIndex(where: { $0.id == open }) {
                self.threads[index].level = saved
            }
            if self.open == open { self.show(error) }
        }
    }

    /// En schemanivå sparas för sig, även om chattens nivå också håller på att ändras.
    func setScheduleLevel(_ level: ChatLevel, for botId: String) async -> String? {
        guard let index = bots.firstIndex(where: { $0.id == botId }) else { return nil }
        guard demo || server != nil else { return "Inte ansluten till servern." }
        let before = bots[index].scheduleLevel
        bots[index].scheduleLevel = level
        guard let server else { return nil }
        let task = levelWrites.save(level, for: .schedule(botId), from: before) { next in
            let updated = try await server.updateBot(botId, ["scheduleLevel": next.rawValue])
            guard updated.scheduleLevel == next else { throw ServerError.missing }
        } failed: { [weak self] saved, _ in
            guard let self, self.server == server,
                  let index = self.bots.firstIndex(where: { $0.id == botId }) else { return }
            self.bots[index].scheduleLevel = saved
        }
        let ok = await task.value
        return ok ? nil : "Nivån för scheman gick inte att spara just nu."
    }

    /// Notisen får botens namn som rubrik.
    private func target(_ chat: String) -> ReplyTarget {
        var target = ReplyTarget(chat: chat)
        if let bot = companions.first(where: { $0.id == chat }) { target.title = bot.name }
        return target
    }

    func resetBot(_ bot: BotProfile) {
        Haptics.warning()
        clearChat(bot.id, reset: true, isBot: true)
    }

    func deleteBot(_ bot: BotProfile) {
        clearChat(bot.id, reset: false, isBot: true)
    }

    func rename(_ thread: ChatThread, to title: String) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, let index = threads.firstIndex(where: { $0.id == thread.id }) else { return }
        freshThreads.remove(thread.id)
        threads[index].title = String(title.prefix(60))
        guard let server else { return }
        Task {
            do { try await server.rename(thread.id, to: String(title.prefix(60))) } catch { show(error) }
            await reloadMenu()
        }
    }

    func togglePin(_ thread: ChatThread) {
        guard let index = threads.firstIndex(where: { $0.id == thread.id }) else { return }
        let next = !thread.isPinned
        threads[index].pinned = next
        Haptics.tap()
        guard let server else { return }
        Task {
            do { try await server.setPinned(thread.id, pinned: next) } catch { show(error) }
            await reloadMenu()
        }
    }

    func delete(_ thread: ChatThread) {
        clearChat(thread.id, reset: false, isBot: false)
    }

    /// Behåll allt på telefonen om rensningen nekas eller anslutningen bryts.
    private func clearChat(_ id: String, reset: Bool, isBot: Bool) {
        guard !clearing.contains(id) else { return }
        guard let server else {
            if demo { cleared(id, reset: reset) }
            return
        }
        clearing.insert(id)
        Task {
            defer { clearing.remove(id) }
            do {
                if reset { try await server.resetBot(id) }
                else if isBot { try await server.deleteBot(id) }
                else { try await server.delete(id) }
                guard self.server == server else { return }
                cleared(id, reset: reset)
            } catch ServerError.missing {
                if !reset, self.server == server { cleared(id, reset: false) }
                else if self.server == server { show(ServerError.missing) }
            } catch {
                guard self.server == server else { return }
                show(error)
            }
            await reloadMenu()
        }
    }

    private func cleared(_ id: String, reset: Bool) {
        mood(nil, for: id)
        olderChats.remove(id)
        freshThreads.remove(id)
        if !reset {
            if returnChat == id { returnChat = nil }
            threads.removeAll { $0.id == id }
            bots.removeAll { $0.id == id }
            beachActivity(nil, for: id)
            backdrops[id] = nil
            if !demo { UserDefaults.standard.set(backdrops.mapValues(\.rawValue), forKey: "städer") }
        }
        if open == id {
            if reset {
                visit += 1
                loadingEarlier = false
                rows = []
                draft = ChatDraft()
                landing = nil
                flying = nil
                spoken = nil
                problem = nil
                rest()
            } else {
                let menu = menuOpen
                if botThread { backToBots() } else { go(nil) }
                menuOpen = menu
            }
        }
        drafts[id] = nil
        cache[id] = nil
        recentChats.removeAll { $0 == id }
    }

    // MARK: Meddelanden

    /// Om en annan chatt öppnades eller ett svar pågår får orden vänta i rätt skrivfält.
    func sendDictation(_ words: String, into destination: ChatDraft?, spoken: CGRect?) -> Bool {
        let target = destination ?? draft
        guard target === draft, conversation, !busy, target.text.isEmpty, target.photos.isEmpty,
              !target.importing, words.utf16.count <= 8000 else {
            target.append(words)
            return false
        }
        send(words, spoken: spoken, invite: target.invite)
        return true
    }

    func send(_ text: String, photos: [Photo] = [], spoken: CGRect? = nil, invite: CouncilInvite = CouncilInvite()) {
        guard demo || !busy else { return }
        if !demo { LocalAlerts.prepare() }
        var row = ChatRow(draft: text, picked: photos)
        if invite.active {
            row.invite = invite
            draft.invite = CouncilInvite()
        }
        flying = row.id
        self.spoken = spoken
        rows.append(row)
        deliver(row)
    }

    func retry(_ row: ChatRow) {
        guard !busy, change(row.id, { $0.delivery = .sending }) else { return }
        deliver(row)
    }

    private func deliver(_ row: ChatRow) {
        guard let server else { return }
        openerTask?.cancel()
        openerTask = nil
        let chat = open
        let savingLevel = chat.flatMap { levelWrites.saving(.chat($0)) }
        let original = draft
        let choice = fresh
        let background = nextBackdrop
        let openerText = chat == nil ? pendingOpener : nil
        if chat == nil { creating = true }
        began = .now
        // Max kan svepa bort appen direkt. Meddelandet ska hinna iväg ändå.
        let errand = Errand()
        Task {
            defer { errand.end() }
            do {
                if let savingLevel, !(await savingLevel.value) {
                    throw ServerError.refused("Nivån gick inte att spara. Kontrollera valet och försök igen.")
                }
                guard self.server == server else { return }
                var files: [String] = []
                for (index, photo) in row.picked.enumerated() {
                    // Redan uppladdad om förra försöket dog på vägen.
                    if let file = photo.file { files.append(file); continue }
                    guard let data = photo.data else { continue }
                    let file = try await server.upload(data)
                    files.append(file)
                    change(row.id) { $0.picked[index].file = file }
                }
                guard self.server == server else { return }
                if let chat {
                    try await server.send(row.message.text, files: files, key: row.id, to: chat, invite: row.invite)
                    if !visible, self.server == server { AnswerWaiter.shared.wait(for: target(chat), on: server) }
                    // Servern kan redan ha tagit emot meddelandet när liveflödet tappar kontakten.
                    if draft === original, rows.contains(where: { $0.id == row.id && $0.delivery == .sending }) {
                        try? await Task.sleep(for: .milliseconds(500))
                        if draft === original, self.server == server, rows.contains(where: { $0.id == row.id && $0.delivery == .sending }) {
                            try? await refresh()
                        }
                    }
                } else {
                    let thread = try await server.create(choice, text: row.message.text, files: files, key: row.id, opener: openerText, invite: row.invite)
                    guard self.server == server else { return }
                    if !visible { AnswerWaiter.shared.wait(for: ReplyTarget(chat: thread.id), on: server) }
                    errand.end()
                    keep(background, for: thread.id)
                    if draft === original {
                        freshThreads.insert(thread.id)
                        creating = false
                        pendingOpener = nil
                        if !threads.contains(where: { $0.id == thread.id }) { threads.insert(thread, at: 0) }
                        open = thread.id
                        let here = visit
                        // Chatten finns på servern nu. Bubblan ska inte fastna för att nätet dog precis efteråt.
                        while here == visit, self.server != nil {
                            do { try await refresh(); break } catch { show(error) }
                            try? await Task.sleep(for: .seconds(2))
                        }
                    } else if drafts[""] === original {
                        drafts[""] = nil
                        cache[""] = nil
                        if original.hasContent { drafts[thread.id] = original }
                        if botThread, returnChat == nil { returnChat = thread.id }
                        await server.autoTitle(thread.id)
                    }
                    await reloadMenu()
                }
                if draft === original, self.server == server { problem = nil }
            } catch {
                guard self.server == server else { return }
                if draft === original { creating = false }
                change(row.id) { if $0.delivery == .sending { $0.delivery = .failed } }
                if draft === original {
                    if case ServerError.missing = error, row.invite != nil { problem = "Samarbete kräver en nyare version av Butlern." }
                    else { show(error) }
                }
            }
        }
    }

    /// Ändrar en rad i den öppna chatten eller i en som Max har lämnat.
    @discardableResult
    private func change(_ id: ChatRow.ID, _ edit: (inout ChatRow) -> Void) -> Bool {
        if let index = rows.firstIndex(where: { $0.id == id }) { edit(&rows[index]); return true }
        for (chat, saved) in cache {
            if let index = saved.firstIndex(where: { $0.id == id }) { edit(&cache[chat]![index]); return true }
        }
        return false
    }

    /// Samma emoji en gång till tar bort den.
    func react(_ emoji: String, to row: ChatRow) {
        guard row.delivery == .sent, let open else { return }
        let before = row.message.reaction
        let after = before == emoji ? nil : emoji
        change(row.id) { $0.message.reaction = after }
        guard let server else { return }
        Task {
            do { try await server.react(after, to: row.message.id, in: open) } catch {
                change(row.id) { $0.message.reaction = before }
                if case ServerError.missing = error { problem = "Reaktioner fungerar när Butlern har uppdaterats." } else { show(error) }
            }
        }
    }

    // MARK: Kort

    /// Mejlet som det ser ut på kortet just nu, med Maxs egna ändringar.
    func mail(on card: Card) -> Mail? { edits[card.id] ?? card.mail }
    func edit(_ card: Card, to mail: Mail) {
        guard card.state == .waiting else { return }
        edits[card.id] = mail
    }

    func answer(_ card: Card, yes: Bool) {
        guard card.state == .waiting else { return }
        let mail = yes ? mail(on: card) : nil
        var next = card
        next.state = demo ? (yes ? .done : .no) : .running
        next.mail = mail ?? card.mail
        put(next)
        guard let server else { return }
        let errand = Errand()
        Task {
            defer { errand.end() }
            do {
                put(try await server.answer(card.id, yes: yes, mail: mail))
                edits[card.id] = nil
                problem = nil
            } catch {
                // Svaret kan ha kommit bort på vägen fast det är gjort. Servern vet, och den gör aldrig samma sak två gånger.
                put(card)
                try? await refresh()
                if case ServerError.missing = error { problem = "Kortet finns inte längre." } else { show(error) }
            }
        }
    }

    private func put(_ card: Card) {
        heard += 1
        if card.state != .waiting, card.state != .running { edits[card.id] = nil }
        func swap(_ rows: inout [ChatRow]) {
            for row in rows.indices {
                if let index = rows[row].message.cards?.firstIndex(where: { $0.id == card.id }) { rows[row].message.cards?[index] = card }
            }
        }
        swap(&rows)
        for chat in cache.keys { swap(&cache[chat]!) }
        ongoing.put(card)
    }

    func landed(_ id: ChatRow.ID) {
        if landing == id { landing = nil }
    }

    private func rest() {
        working = false
        doing = nil
    }

    func unpair() {
        Keychain.save(nil)
        server = nil
        levelWrites.cancelAll()
        visit += 1
        menuReload?.cancel()
        ongoingReload?.cancel()
        creating = false
        holding = false
        flying = nil
        spoken = nil
        draft = ChatDraft()
        drafts = [:]
        recentChats = []
        olderChats.removeAll()
        loadingEarlier = false
        clearing.removeAll()
        openerTask?.cancel()
        openerTask = nil
        initialOpenerTried = false
        pendingOpener = nil
        open = nil
        rows = []
        cache = [:]
        edits = [:]
        freshThreads = []
        routines.clear()
        ongoing.clear()
        showOngoing = false
        showMemoryImport = false
        code.clear()
        chosenOutlook = false
        nextBackdrop = .sky
        splash = nil
        beachActivities = [:]
        if !demo { UserDefaults.standard.removeObject(forKey: "strandval") }
        passage = nil
        Pictures.shared.clear()
        Island.shared.clear()
        Voice.shared.cancel()
        Voice.shared.leftover = nil
        screen = .chat
        returnChat = nil
        botThread = false
        creatingBot = false
        threads = []
        bots = []
        if !demo, BotShelf.save([]) { WidgetCenter.shared.reloadTimelines(ofKind: BotShelf.kind) }
        for task in moodExpiry.values { task.cancel() }
        moodExpiry.removeAll()
        botMoods = [:]
        meetings = [:]
        meetingVersion += 1
        editingBot = nil
        dutiesOf = nil
        landing = nil
        menuOpen = false
        rest()
    }

    private func show(_ error: Error) {
        switch error {
        case ServerError.login:
            unpair()
            problem = "Länken gäller inte längre. Skriv /app till Butlern och klistra in den nya."
        case ServerError.refused(let reason): problem = reason
        case ServerError.missing: problem = "Det där finns inte på servern längre."
        default: problem = "Når inte Butlern. Är Tailscale på?"
        }
    }

    // MARK: Demo

    /// Ett påhittat samtal, så att bygget kan filma rörelserna utan server.
    func playDemo() async {
        guard demo, rows.isEmpty else { return }
        if open == nil { open = Server.main }
        if ProcessInfo.processInfo.arguments.contains("-bottar") {
            let names = ["Nova", "Atlas", "Mio", "Vera", "Otis", "Loppan"]
            let shapes: [BotShape] = [.cloud, .drop, .lighthouse, .shell, .dog, .star]
            let topics = ["Nyheter och din morgonrapport", "Jobb som passar dig", "Håller koll på servern", "Läser mejlen", "Påminner om hundens mat", "Letar fynd på Blocket och Tradera"]
            bots = names.indices.map { index in
                BotProfile(id: names[index].lowercased(), name: names[index], shape: shapes[index].rawValue,
                           persona: topics[index], level: .vind, about: topics[index], state: "idle", unread: 0, notices: .direct)
            }
            bots[3].state = "sleep"
            bots[5].state = "notify"
            bots[5].unread = 1
            bots[5].last = BotLast(text: "Jag kollade Tradera också. Där finns en skärm för 1 150 kr.", ts: 1, role: "assistant")
            threads = [
                ChatThread(id: "trad_1", title: "Rom i mars", level: .vind, updated: 1, unread: 0, turn: nil, doing: nil),
                ChatThread(id: "trad_2", title: "Matteprovet", level: .storm, updated: 2, unread: 0, turn: nil, doing: nil),
            ]
        }
        if ProcessInfo.processInfo.arguments.contains("-bot") {
            go("loppan", asBot: true)
            merge([
                Message(id: 1, bot: "loppan", role: "user", text: "Kolla efter en begagnad skärm på Blocket, högst 1 500 kr"),
                Message(id: 2, bot: "loppan", role: "assistant", text: "Det är tunt på Blocket i dag. Två skärmar, och båda är för dyra. Så jag kollade Tradera också."),
                Message(id: 3, bot: "loppan", role: "assistant", text: "Där finns en på 27 tum för 1 150 kr. Den slutar på torsdag.", replies: ["Kolla båda framöver", "Bara Blocket"]),
            ])
            return
        }
        if ProcessInfo.processInfo.arguments.contains("-lang") {
            // En chatt som är längre än skärmen och kommer en stund efter starten, som från servern.
            if ProcessInfo.processInfo.arguments.contains("-trad") { go("a") }
            try? await Task.sleep(for: .seconds(0.8))
            let sample: [Message] = (1...22).map { i in
                let role = i % 2 == 1 ? "user" : "assistant"
                let text = i == 22 ? "Sista svaret i chatten." : (i % 2 == 1 ? "Fråga nummer \(i)" : "Svar nummer \(i), och det är lite längre så att det tar två rader på skärmen.")
                return Message(id: i, bot: Server.main, role: role, text: text)
            }
            merge(sample)
            if ProcessInfo.processInfo.arguments.contains("-pagar") {
                follow(URL(string: "butlern://ongoing")!)
            }
            guard ProcessInfo.processInfo.arguments.contains("-langsvar") else { return }
            try? await Task.sleep(for: .seconds(2))
            for json in [#"{"type":"state","bot":"butlern","turn":"dots"}"#,
                         "{\"type\":\"message\",\"bot\":\"butlern\",\"message\":{\"id\":23,\"bot\":\"butlern\",\"role\":\"assistant\",\"text\":\"Början på svaret. "
                             + String(repeating: "Det här svaret är mycket längre än skärmen och ska läsas uppifrån. ", count: 30) + "\"}}"] {
                if let event = ServerEvent(line: "data: " + json) { handle(event) }
                try? await Task.sleep(for: .seconds(2))
            }
            return
        }
        if ProcessInfo.processInfo.arguments.contains("-bilder") {
            // Bilder, länkar och listor, som bygget fotograferar.
            merge([
                Message(id: 1, bot: Server.main, role: "user", text: "Vart borde vi åka i mars?"),
                Message(id: 2, bot: Server.main, role: "assistant",
                        text: "Två helger passar i kalendern:\n- **Rom** 5 till 8 mars, billigast\n- **Paris** 12 till 14 mars, närmast\nFlygen finns på https://www.sas.se.",
                        files: ["demo/rom", "demo/paris"]),
            ])
            return
        }
        if ProcessInfo.processInfo.arguments.contains("-kod") {
            merge([
                Message(id: 1, bot: Server.main, role: "user", text: "Visa ett litet exempel på Swift och en länk"),
                Message(id: 2, bot: Server.main, role: "assistant",
                        text: "Här är en kort funktion:\n```swift\nfunc hej(_ namn: String) -> String {\n    \"Hej \\(namn)!\"\n}\n```\nMer finns på https://www.swift.org/documentation/."),
            ])
            return
        }
        if ProcessInfo.processInfo.arguments.contains("-kort") {
            merge([
                Message(id: 1, bot: Server.main, role: "user", text: "Svara Kim att jag kan på lördag"),
                Message(id: 2, bot: Server.main, role: "assistant", text: "Så här skulle jag skriva. Inget skickas förrän du trycker.", cards: [
                    Card(id: 1, title: "Mejl till Kim", text: "", state: .waiting,
                         mail: Mail(to: "kim@example.com", subject: "Lördag passar bra", body: "Hej Kim!\nLördag funkar fint för mig. Ska vi säga klockan två vid stationen?")),
                    Card(id: 2, title: "Påminn om lördag", text: "Jag säger till på lördag klockan 13.", state: .waiting),
                ]),
            ])
            return
        }
        func wait(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
        func event(_ json: String) { if let event = ServerEvent(line: "data: " + json) { handle(event) } }
        let now = Date.now.timeIntervalSince1970 * 1000
        func thread(_ id: String, _ title: String, _ level: ChatLevel, _ days: Double, unread: Int = 0) -> ChatThread {
            ChatThread(id: id, title: title, level: level, updated: now - days * 86_400_000, unread: unread, turn: nil, doing: nil)
        }
        threads = [
            thread("a", "Plugga inför matteprovet", .storm, 0, unread: 1), thread("b", "Rom i mars", .vind, 0),
            thread("c", "Nytt cv till sommarjobbet", .vind, 1), thread("d", "Gitarr: byta mellan G och C", .bris, 6),
        ]
        merge([
            Message(id: 1, bot: Server.main, role: "user", text: "När börjar jag imorgon?"),
            Message(id: 2, bot: Server.main, role: "assistant", text: "08:05 med engelska. Du är ledig från lunch.", reaction: "❤️"),
        ])
        await wait(3)
        send("Vi behöver semester. Rom i mars?")
        await wait(0.4)
        event(#"{"type":"message","bot":"butlern","message":{"id":3,"bot":"butlern","role":"user","text":"Vi behöver semester. Rom i mars?"}}"#)
        await wait(0.3)
        event(#"{"type":"state","bot":"butlern","turn":"dots"}"#)
        await wait(2.5)
        event(#"{"type":"doing","bot":"butlern","text":"Öppnar kalendern"}"#)
        await wait(4)
        event(#"{"type":"message","bot":"butlern","message":{"id":4,"bot":"butlern","role":"assistant","text":"Vecka 10 är tom i kalendern. Direktflyg fredag till måndag finns, och det brukar vara runt 16 grader. Ska jag leta hotell nära Trastevere?"}}"#)
        event(#"{"type":"state","bot":"butlern","turn":null}"#)
        await wait(3)
        menuOpen = true
        await wait(3)
        go(nil)
        await wait(2)
        choose(.storm)
        await wait(1)
        send("Hjälp mig skriva ett tal till mormors 80-årsdag")
    }

    /// Röstläget och Dynamic Island. Bygget öppnar en annan app mitt i den andra frågan.
    func playVoiceDemo() async {
        guard demo, rows.isEmpty else { return }
        if open == nil { open = Server.main }
        func wait(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
        func event(_ json: String) { if let event = ServerEvent(line: "data: " + json) { handle(event) } }
        func reply(_ id: Int, _ text: String) {
            event("{\"type\":\"message\",\"bot\":\"butlern\",\"message\":{\"id\":\(id),\"bot\":\"butlern\",\"role\":\"assistant\",\"text\":\"\(text)\"}}")
            event(#"{"type":"state","bot":"butlern","turn":null}"#)
        }
        await wait(1.5)
        await Voice.shared.playDemo("När slutar jag imorgon och hinner jag till gymmet?")
        await wait(0.8)
        event(#"{"type":"state","bot":"butlern","turn":"dots"}"#)
        await wait(1.5)
        event(#"{"type":"doing","bot":"butlern","text":"Öppnar kalendern"}"#)
        await wait(3.5)
        reply(2, "Du slutar 14:20. Gymmet hinner du, det är lugnast före 16. Ska jag påminna dig om väskan på morgonen?")
        await wait(4.5)
        send("Leta flyg till Rom i mars")
        await wait(0.5)
        event(#"{"type":"state","bot":"butlern","turn":"dots"}"#)
        event(#"{"type":"doing","bot":"butlern","text":"Söker på nätet"}"#)
        await wait(13)
        reply(4, "Vecka 10 är tom, och det finns direktflyg till Rom för 1 190 kr. Ska jag leta hotell också?")
    }
}
