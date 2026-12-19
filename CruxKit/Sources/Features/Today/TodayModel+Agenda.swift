import Domain
import Foundation

/// Reminders and the Crux calendar: what the user turns on, and clashes moved or kept.
extension TodayModel {
    /// Asks for calendar access, then keeps the Crux calendar; declined leaves it off.
    public func addCalendar() async {
        guard let keeper else { return }
        guard await keeper.calendars.authorize() else {
            await usage.record(.calendarDenied)
            return
        }
        await commit(.calendarAdded, reschedule: false) { $0.alerts.calendar = true }
    }

    /// Stops keeping the calendar and deletes it.
    public func removeCalendar() async {
        await commit(.calendarRemoved, reschedule: false) { $0.alerts.calendar = false }
        await keeper?.calendars.remove()
    }

    public func toggle(alert: WritableKeyPath<Alerts, Bool>) async {
        await commit(.alertToggled, reschedule: false) { $0.alerts[keyPath: alert].toggle() }
    }

    /// One session to another start that day, for a clash.
    public func move(_ slot: Slot, to start: Date) async {
        let minutes = Int(start.timeIntervalSince(calendar.startOfDay(for: start)) / 60)
        await commit(.clashMoved, reschedule: false) { $0.sessionStarts[slot.id] = minutes }
    }

    /// A clash the user keeps: not offered again while the app runs.
    public func keep(_ slot: Slot) {
        kept.insert(slot.id)
        Task { await usage.record(.clashKept) }
    }
}
