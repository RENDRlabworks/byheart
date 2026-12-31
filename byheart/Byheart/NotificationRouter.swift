import ByheartKit
import Foundation
import Observation
import UserNotifications

/// Remembers which quote a tapped notification or widget was about, until the library is on screen to open it.
@MainActor
@Observable
final class NotificationRouter: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationRouter()
    var opened: UUID?

    /// The version with a completion handler, because the async one can finish off the main thread, which UIKit does not allow.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let id = (response.notification.request.content.userInfo[DailyQuote.quoteKey] as? String).flatMap(UUID.init(uuidString:))
        Task { @MainActor in self.opened = id }
        completionHandler()
    }
}
