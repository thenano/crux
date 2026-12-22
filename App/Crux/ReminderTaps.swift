import UserNotifications

/// A tapped reminder opens the screen that asks its question. Set as the delegate before launch ends, so a tap that
/// starts Crux counts too.
@MainActor final class ReminderTaps: NSObject, UNUserNotificationCenterDelegate {
    var opened: () -> Void = {}

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        Task { @MainActor in opened() }
        completionHandler()
    }
}
