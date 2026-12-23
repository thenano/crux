import Domain
import Foundation
import UserNotifications

/// Local notifications through UserNotifications. Excluded from unit coverage (system I/O); what to send is
/// `Agenda.reminders`, tested.
public struct SystemNotifier: Notifier {
    public init() {}

    public func authorize() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    public func replace(_ reminders: [Reminder]) async {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        // Shown ones too: answered, out of date or erased by now, and Today asks what still stands.
        center.removeAllDeliveredNotifications()
        for reminder in reminders {
            let content = UNMutableNotificationContent()
            content.title = reminder.title
            content.body = reminder.body
            content.sound = .default
            let when = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: reminder.at)
            try? await center.add(
                UNNotificationRequest(
                    identifier: reminder.id, content: content,
                    trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false)))
        }
    }
}
