import ActivityKit
import UIKit
import UserNotifications

/// Länken och rubriken följer varje enskild hämtning, även när iOS startar om appen.
struct ReplyTarget: Codable, Equatable, Sendable {
    let chat: String
    var isCode = false
    var title = "Butlern"

    var link: String { "butlern://\(isCode ? "code" : "chat")/\(chat)" }
    var description: String? {
        guard let data = try? JSONEncoder().encode(self) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func decode(_ value: String?) -> ReplyTarget? {
        guard let value else { return nil }
        return try? JSONDecoder().decode(Self.self, from: Data(value.utf8))
    }
}

private extension ButlernActivity {
    var target: ReplyTarget { ReplyTarget(chat: chat, isCode: isCode, title: badgeTitle) }
}

@MainActor
final class Island {
    static let shared = Island()
    private var ticker: Task<Void, Never>?
    private var closing: [String: Task<Void, Never>] = [:]
    private var updates: [String: Task<Void, Never>] = [:]
    private var time = UIBackgroundTaskIdentifier.invalid
    private var expired: (() -> Void)?
    private var current: ReplyTarget?

    private func activity(for target: ReplyTarget) -> Activity<ButlernActivity>? {
        Activity<ButlernActivity>.activities.first {
            $0.attributes.target.link == target.link && ($0.activityState == .active || $0.activityState == .stale)
        }
    }

    func start(chat: String, doing: String?, since: Date, server: Server?, title: String? = nil, kind: String? = nil, prompt: String? = nil) {
        let cleanPrompt = prompt?.trimmingCharacters(in: .whitespacesAndNewlines)
        let shortPrompt = cleanPrompt.flatMap { $0.isEmpty ? nil : ($0.count > 90 ? String($0.prefix(87)) + "…" : $0) }
        let attrs = ButlernActivity(chat: chat, since: since, kind: kind, title: title, prompt: shortPrompt)
        let target = attrs.target
        if prompt == nil, !attrs.isImage { current = target }
        if let server { AnswerWaiter.shared.wait(for: target, on: server) }

        let old = activity(for: target)
        if let old, old.content.state.answer == nil, updates[target.link] == nil { return }
        closing.removeValue(forKey: target.link)?.cancel()
        updates.removeValue(forKey: target.link)?.cancel()
        if let old { Task { await old.end(nil, dismissalPolicy: .immediate) } }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let state = ButlernActivity.ContentState(doing: doing ?? "Tänker", pose: 0, answer: nil)
        _ = try? Activity.request(attributes: attrs, content: ActivityContent(state: state, staleDate: nil))
    }

    func carry(doing: @escaping () -> String?, expired: @escaping () -> Void) {
        guard let current, let activity = activity(for: current) else { return expired() }
        self.expired = expired
        stayAwake()
        ticker?.cancel()
        ticker = Task {
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                guard activity.content.state.answer == nil else { return }
                var state = activity.content.state
                state.pose += 1
                if let doing = doing() { state.doing = doing }
                await activity.update(ActivityContent(state: state, staleDate: nil))
            }
        }
    }

    /// Samma svar kan komma både från appen och från iOS. Bara den första leveransen aviserar.
    @discardableResult
    func answer(_ text: String, for target: ReplyTarget) -> Task<Void, Never>? {
        let key = target.link
        if let sent = updates[key] { return sent }
        guard UIApplication.shared.applicationState != .active else { return nil }
        let body = text.count > 260 ? text.prefix(257).trimmingCharacters(in: .whitespacesAndNewlines) + "…" : text
        let live = activity(for: target)
        guard live?.content.state.answer == nil else { return nil }
        if current?.link == key { ticker?.cancel() }
        let job = Task { @MainActor in
            guard !Task.isCancelled else { return }
            let errand = Errand()
            defer { errand.end() }
            guard let live else {
                await LocalAlerts.notify(title: target.title, body: body, link: key)
                if self.current?.link == key { self.rest() }
                return
            }
            var state = live.content.state
            state.answer = body
            let content = ActivityContent(state: state, staleDate: nil)
            let title = live.attributes.badgeTitle
            await live.update(content, alertConfiguration: AlertConfiguration(title: "\(title)", body: "\(body)", sound: .default))
            guard !Task.isCancelled else { return }
            self.stayAwake()
            self.closing[key] = Task {
                do { try await Task.sleep(for: .seconds(12)) } catch { return }
                await live.end(content, dismissalPolicy: .after(.now + 30 * 60))
                guard !Task.isCancelled else { return }
                self.closing[key] = nil
                if self.closing.isEmpty, self.ticker == nil || self.ticker?.isCancelled == true { self.rest() }
            }
        }
        updates[key] = job
        return job
    }

