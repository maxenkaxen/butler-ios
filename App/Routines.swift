import Foundation
import Observation

/// Något som Butlern gör på bestämda tider.
struct Routine: Decodable, Identifiable, Equatable {
    let id: String
    /// "schema" är Maxs egna, "bevakning" är saker han har bett Butlern hålla ögonen på, "auto" är Butlerns egna.
    let kind: String
    var text: String
    var detail: String?
    /// När den körs, i ord från servern.
    var when: String
    var time: String?
    /// 1 är måndag.
    var days: [Int]?
    /// Ett enda tillfälle, i millisekunder.
    var once: Double?
    var on: Bool?
    var blocked: String?
    // Äldre svar saknar modelluppgifter. En reserv ändrar aldrig förstavalet.
    var model: String?
    var botName: String?
    var lastModel: String?
    var usedBackup: Bool?
    /// Boten som sköter den.
    var bot: String?
    let editable: Bool
    let removable: Bool

    var mine: Bool { kind != "auto" }
    var opens: Bool { editable || removable }
    var modelName: String? {
        guard let model else { return botName }
        let name = Brain.displayName(model)
        if let botName, !botName.isEmpty { return "\(botName) · \(name)" }
        return name
    }
    /// En fast modell på en enskild rutin har företräde framför botens nivå.
    func modelLine(for owner: BotProfile?) -> String? {
        guard kind == "schema", model == "auto", let owner, owner.id == bot else { return modelName }
        return "\(owner.name) · \(owner.effectiveScheduleLevel.name)"
    }

    var lastRun: String? {
        guard let lastModel, !lastModel.isEmpty else { return nil }
        let name = Brain.displayName(lastModel)
        if usedBackup == true { return "Reserv senast · \(name)" }
        guard model != lastModel else { return nil }
        return "Senast körde \(name)"
    }

    static let swedish = Locale(identifier: "sv_SE")

    /// "Varje dag 07:30", eller dagen och klockslaget när det bara händer en gång.
    func timing(now: Date = .now, calendar: Calendar = .current) -> String {
        guard let once else { return when }
        let date = Date(timeIntervalSince1970: once / 1000)
        let clock = Self.clock(date, calendar: calendar)
        let between = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
        if between == 0 { return "Idag \(clock)" }
        if between == 1 { return "Imorgon \(clock)" }
        let style = Date.FormatStyle(locale: Self.swedish, calendar: calendar, timeZone: calendar.timeZone).weekday(.wide).day().month(.wide)
        let day = date.formatted(style)
        return "\(day.prefix(1).uppercased())\(day.dropFirst()) \(clock)"
    }

    static func clock(_ date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    /// Ett datum med rätt klockslag, för hjulet. Dagen spelar ingen roll.
    static func date(_ clock: String, calendar: Calendar = .current) -> Date? {
        let parts = clock.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2, (0...23).contains(parts[0]), (0...59).contains(parts[1]) else { return nil }
        return calendar.date(from: DateComponents(year: 2026, month: 1, day: 5, hour: parts[0], minute: parts[1]))
    }

    /// Bara det som Max har ändrat, så som servern vill ha det.
    func edits(text: String, time: String, days: [Int], once: Date) -> [String: Any] {
        guard editable else { return [:] }
        var edits: [String: Any] = [:]
        if kind == "schema", text != self.text { edits["text"] = text }
        if let old = self.once {
            let new = once.timeIntervalSince1970 * 1000
            if abs(new - old) >= 1000 { edits["once"] = Int(new) }
        } else if let old = self.time, time != old { edits["time"] = time }
        if let old = self.days, days != old { edits["days"] = days }
        return edits
    }
}

@MainActor @Observable
final class RoutineList {
    /// Nil tills listan har hämtats första gången.
    private(set) var all: [Routine]?
    /// Falskt så länge servern är för gammal för rutiner.
    private(set) var ready = true
    private(set) var problem: String?
    @ObservationIgnored private var latest = 0
    @ObservationIgnored private var account = 0
    private(set) var changes: [String: Bool] = [:]

