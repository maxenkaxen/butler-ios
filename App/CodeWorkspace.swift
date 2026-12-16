import Foundation
import Observation

struct CodeFile: Decodable, Identifiable, Equatable {
    var path: String
    var text: String
    var id: String { path }
    var body: [String: String] { ["path": path, "text": text] }

    static func allowed(_ path: String) -> Bool {
        guard !path.isEmpty, path.utf16.count <= 120,
              path.range(of: #"[^\p{L}\p{N}_@+(). /-]"#, options: .regularExpression) == nil,
              !["pem", "pfx", "p12", "key", "mobileprovision"].contains((path as NSString).pathExtension.lowercased())
        else { return false }
        return path.components(separatedBy: "/").allSatisfy {
            !$0.isEmpty && !$0.hasPrefix(".") && !$0.hasSuffix(".") && $0 == $0.trimmingCharacters(in: .whitespaces) &&
                $0.range(of: #"(?i)^(con|prn|aux|nul|com[1-9]|lpt[1-9])(\.|$)"#, options: .regularExpression) == nil
        }
    }

    var valid: Bool { Self.allowed(path) && text.utf16.count <= 200_000 && !text.utf8.contains(0) }
}

struct CodePreview: Decodable, Equatable {
    let file: String
    let sketch: Bool
    var mobile: Bool?
}

struct CodeTurn: Decodable, Equatable {
    let prompt: String
    let answer: String
    var outcome: String?
    var preview: CodePreview?
    var noPreview: Bool?
}

struct CodeTeam: Equatable {
    var title = ""
    var lead = "gpt-6.3-astra"
    var helpers: [String] = []

    static let models = Brain.allCases.flatMap(\.models)
    static func company(_ id: String) -> Brain? {
        Brain.allCases.first { $0.models.contains { $0.id == id } }
    }
    static func short(_ id: String) -> String {
        models.first { $0.id == id }?.name ?? id
    }
    var clean: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }
    var valid: Bool {
        !clean.isEmpty && clean.utf16.count <= 64 && helpers.count <= 2 &&
            clean.rangeOfCharacter(from: .controlCharacters) == nil &&
            Set(helpers + [lead]).count == helpers.count + 1 &&
            (helpers + [lead]).allSatisfy { Self.company($0) != nil }
    }
    var body: [String: Any] { ["title": clean, "lead": lead, "helpers": helpers] }

    mutating func choose(_ model: String) {
        helpers.removeAll { $0 == model }
        lead = model
    }

    mutating func toggle(_ model: String) {
        guard model != lead else { return }
        if helpers.contains(model) { helpers.removeAll { $0 == model } }
        else if helpers.count < 2 { helpers.append(model) }
    }
}

struct CodeProject: Decodable, Identifiable, Equatable {
    enum Stage: String, Decodable { case ready, consulting, writing, failed, stopped }
    let id: String
    var title: String
    var lead: String
    var helpers: [String]
    var revision: Int
    var updated: Double
    var stage: Stage
    var count: Int
    // Översikten saknar filinnehåll och historik.
    var files: [CodeFile]?
    var history: [CodeTurn]?
    var contributors: [String]?
    var canUndo: Bool?
    var issue: String?

    /// Senaste tidigare bild i samma format. Skisser och körbara vyer jämförs var för sig.
    func previousPreview(for index: Int) -> CodePreview? {
        guard let history, history.indices.contains(index), let current = history[index].preview,
              history[index].outcome != "undone" else { return nil }
        for earlier in history.prefix(index).reversed() where earlier.outcome != "undone" {
            if let other = earlier.preview, other.file != current.file, other.sketch == current.sketch,
               (other.mobile == true) == (current.mobile == true) { return other }
        }
        return nil
    }

    var recentTurn: CodeTurn? { history?.last { $0.outcome != "undone" } }

