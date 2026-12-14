import Foundation
import Observation

/// Ett bakgrundsjobb som pågår eller väntar på sin tur.
struct OngoingJob: Decodable, Identifiable, Equatable {
    let id: Int
    let title: String
    let kind: String
    let status: String
    var stopping: Bool?
    var stateText: String
    var detail: String?
    let startedAt: Double
}

/// En aktiv bevakning som håller koll i bakgrunden.
struct ActiveWatch: Decodable, Identifiable, Equatable {
    let id: String
    let kind: String
    let title: String
    var detail: String?
    var running: Bool
    var lastRun: Double?
    var nextRun: Double?
    var error: String?
}

/// Ett jobb som nyligen blev klart, misslyckades eller stoppades.
struct RecentJob: Decodable, Identifiable, Equatable {
    let id: Int
    let title: String
    let kind: String
    let status: String
    let stateText: String
    var detail: String?
    var fullText: String?
    var files: [String]?
    var meta: String?
    let startedAt: Double
    let finishedAt: Double

    var photos: [Photo] { (files ?? []).map(Photo.init(file:)) }
}

struct OngoingSnapshot: Decodable, Equatable {
    var cards: [Card]?
    var jobs: [OngoingJob]
    var watches: [ActiveWatch]
    var recent: [RecentJob]
}

/// Tidsuttryck på enkel svenska för Pågår-vyn.
enum OngoingTime {
    static let swedish = Locale(identifier: "sv_SE")

    /// Hur länge ett jobb har varit igång, t.ex. "Just nu", "4 min" eller "1 tim 12 min".
    static func elapsed(since ms: Double, now: Date = .now) -> String {
        let seconds = max(0, Int(now.timeIntervalSince1970 - ms / 1000))
        if seconds < 60 { return "Just nu" }
        let minutes = seconds / 60
        if minutes < 60 { return "\(minutes) min" }
        let hours = minutes / 60
        let rest = minutes % 60
        return rest == 0 ? "\(hours) tim" : "\(hours) tim \(rest) min"
    }

    /// En tidpunkt i ord: "Idag 14:20", "Igår 21:05", "Imorgon 07:30" eller "12 dec 08:00".
    static func when(_ ms: Double, now: Date = .now, calendar: Calendar = .current) -> String {
        let date = Date(timeIntervalSince1970: ms / 1000)
        let clock = Routine.clock(date, calendar: calendar)
        let between = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
        if between == 0 { return "Idag \(clock)" }
        if between == -1 { return "Igår \(clock)" }
        if between == 1 { return "Imorgon \(clock)" }
        let style = Date.FormatStyle(locale: swedish, calendar: calendar, timeZone: calendar.timeZone).day().month(.abbreviated)
        return "\(date.formatted(style)) \(clock)"
    }
}

@MainActor @Observable
final class OngoingList {
    /// Nil tills översikten har hämtats första gången.
    private(set) var snapshot: OngoingSnapshot?
    /// Falskt så länge servern är för gammal för Pågår.
    private(set) var ready = true
    private(set) var problem: String?
    /// Jobb där Max precis har tryckt på Stoppa.
    private(set) var stopping: Set<Int> = []
    @ObservationIgnored private var latest = 0
    @ObservationIgnored private var account = 0
    @ObservationIgnored private var retrying: Set<Int> = []

    var runningCount: Int { snapshot?.jobs.count ?? 0 }

    func load(from server: Server?) async {
        guard let server else {
            if snapshot == nil { snapshot = Self.demo() }
            return
        }
        latest += 1
        let mine = latest
        do {
            let fresh = try await server.ongoing()
            guard mine == latest else { return }
            snapshot = fresh
            ready = true
            problem = nil
            let active = Set(fresh.jobs.map(\.id))
            stopping = stopping.intersection(active)
        } catch ServerError.missing {
            if mine == latest { ready = false }
        } catch {
            if mine == latest, !Task.isCancelled { problem = Self.words(for: error) }
        }
    }

    func clear() {
        latest += 1
        account += 1
        retrying.removeAll()
        snapshot = nil
        stopping = []
        problem = nil
        ready = true
    }

    /// Uppdaterar ett väntande kort direkt när Max trycker på det eller servern ändrar det.
    func put(_ card: Card) {
        guard let index = snapshot?.cards?.firstIndex(where: { $0.id == card.id }) else { return }
        snapshot?.cards?[index] = card
    }

