import Foundation
import UIKit
import UserNotifications

extension Notification.Name {
    static let butlerOpenLink = Notification.Name("se.butlern.openLink")
}

/// Lokala iOS-notiser som fungerar med gratis Apple-konto när svar eller kodjobb landar i bakgrunden.
@MainActor
enum LocalAlerts {
    private static var asked = false

    /// Frågar vänligt om lov första gången användaren skickar något (aldrig på parningsskärmen).
    static func prepare() {
        guard !asked else { return }
        asked = true
        Task {
            let center = UNUserNotificationCenter.current()
            let settings = await center.notificationSettings()
            guard settings.authorizationStatus == .notDetermined else { return }
            _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
        }
    }

    // När iOS startar appen kan klicket komma innan den första vyn har skapats.
    private static var pendingLink: URL?
    static func open(_ url: URL) {
        pendingLink = url
        NotificationCenter.default.post(name: .butlerOpenLink, object: nil)
    }

    static func takeLink() -> URL? {
        defer { pendingLink = nil }
        return pendingLink
    }

    /// Samma `id` ersätter en tidigare notis i stället för att lägga till en ny.
    static func notify(title: String, body: String, link: String?, id: String? = nil) async {
        guard UIApplication.shared.applicationState != .active else { return }
        let content = UNMutableNotificationContent()
        content.title = title.isEmpty ? "Butlern" : title
        content.body = body.count > 180 ? String(body.prefix(177)).trimmingCharacters(in: .whitespacesAndNewlines) + "…" : body
        content.sound = .default
        if let link { content.userInfo = ["link": link] }
        let request = UNNotificationRequest(identifier: id ?? "butlern-\(UUID().uuidString)", content: content, trigger: nil)
        try? await UNUserNotificationCenter.current().add(request)
    }

    static func clearDelivered() {
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
    }
}