    var team: CodeTeam { CodeTeam(title: title, lead: lead, helpers: helpers) }
    var running: Bool { stage == .consulting || stage == .writing }
    var summary: CodeProject {
        var brief = self
        brief.files = nil
        brief.history = nil
        brief.canUndo = nil
        brief.issue = nil
        return brief
    }
    var status: String {
        switch stage {
        case .ready: history?.isEmpty == false ? "Klart" : "Redo"
        case .consulting: "Tar in råd"
        case .writing: "Arbetar"
        case .failed: "Behöver ses över"
        case .stopped: "Stoppat"
        }
    }
}

/// Håller isär nya svar och projektbyten utan att jämföra filer eller långa svar.
struct CodeReading: Equatable {
    let id: String
    let running: Bool
    let count: Int
    let hasAnswer: Bool

    init(_ project: CodeProject) {
        id = project.id
        running = project.running
        count = project.history?.count ?? 0
        hasAnswer = project.history?.last?.answer.isEmpty == false
    }

    enum Target: Equatable { case end, answer(Int) }

    func target(after before: CodeReading?, newest: Bool) -> Target? {
        guard let before, before.id == id else { return nil }
        if running && !before.running { return .end }
        guard newest, !running else { return nil }
        // Historiken rymmer 20 svar. När det äldsta faller bort växer inte antalet.
        if hasAnswer, before.running || count > before.count { return .answer(count - 1) }
        if before.running { return .end }
        return nil
    }
}

enum CodePanel: Identifiable {
    case team(CodeProject?)
    case file(CodeProject)
    var id: String {
        switch self {
        case .team(let project): "team-\(project?.id ?? "new")"
        case .file(let project): "file-\(project.id)"
        }
    }
}

/// Kod har egna utkast och egen historik. Vi hämtar bara detaljer för öppna projekt och det senaste i översikten.
@MainActor @Observable
final class CodeWorkspace {
    private(set) var projects: [CodeProject]?
    private(set) var selected: CodeProject?
    private(set) var ready = true
    private(set) var saving = false
    private(set) var starting = false
    private(set) var loading = false

    /// Sant medan en koduppgift håller på att startas eller körs, så bakgrunden börjar röra sig direkt.
    var working: Bool {
        if starting { return true }
        if let selected { return selected.running }
        return projects?.contains(where: \.running) == true
    }

    /// Vad galaxen bakom Kod ska visa.
    var work: Galaxy.Work {
        if starting { return .building(selected?.id ?? "", since: nil) }
        if let running = selected == nil ? activeProject : selected, running.running {
            return .building(running.id, since: running.updated > 0 ? Date(timeIntervalSince1970: running.updated / 1000) : nil)
        }
        if let selected, selected.stage == .ready, selected.history?.isEmpty == false { return .done(selected.id) }
        return .none
    }

    /// Det kodprojekt som arbetar just nu, för Dynamic Island när appen lämnas.
    var activeProject: CodeProject? {
        if let selected, selected.running { return selected }
        return projects?.first(where: \.running)
    }
    var problem: String?
    var search = ""
    private var initialText = ""
    var panel: CodePanel? {
        didSet {
            if panel != nil { problem = nil }
            else { initialText = "" }
        }
    }

    private var drafts: [String: String] = [:]
    @ObservationIgnored private var latest = 0
    @ObservationIgnored private var refresh: Task<Void, Never>?
    @ObservationIgnored private var needsReload = false
    @ObservationIgnored private var opening = false
    @ObservationIgnored private var demoUndo: [String: [CodeFile]] = [:]

    var draft: String {
        get { selected.flatMap { drafts[$0.id] } ?? "" }
        set { if let selected { drafts[selected.id] = newValue } }
    }

    func setDraft(_ value: String, for id: String) {
        guard selected?.id == id else { return }
        drafts[id] = value
    }

    func dictate(_ words: String, to id: String) {
        let before = drafts[id] ?? ""
        drafts[id] = before.isEmpty ? words : before + " " + words
    }

    func clear() {
        latest += 1
        refresh?.cancel()
        projects = nil
        selected = nil
        panel = nil
        drafts = [:]
        search = ""
        demoUndo = [:]
        problem = nil
        ready = true
        saving = false
        starting = false
        opening = false
        loading = false
        needsReload = false
    }