    func lost(_ target: ReplyTarget) -> Task<Void, Never>? {
        guard UIApplication.shared.applicationState != .active, updates[target.link] == nil,
              let live = activity(for: target), live.content.state.answer == nil else { return nil }
        if current?.link == target.link { ticker?.cancel() }
        var state = live.content.state
        state.doing = "Öppna appen för mer"
        return Task { await live.update(ActivityContent(state: state, staleDate: nil)) }
    }

    func clear() {
        for task in closing.values { task.cancel() }
        for task in updates.values { task.cancel() }
        closing.removeAll()
        updates.removeAll()
        current = nil
        AnswerWaiter.shared.cancel()
        let old = Activity<ButlernActivity>.activities
        if !old.isEmpty { Task { for activity in old { await activity.end(nil, dismissalPolicy: .immediate) } } }
        rest()
    }

    private func stayAwake() {
        guard time == .invalid else { return }
        time = UIApplication.shared.beginBackgroundTask(withName: "svar") { [weak self] in
            MainActor.assumeIsolated { self?.rest() }
        }
    }

    private func rest() {
        ticker?.cancel()
        ticker = nil
        expired?()
        expired = nil
        guard time != .invalid else { return }
        UIApplication.shared.endBackgroundTask(time)
        time = .invalid
    }
}

/// Förfrågan som iOS håller öppen åt appen. Servern svarar först när Butlern är klar.
final class AnswerWaiter: NSObject, URLSessionDownloadDelegate {
    static let shared = AnswerWaiter()
    static let id = "se.butlern.svar"

    /// Systemet vill veta när appen har tagit hand om svaret.
    var handled: (() -> Void)?

    private lazy var session: URLSession = {
        let config = URLSessionConfiguration.background(withIdentifier: Self.id)
        config.isDiscretionary = false
        config.sessionSendsLaunchEvents = true
        config.timeoutIntervalForRequest = 90
        config.timeoutIntervalForResource = 2 * 3600
        return URLSession(configuration: config, delegate: self, delegateQueue: .main)
    }()

    private struct Reply: Decodable { let id: Int?; let text: String? }
    private var pending: [Task<Void, Never>] = []
    private var latest: [String: Int] = [:]
    private var generation = 0

    /// Starta direkt, innan en genväg hinner avslutas. Andra frågor ska fortsätta vänta.
    @MainActor func wait(for target: ReplyTarget, on server: Server) {
        let request = target.isCode ? server.codeAnswerRequest(target.chat) : server.answerRequest(target.chat)
        let task = session.downloadTask(with: request)
        task.taskDescription = target.description
        latest[target.link] = task.taskIdentifier
        task.resume()
        let identifier = task.taskIdentifier
        session.getAllTasks { tasks in
            for other in tasks where other.taskIdentifier < identifier && ReplyTarget.decode(other.taskDescription)?.link == target.link {
                other.cancel()
            }
        }
    }

    @MainActor func cancel() {
        generation += 1
        pending.removeAll()
        latest.removeAll()
        let ticket = generation
        session.getAllTasks { [weak self] tasks in
            Task { @MainActor in
                guard let self, self.generation == ticket else { return }
                for task in tasks {
                    if let target = ReplyTarget.decode(task.taskDescription), self.latest[target.link] == task.taskIdentifier { continue }
                    task.cancel()
                }
            }
        }
    }

    func reconnect(_ handled: @escaping () -> Void) {
        self.handled = handled
        _ = session
    }

    @MainActor private func finish(_ task: URLSessionTask, reply: Reply?) {
        guard let target = ReplyTarget.decode(task.taskDescription) else { return }
        if let newer = latest[target.link], newer != task.taskIdentifier { return }
        let update: Task<Void, Never>?
        if let text = reply?.text, !text.isEmpty {
            update = Island.shared.answer(RichText.plain(text), for: target)
        } else if reply?.id != nil {
            update = Island.shared.answer("Du fick en bilaga", for: target)
        } else {
            update = Island.shared.lost(target)
        }
        if let update { pending.append(update) }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        var reply: Reply?
        if (downloadTask.response as? HTTPURLResponse)?.statusCode == 200, let data = try? Data(contentsOf: location) {
            reply = try? JSONDecoder().decode(Reply.self, from: data)
        }
        MainActor.assumeIsolated { finish(downloadTask, reply: reply) }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error, (error as? URLError)?.code != .cancelled else { return }
        MainActor.assumeIsolated { finish(task, reply: nil) }
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        let complete = handled
        handled = nil
        let work = pending
        pending.removeAll()
        Task { @MainActor in
            for job in work { await job.value }
            complete?()
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        Charm.shared.resumeIfEnabled(launchOptions)
        return true
    }

    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String, completionHandler: @escaping () -> Void) {
        guard identifier == AnswerWaiter.id else { return completionHandler() }
        AnswerWaiter.shared.reconnect(completionHandler)
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
        let raw = response.notification.request.content.userInfo["link"] as? String
        Task { @MainActor in
            if let raw, let url = URL(string: raw) { LocalAlerts.open(url) }
            completionHandler()
        }
    }
}
