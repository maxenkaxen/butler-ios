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
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            guard settings.authorizationStatus == .notDetermined else { return }
            center.requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
        }
    }

    static func notify(title: String, body: String, link: String?) {
        guard UIApplication.shared.applicationState != .active else { return }
        let content = UNMutableNotificationContent()
        content.title = title.isEmpty ? "Butlern" : title
        content.body = body.count > 180 ? String(body.prefix(177)).trimmingCharacters(in: .whitespacesAndNewlines) + "…" : body
        content.sound = .default
        if let link { content.userInfo = ["link": link] }
        let request = UNNotificationRequest(identifier: "butlern-\(UUID().uuidString)", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    static func clearDelivered() {
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
    }
}
