import ActivityKit
import UIKit
import UserNotifications

/// Flyttar turen upp i Dynamic Island när Max lämnar appen mitt i ett svar.
///
/// iOS låter appen köra ungefär en halv minut till. Efter det står orden stilla, men systemet håller kvar en
/// förfrågan till servern och väcker appen när svaret finns.
@MainActor
final class Island {
    static let shared = Island()

    private var ticker: Task<Void, Never>?
    private var closing: Task<Void, Never>?
    private var time = UIBackgroundTaskIdentifier.invalid
    private var expired: (() -> Void)?
    private var activeTitle = "Butlern"
    private var activeLink: String?
    /// Hindrar att samma svar ger dubbla notiser om både SSE och bakgrundshämtningen hinner fram.
    private var lastDelivered: (text: String, at: Date)?

    private var activity: Activity<ButlernActivity>? {
        Activity<ButlernActivity>.activities.first {
            ($0.activityState == .active || $0.activityState == .stale) && $0.content.state.answer == nil
        }
    }

    /// Måste göras innan appen har försvunnit (eller via LiveActivityIntent i bakgrunden).
    func start(chat: String, doing: String?, since: Date, server: Server?, title: String? = nil, kind: String? = nil, prompt: String? = nil) {
        lastDelivered = nil
        let cleanPrompt = prompt?.trimmingCharacters(in: .whitespacesAndNewlines)
        let shortPrompt = cleanPrompt.flatMap { $0.isEmpty ? nil : ($0.count > 90 ? String($0.prefix(87)) + "…" : $0) }
        let attrs = ButlernActivity(chat: chat, since: since, kind: kind, title: title, prompt: shortPrompt)
        activeTitle = attrs.badgeTitle
        activeLink = attrs.link?.absoluteString
        if let server {
            let req = kind == "code" ? server.codeAnswerRequest(chat) : server.answerRequest(chat)
            AnswerWaiter.shared.wait(request: req)
        }
        let finished = Activity<ButlernActivity>.activities.filter { $0.content.state.answer != nil }
        if !finished.isEmpty {
            Task { for old in finished { await old.end(nil, dismissalPolicy: .immediate) } }
        }
        guard activity == nil, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let state = ButlernActivity.ContentState(doing: doing ?? "Tänker", pose: 0, answer: nil)
        _ = try? Activity.request(attributes: attrs, content: ActivityContent(state: state, staleDate: nil))
    }

    /// Håller ön levande så länge iOS tillåter. doing frågas varje sekund.
    func carry(doing: @escaping () -> String?, expired: @escaping () -> Void) {
        guard activity != nil else { return expired() }
        self.expired = expired
        stayAwake()
        ticker?.cancel()
        ticker = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let activity, activity.content.state.answer == nil else { return }
                var state = activity.content.state
                state.pose += 1
                if let doing = doing() { state.doing = doing }
                await activity.update(ActivityContent(state: state, staleDate: nil))
            }
        }
    }

    /// Svaret kommer antingen från appens egen anslutning eller från förfrågan som systemet höll i. Det första gäller.
    /// Ger alltid exakt EN avisering: antingen Dynamic Island (om aktiv) eller en lokal notis (om ön saknas).
    func answer(_ text: String) {
        guard UIApplication.shared.applicationState != .active, closing == nil else { return }
        let body = text.count > 260 ? text.prefix(257).trimmingCharacters(in: .whitespacesAndNewlines) + "…" : text
        if let last = lastDelivered, last.text == body, Date().timeIntervalSince(last.at) < 15 { return }
        lastDelivered = (body, Date())
        AnswerWaiter.shared.cancel()
        if let activity {
            guard activity.content.state.answer == nil else { return }
            ticker?.cancel()
            stayAwake()
            var state = activity.content.state
            state.answer = body
            let title = activeTitle
            closing = Task {
                // Aviseringen är det som öppnar ön — ingen extra lokal notis behövs då.
                await activity.update(ActivityContent(state: state, staleDate: nil), alertConfiguration: AlertConfiguration(title: "\(title)", body: "\(body)", sound: .default))
                try? await Task.sleep(for: .seconds(12))
                guard !Task.isCancelled else { return }
                await activity.end(ActivityContent(state: state, staleDate: nil), dismissalPolicy: .after(.now + 30 * 60))
                closing = nil
                rest()
            }
        } else {
            LocalAlerts.notify(title: activeTitle, body: body, link: activeLink)
        }
    }

    /// Servern gav inget svar. Utan det här skulle ön stå kvar på "Tänker".
    func lost() {
        guard UIApplication.shared.applicationState != .active, let activity, activity.content.state.answer == nil, closing == nil else { return }
        ticker?.cancel()
        var state = activity.content.state
        state.doing = "Öppna appen för mer"
        Task { await activity.update(ActivityContent(state: state, staleDate: nil)) }
    }

    /// Max är tillbaka i appen.
    func clear() {
        ticker?.cancel()
        closing?.cancel()
        closing = nil
        lastDelivered = nil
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

    private struct Reply: Decodable { let text: String? }

    func wait(for chat: String, on server: Server) {
        wait(request: server.answerRequest(chat))
    }

    func wait(request: URLRequest) {
        session.getAllTasks { [session] old in
            old.forEach { $0.cancel() }
            session.downloadTask(with: request).resume()
        }
    }

    func cancel() {
        session.getAllTasks { $0.forEach { $0.cancel() } }
    }

    /// Kopplar ihop appen med förfrågan igen om iOS har startat om den.
    func reconnect(_ handled: @escaping () -> Void) {
        self.handled = handled
        _ = session
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard (downloadTask.response as? HTTPURLResponse)?.statusCode == 200,
              let data = try? Data(contentsOf: location),
              let text = (try? JSONDecoder().decode(Reply.self, from: data))?.text, !text.isEmpty
        else {
            MainActor.assumeIsolated { Island.shared.lost() }
            return
        }
        MainActor.assumeIsolated { Island.shared.answer(text) }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error, (error as? URLError)?.code != .cancelled else { return }
        MainActor.assumeIsolated { Island.shared.lost() }
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        handled?()
        handled = nil
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String, completionHandler: @escaping () -> Void) {
        guard identifier == AnswerWaiter.id else { return completionHandler() }
        AnswerWaiter.shared.reconnect(completionHandler)
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void) {
        if let raw = response.notification.request.content.userInfo["link"] as? String, let url = URL(string: raw) {
            NotificationCenter.default.post(name: .butlerOpenLink, object: url)
        }
        completionHandler()
    }
}