    func newProject(with text: String = "") {
        guard !opening, !saving else { return }
        problem = nil
        initialText = text
        panel = .team(nil)
    }

    func back() {
        guard !saving else { return }
        latest += 1
        refresh?.cancel()
        opening = false
        loading = false
        selected = nil
        problem = nil
    }

    func reloadSoon(from server: Server) {
        refresh?.cancel()
        refresh = Task {
            do { try await Task.sleep(for: .milliseconds(200)) } catch { return }
            await load(from: server)
        }
    }

    func load(from server: Server?) async {
        guard !saving, !opening else { needsReload = true; return }
        guard let server else {
            if projects == nil { projects = [Self.sample()] }
            return
        }
        latest += 1
        let request = latest
        loading = true
        defer { if latest == request { loading = false } }
        do {
            let list = try await server.projects()
            guard latest == request, !Task.isCancelled else { return }
            projects = list
            ready = true
            problem = nil
            if let current = selected {
                guard let summary = list.first(where: { $0.id == current.id }) else {
                    drafts[current.id] = nil
                    selected = nil
                    panel = nil
                    problem = "Projektet finns inte kvar."
                    return
                }
                if summary.revision != current.revision {
                    let wasRunning = current.running
                    let detail = try await server.project(current.id)
                    if latest == request, !Task.isCancelled {
                        selected = detail
                        if wasRunning, !detail.running {
                            if detail.stage == .ready {
                                Haptics.success()
                                let reply = detail.history?.last.flatMap { $0.answer.isEmpty ? nil : $0.answer } ?? "Koden är klar."
                                Island.shared.answer(reply, for: ReplyTarget(chat: detail.id, isCode: true, title: detail.title))
                            } else if detail.stage == .failed {
                                Haptics.warning()
                                Island.shared.answer(detail.issue ?? "Koduppgiften behöver ses över.", for: ReplyTarget(chat: detail.id, isCode: true, title: detail.title))
                            }
                        }
                    }
                }
            }
        } catch {
            guard latest == request, !Task.isCancelled else { return }
            if case ServerError.missing = error, selected == nil { ready = false }
            else { problem = Self.words(error) }
        }
    }

    func openById(_ id: String, at server: Server?) async {
        if selected?.id == id { return }
        guard let server else {
            if let item = projects?.first(where: { $0.id == id }) { await open(item, at: nil) }
            return
        }
        await openProject(id, at: server)
    }

    func open(_ item: CodeProject, at server: Server?) async {
        guard !saving, !opening else { return }
        guard let server else { selected = item; problem = nil; return }
        await openProject(item.id, at: server)
    }

    private func openProject(_ id: String, at server: Server) async {
        guard !saving else { return }
        refresh?.cancel()
        problem = nil
        panel = nil
        latest += 1
        let request = latest
        loading = true
        opening = true
        defer {
            if request == latest {
                loading = false
                opening = false
                if needsReload {
                    needsReload = false
                    reloadSoon(from: server)
                }
            }
        }
        do {
            let detail = try await server.project(id)
            guard request == latest, !Task.isCancelled else { return }
            selected = detail
        } catch {
            if latest == request, !Task.isCancelled { problem = Self.words(error) }
        }
    }

    @discardableResult
    func save(_ action: String, project: CodeProject?, fields: [String: Any] = [:], at server: Server?) async -> Bool {
        guard !saving, !opening else { return false }
        if let project {
            guard project.id == selected?.id else { return false }
            guard project.revision == selected?.revision else {
                problem = "Projektet har ändrats. Öppna det senaste och försök igen."
                return false
            }
        }
        latest += 1
        let request = latest
        saving = true
        loading = false
        problem = nil
        defer {
            if latest == request {
                saving = false
                if let server, needsReload || selected?.running == true {
                    needsReload = false
                    reloadSoon(from: server)
                }
            }
        }
        var body = fields
        if let project {
            body["action"] = action
            body["revision"] = project.revision
        }
        do {
            let result: CodeProject?
            if let server { result = try await server.updateCode(project?.id, body) }
            else { result = simulate(action, project: project, body: body) }
            guard request == latest else { return false }
            if let result {
                var list = projects ?? []
                list.removeAll { $0.id == result.id }
                // Demoläget saknar server. Där är listan även lagring.
                list.insert(server == nil ? result : result.summary, at: 0)
                projects = list
                selected = result
                if project == nil, !initialText.isEmpty {
                    drafts[result.id] = initialText
                    initialText = ""
                }
            } else if let project, action == "delete" {
                projects?.removeAll { $0.id == project.id }
                drafts[project.id] = nil
                selected = nil
            }
            return true
        } catch {
            guard request == latest else { return false }
            problem = Self.words(error)
            return false
        }
    }