    func load(from server: Server?) async {
        guard let server else {
            if all == nil { all = Self.demo }
            return
        }
        latest += 1
        let mine = latest
        do {
            var fresh = try await server.routines()
            // Ett nyare tryck kan ha hunnit ändra något medan listan hämtades.
            guard mine == latest else { return }
            for i in fresh.indices {
                if let chosen = changes[fresh[i].id] { fresh[i].on = chosen }
            }
            all = fresh
            ready = true
            problem = nil
        } catch ServerError.missing {
            guard mine == latest else { return }
            ready = false
        } catch {
            if mine == latest, !Task.isCancelled { problem = Self.words(for: error) }
        }
    }

    func clear() {
        latest += 1
        account += 1
        changes.removeAll()
        all = nil
        ready = true
        problem = nil
    }

    /// Knappen ska svara direkt. Gick det inte hos servern hoppar den tillbaka.
    func turn(_ routine: Routine, on: Bool, at server: Server?) async {
        guard changes[routine.id] == nil, let old = all?.first(where: { $0.id == routine.id })?.on, old != on else { return }
        latest += 1
        let current = account
        set(routine.id) { $0.on = on }
        guard let server else { return }
        changes[routine.id] = on
        do {
            try await server.change(routine: routine.id, ["on": on])
            guard account == current else { return }
            changes[routine.id] = nil
            await load(from: server)
        } catch {
            guard account == current else { return }
            changes[routine.id] = nil
            latest += 1
            set(routine.id) { $0.on = old }
            problem = Self.words(for: error)
        }
    }

    /// Ger felet i ord, eller nil om det gick bra.
    func change(_ routine: Routine, _ edits: [String: Any], at server: Server?) async -> String? {
        guard let server else {
            set(routine.id) {
                if let text = edits["text"] as? String { $0.text = text }
                if let time = edits["time"] as? String { $0.time = time }
                if let days = edits["days"] as? [Int] { $0.days = days }
                if let once = edits["once"] as? Int { $0.once = Double(once) }
            }
            return nil
        }
        let current = account
        do { try await server.change(routine: routine.id, edits) } catch { return Self.words(for: error) }
        guard account == current else { return nil }
        await load(from: server)
        return nil
    }

    func remove(_ routine: Routine, at server: Server?) async -> String? {
        if let server {
            let current = account
            do { try await server.delete(routine: routine.id) } catch ServerError.missing {} catch { return Self.words(for: error) }
            guard account == current else { return nil }
        }
        latest += 1
        all?.removeAll { $0.id == routine.id }
        return nil
    }

    private func set(_ id: Routine.ID, _ edit: (inout Routine) -> Void) {
        if let index = all?.firstIndex(where: { $0.id == id }) { edit(&all![index]) }
    }

    private static func words(for error: Error) -> String {
        switch error {
        case ServerError.refused(let reason): reason
        case ServerError.missing: "Rutinen finns inte längre."
        case ServerError.login: "Länken gäller inte längre."
        default: "Når inte Butlern. Är Tailscale på?"
        }
    }

    private static let demo: [Routine] = [
        Routine(id: "schema_1", kind: "schema", text: "Påminn mig om gymväskan", when: "Vardagar 07:10", time: "07:10", days: [1, 2, 3, 4, 5], model: "gemini-4-neon", lastModel: "gpt-6.3-astra", usedBackup: true, bot: "nova", editable: true, removable: true),
        Routine(id: "schema_2", kind: "schema", text: "Fråga hur matteprovet gick", when: "En gång", once: (Date.now.timeIntervalSince1970 + 86_400) * 1000, model: "claude-opus-5-5", bot: "nova", editable: true, removable: true),
        Routine(id: "bevakning_1", kind: "bevakning", text: "Skärm till datorn", detail: "Säger till när priset är under 1500 kr.", when: "Var 3:e timme", bot: "loppan", editable: false, removable: true),
        Routine(id: "rapport_vardag", kind: "auto", text: "Morgonrapport", detail: "Dagens kalender, väder och nyheter.", when: "Vardagar 07:30", time: "07:30", on: true, bot: "nova", editable: true, removable: false),
        Routine(id: "koll_platsbanken", kind: "auto", text: "Nya jobb", detail: "Letar jobb som passar dig.", when: "Varje dag 06:35 och 17:00", on: true, bot: "atlas", editable: false, removable: false),
        Routine(id: "koll_mejl", kind: "auto", text: "Viktiga mejl", detail: "Läser nya mejl och säger till om något är viktigt.", when: "Var 10:e minut", on: true, blocked: "Väntar på att Gmail kopplas in.", bot: "vera", editable: false, removable: false),
    ]
}