    /// Stoppar ett pågående eller köat jobb.
    func stop(_ job: OngoingJob, at server: Server?) async {
        guard !stopping.contains(job.id) else { return }
        Haptics.warning()
        stopping.insert(job.id)
        let current = account
        defer { if current == account { stopping.remove(job.id) } }

        guard let server else {
            guard var current = snapshot else { return }
            current.jobs.removeAll { $0.id == job.id }
            let now = Date.now.timeIntervalSince1970 * 1000
            current.recent.insert(
                RecentJob(id: job.id, title: job.title, kind: job.kind, status: "stoppad", stateText: "Stoppat",
                          detail: nil, fullText: nil, files: nil, meta: job.detail, startedAt: job.startedAt, finishedAt: now),
                at: 0
            )
            snapshot = current
            problem = nil
            return
        }

        latest += 1
        let request = latest
        do {
            let fresh = try await server.stop(job: job.id)
            guard current == account else { return }
            if request != latest { await load(from: server); return }
            snapshot = fresh
            problem = nil
        } catch {
            guard current == account else { return }
            await load(from: server)
            if current == account { problem = Self.words(for: error) }
        }
    }

    /// Startar om ett avslutat jobb. Ger felet i ord, eller nil om det gick bra.
    func retry(_ job: RecentJob, at server: Server?) async -> String? {
        guard retrying.insert(job.id).inserted else { return "Jobbet håller redan på att starta." }
        let current = account
        defer { if current == account { retrying.remove(job.id) } }
        Haptics.tap()
        guard let server else {
            guard var current = snapshot else { return nil }
            let now = Date.now.timeIntervalSince1970 * 1000
            let maxActive = current.jobs.map(\.id).max() ?? 0
            let maxRecent = current.recent.map(\.id).max() ?? 0
            let nextId = max(maxActive, maxRecent) + 1
            current.jobs.insert(
                OngoingJob(id: nextId, title: job.title, kind: job.kind, status: "pågår",
                           stopping: nil, stateText: "Jobbar", detail: job.meta, startedAt: now),
                at: 0
            )
            snapshot = current
            problem = nil
            return nil
        }

        latest += 1
        let request = latest
        do {
            let fresh = try await server.retry(job: job.id)
            guard current == account else { return nil }
            if request != latest { await load(from: server); return nil }
            snapshot = fresh
            problem = nil
            return nil
        } catch {
            return Self.words(for: error)
        }
    }

    private static func words(for error: Error) -> String {
        switch error {
        case ServerError.refused(let reason): reason
        case ServerError.missing: "Jobbet finns inte längre."
        case ServerError.login: "Länken gäller inte längre."
        default: "Når inte Butlern. Är Tailscale på?"
        }
    }

    static func demo(now: Date = .now) -> OngoingSnapshot {
        let ms = now.timeIntervalSince1970 * 1000
        return OngoingSnapshot(
            cards: [
                Card(id: 99, title: "Rensa tillfälliga filer", text: "Frigör 2,4 GB på din PC.", state: .waiting),
            ],
            jobs: [
                OngoingJob(id: 12, title: "Jämför tågbiljetter till Göteborg", kind: "research", status: "pågår",
                           stopping: nil, stateText: "Jobbar", detail: "Claude", startedAt: ms - 4 * 60_000),
                OngoingJob(id: 13, title: "Bygg om startsidan", kind: "pc", status: "väntar_pc",
                           stopping: nil, stateText: "Väntar på datorn", detail: "hemsida", startedAt: ms - 18 * 60_000),
            ],
            watches: [
                ActiveWatch(id: "bevakning_1", kind: "egen", title: "Skärm till datorn",
                            detail: "Senast 1 790 kr (mål under 1 500 kr).", running: false,
                            lastRun: ms - 45 * 60_000, nextRun: ms + 2 * 3_600_000, error: nil),
                ActiveWatch(id: "koll_nyheter", kind: "auto", title: "Nyheter",
                            detail: "Samlar AI-nyheter till morgonrapporten.", running: true,
                            lastRun: ms - 3 * 3_600_000, nextRun: ms + 6 * 3_600_000, error: nil),
                ActiveWatch(id: "koll_platsbanken", kind: "auto", title: "Nya jobb",
                            detail: "2 nya fynd väntar på rapport.", running: false,
                            lastRun: ms - 2 * 3_600_000, nextRun: ms + 5 * 3_600_000, error: nil),
            ],
            recent: [
                RecentJob(id: 11, title: "Kolla väder och packlista", kind: "research", status: "klar",
                          stateText: "Klart", detail: "Soligt i helgen, runt 16 grader. Packlistan ligger i chatten.",
                          fullText: "Soligt i helgen, runt 16 grader dagtid och 9 grader på kvällen.\n\nPacklista:\n- Lätt jacka\n- Bekväma skor\n- Laddare och hörlurar",
                          files: ["demo/rom"], meta: "Claude",
                          startedAt: ms - 2 * 3_600_000, finishedAt: ms - 115 * 60_000),
                RecentJob(id: 10, title: "Hämta priser från butiken", kind: "research", status: "misslyckad",
                          stateText: "Misslyckades", detail: "Sidan svarade inte i tid.",
                          fullText: "Sidan svarade inte i tid efter 30 sekunder. Försök gärna igen om en stund.",
                          files: nil, meta: "Gemini",
                          startedAt: ms - 5 * 3_600_000, finishedAt: ms - 295 * 60_000),
            ]
        )
    }
}