    func run(in id: String, at server: Server?) async {
        let prompt = draft
        guard let selected, selected.id == id, !selected.running, prompt.utf16.count <= 8000,
              !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        if server != nil { LocalAlerts.prepare() }
        starting = true
        defer { starting = false }
        let ok = await save("run", project: selected, fields: ["prompt": prompt], at: server)
        if ok, drafts[id] == prompt { drafts[id] = nil }
    }

    static func words(_ error: Error) -> String {
        switch error {
        case ServerError.refused(let message): message
        case ServerError.missing: "Projektet finns inte kvar. Dra nedåt för att hämta listan."
        case ServerError.login: "Anslut till Butlern på nytt."
        default: "Kunde inte hämta ändringen. Dra nedåt för att försöka igen."
        }
    }

    private static func sample() -> CodeProject {
        let file = CodeFile(path: "Start.swift", text: "let title = \"God morgon\"\n")
        return CodeProject(id: "demo", title: "Min väderapp", lead: "gpt-6.3-astra", helpers: ["gemini-4-neon"],
                           revision: 1, updated: Date.now.timeIntervalSince1970 * 1000, stage: .ready, count: 1,
                           files: [file], history: [], canUndo: false)
    }

    /// Samma knappar kan provas i simulatorn utan att använda ett konto.
    private func simulate(_ action: String, project: CodeProject?, body: [String: Any]) -> CodeProject? {
        var p = project ?? Self.sample()
        if project == nil {
            p = CodeProject(id: body["id"] as? String ?? UUID().uuidString, title: "", lead: p.lead, helpers: [],
                            revision: 0, updated: 0, stage: .ready, count: 0, files: [], history: [])
        }
        if let team = body["team"] as? [String: Any] {
            p.title = team["title"] as? String ?? p.title
            p.lead = team["lead"] as? String ?? p.lead
            p.helpers = team["helpers"] as? [String] ?? []
        }
        var files = p.files ?? []
        switch action {
        case "delete": return nil
        case "run":
            let answer = "Jag har kortat hälsningen."
            p.history?.append(CodeTurn(prompt: draft, answer: answer, outcome: "saved"))
            files.removeAll { $0.path == "Start.swift" }
            let title = p.history?.count == 1 ? "Hej!" : "Hej"
            files.append(CodeFile(path: "Start.swift", text: "let title = \"\(title)\"\n"))
            p.stage = .ready
        case "save", "remove":
            let items = body["files"] as? [[String: String]] ?? [body["file"] as? [String: String] ?? [:]]
            for item in items {
                guard let path = item["path"], let text = item["text"] else { continue }
                files.removeAll { $0.path == path }
                if action == "save" { files.append(CodeFile(path: path, text: text)) }
            }
        case "undo":
            files = demoUndo.removeValue(forKey: p.id) ?? files
            if var turns = p.history, let last = turns.indices.last, turns[last].outcome == "saved" {
                turns[last].outcome = "undone"
                p.history = turns
            }
        default: break
        }
        if action != "undo", let before = p.files, before != files { demoUndo[p.id] = before }
        p.revision += 1
        p.files = files
        p.count = files.count
        p.canUndo = demoUndo[p.id] != nil
        p.updated = Date.now.timeIntervalSince1970 * 1000
        return p
    }
}
