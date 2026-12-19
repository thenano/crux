import Domain
import EventKit
import Foundation

/// Calendars through EventKit: a "Crux" calendar of sessions, busy times read from the others. Excluded from unit
/// coverage (system I/O); what to change is `Agenda.changes`, tested. Event text stays generic: calendars sync off the
/// device.
public actor SystemCalendar: CalendarStore {
    static let title = "Crux"
    /// The id of the calendar Crux created: only that one is ever written to or deleted, never a user's own "Crux".
    static let key = "cruxCalendarID"
    let store = EKEventStore()
    let defaults = UserDefaults.standard

    public init() {}

    public func authorize() async -> Bool { (try? await store.requestFullAccessToEvents()) ?? false }

    var allowed: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }

    var crux: EKCalendar? {
        defaults.string(forKey: Self.key).flatMap(store.calendar(withIdentifier:))
    }

    func own() throws -> EKCalendar {
        if let crux { return crux }
        let calendar = EKCalendar(for: .event, eventStore: store)
        calendar.title = Self.title
        calendar.source = store.defaultCalendarForNewEvents?.source ?? store.sources.first { $0.sourceType == .local }
        try store.saveCalendar(calendar, commit: true)
        defaults.set(calendar.calendarIdentifier, forKey: Self.key)
        return calendar
    }

    func events(in interval: DateInterval, calendars: [EKCalendar]?) -> [EKEvent] {
        guard allowed else { return [] }
        return store.events(
            matching: store.predicateForEvents(withStart: interval.start, end: interval.end, calendars: calendars))
    }

    public func busy(in interval: DateInterval) async -> [Busy] {
        let others = store.calendars(for: .event).filter { $0.calendarIdentifier != crux?.calendarIdentifier }
        return events(in: interval, calendars: others).filter { !$0.isAllDay }.map {
            Busy(DateInterval(start: $0.startDate, end: max($0.startDate, $0.endDate)), title: $0.title ?? "")
        }
    }

    static func id(_ event: EKEvent) -> Session.ID? {
        guard let url = event.url, url.scheme == "crux", url.host() == "session" else { return nil }
        return UUID(uuidString: url.lastPathComponent)
    }

    public func entries(in interval: DateInterval) async -> [Slot] {
        guard let crux else { return [] }
        return events(in: interval, calendars: [crux]).compactMap { event in
            Self.id(event).map {
                Slot(
                    id: $0, start: event.startDate, end: event.isAllDay ? event.startDate : event.endDate,
                    allDay: event.isAllDay, place: event.location ?? "")
            }
        }
    }

    func event(_ id: Session.ID) -> EKEvent? {
        guard let crux else { return nil }
        let window = DateInterval(start: .now.addingTimeInterval(-86_400), duration: Double(Agenda.days + 2) * 86_400)
        return events(in: window, calendars: [crux]).first { Self.id($0) == id }
    }

    public func save(_ slot: Slot) async {
        guard allowed, let calendar = try? own() else { return }
        let event = event(slot.id) ?? EKEvent(eventStore: store)
        event.calendar = calendar
        event.title = slot.allDay ? "Crux · Crag day" : "Crux · Training"
        event.location = slot.place
        event.url = URL(string: "crux://session/\(slot.id.uuidString)")
        event.isAllDay = slot.allDay
        event.startDate = slot.start
        event.endDate = slot.end
        try? store.save(event, span: .thisEvent, commit: true)
    }

    public func delete(_ id: Session.ID) async {
        guard let event = event(id) else { return }
        try? store.remove(event, span: .thisEvent, commit: true)
    }

    public func remove() async {
        guard allowed, let crux else { return }
        try? store.removeCalendar(crux, commit: true)
        defaults.removeObject(forKey: Self.key)
    }
}
