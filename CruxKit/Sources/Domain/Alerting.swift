import Foundation

/// Local notifications.
public protocol Notifier: Sendable {
    /// Asks the user once; true when allowed.
    func authorize() async -> Bool
    /// Replaces every reminder, waiting or shown, with `reminders`.
    func replace(_ reminders: [Reminder]) async
}

/// The user's calendars: busy times in others, and Crux's own calendar of planned sessions.
public protocol CalendarStore: Sendable {
    /// Asks for full access once; true when allowed.
    func authorize() async -> Bool
    /// Timed events in other calendars overlapping `interval`.
    func busy(in interval: DateInterval) async -> [Busy]
    /// Sessions in the Crux calendar overlapping `interval`.
    func entries(in interval: DateInterval) async -> [Slot]
    /// Adds `slot` to the Crux calendar, or updates its event.
    func save(_ slot: Slot) async
    func delete(_ id: Session.ID) async
    /// Deletes the Crux calendar and its events.
    func remove() async
}
