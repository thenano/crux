import Foundation

/// Which reminders and calendar the user keeps. Reminders are on until turned off; the calendar is opt-in.
public struct Alerts: Hashable, Codable, Sendable {
    public var sessions = true
    public var followUps = true
    public var recap = true
    public var calendar = false

    public init() {}
}

/// A planned session placed in time. A crag day takes the whole day.
public struct Slot: Hashable, Sendable {
    public let id: Session.ID
    public var start: Date
    public var end: Date
    public let allDay: Bool
    public let place: String

    public init(id: Session.ID, start: Date, end: Date, allDay: Bool, place: String) {
        self.id = id
        self.start = start
        self.end = end
        self.allDay = allDay
        self.place = place
    }
}

/// Time taken in another calendar.
public struct Busy: Hashable, Sendable {
    public let interval: DateInterval
    public let title: String

    public init(_ interval: DateInterval, title: String) {
        self.interval = interval
        self.title = title
    }
}

/// A local notification. Text stays generic: lock screens show it, so never pain, conditions, cycle or exercises.
public struct Reminder: Hashable, Sendable {
    public enum Kind: String, Sendable { case session, followUp, recap }
    public let kind: Kind
    public let at: Date
    public let title: String
    public let body: String

    public var id: String { "\(kind.rawValue)-\(Int(at.timeIntervalSinceReferenceDate))" }
}

/// The next `days` of the plan in time: calendar slots, clashes, free slots and reminders.
public struct Agenda: Sendable {
    /// How far ahead the calendar and reminders reach; iOS caps pending notifications.
    public static let days = 14
    /// Session reminders go this long before the start.
    public static let lead = 60
    /// Follow-ups wait for the morning; free slots stay within the waking day.
    public static let morning = 9 * 60
    public static let evening = 21 * 60
    public static let recap = (day: Weekday.sunday, at: 19 * 60)
    static let step = 15

    let calendar: Calendar
    let locale: Locale

    public init(calendar: Calendar, locale: Locale = .current) {
        self.calendar = calendar
        self.locale = locale
    }

    /// Sessions from `now`'s day on, not yet done, at their usual or moved start; `length` in minutes.
    public func slots(
        _ plan: Plan, setup: Setup, done: Set<Session.ID>, length: (Session) -> Int, from now: Date
    ) -> [Slot] {
        let first = calendar.startOfDay(for: plan.start)
        let today = calendar.startOfDay(for: now)
        let last = calendar.adding(days: Self.days, to: today)
        let lead = Weekday(first, calendar: calendar).rawValue
        return plan.weeks.enumerated().flatMap { w, week in
            week.sessions.compactMap { session -> Slot? in
                let day = calendar.adding(days: w * 7 + session.day.rawValue - lead, to: first)
                guard day >= today, day < last, !done.contains(session.id) else { return nil }
                let place = setup.location(for: session)
                let minutes = setup.sessionStarts[session.id] ?? setup.profile.start(on: session.day)
                let start = calendar.date(byAdding: .minute, value: minutes, to: day)!
                let crag = place?.isCrag == true
                return Slot(
                    id: session.id, start: start,
                    end: crag ? start : start.addingTimeInterval(Double(length(session)) * 60), allDay: crag,
                    place: place?.name ?? "")
            }
        }
    }

    /// The first busy time overlapping `slot`; a crag day has no set time to clash.
    public func clash(_ slot: Slot, busy: [Busy]) -> Busy? {
        guard !slot.allDay else { return nil }
        return busy.first { $0.interval.start < slot.end && $0.interval.end > slot.start }
    }

    /// The free start nearest `slot`'s on the same day, between 06:00 and 22:00; nil if none.
    public func free(for slot: Slot, busy: [Busy]) -> Date? {
        let day = calendar.startOfDay(for: slot.start)
        let length = slot.end.timeIntervalSince(slot.start)
        let usual = slot.start.timeIntervalSince(day) / 60
        return stride(from: 6 * 60, through: Self.evening, by: Self.step)
            .map { calendar.date(byAdding: .minute, value: $0, to: day)! }
            .filter { start in
                let moved = Slot(id: slot.id, start: start, end: start + length, allDay: false, place: slot.place)
                return start + length <= calendar.date(byAdding: .minute, value: Self.evening + 60, to: day)!
                    && clash(moved, busy: busy) == nil
            }
            .min { abs($0.timeIntervalSince(day) / 60 - usual) < abs($1.timeIntervalSince(day) / 60 - usual) }
    }

    /// What to notify, after `now` and within `days`: session starts, a due follow-up, the Sunday recap.
    public func reminders(_ slots: [Slot], alerts: Alerts, followUp: Date?, now: Date) -> [Reminder] {
        var all: [Reminder] = []
        if alerts.sessions {
            all += slots.map { slot in
                slot.allDay
                    ? Reminder(
                        kind: .session, at: slot.start.addingTimeInterval(-Double(Self.lead) * 60),
                        title: "Crag day", body: slot.place)
                    : Reminder(
                        kind: .session, at: slot.start.addingTimeInterval(-Double(Self.lead) * 60),
                        title: "Training at \(time(slot.start))",
                        body:
                            "\(Profile.label(minutes: Int(slot.end.timeIntervalSince(slot.start) / 60))) at \(slot.place)"
                    )
            }
        }
        if alerts.followUps, let due = followUp {
            all.append(
                Reminder(
                    kind: .followUp, at: waking(due), title: "How did your last session go?",
                    body: "A quick check is waiting."))
        }
        if alerts.recap {
            let today = calendar.startOfDay(for: now)
            all += (0..<Self.days).map { calendar.adding(days: $0, to: today) }
                .filter { Weekday($0, calendar: calendar) == Self.recap.day }
                .map { day in
                    Reminder(
                        kind: .recap, at: calendar.date(byAdding: .minute, value: Self.recap.at, to: day)!,
                        title: "Your week", body: "See how it went.")
                }
        }
        let last = calendar.adding(days: Self.days, to: calendar.startOfDay(for: now))
        return all.filter { $0.at > now && $0.at < last }.sorted { $0.at < $1.at }
    }

    /// The days the calendar and reminders cover, from `now`'s.
    public func window(from now: Date) -> DateInterval {
        let today = calendar.startOfDay(for: now)
        return DateInterval(start: today, end: calendar.adding(days: Self.days, to: today))
    }

    /// What to save and delete so the Crux calendar holds `want` and nothing else.
    public static func changes(_ want: [Slot], have: [Slot]) -> (save: [Slot], delete: [Session.ID]) {
        let wanted = Set(want.map(\.id))
        return (want.filter { !have.contains($0) }, have.map(\.id).filter { !wanted.contains($0) })
    }

    /// `date`, or the next morning when it falls at night.
    func waking(_ date: Date) -> Date {
        let day = calendar.startOfDay(for: date)
        let minutes = Int(date.timeIntervalSince(day) / 60)
        if minutes < Self.morning { return calendar.date(byAdding: .minute, value: Self.morning, to: day)! }
        if minutes > Self.evening {
            return calendar.date(byAdding: .minute, value: Self.morning, to: calendar.adding(days: 1, to: day))!
        }
        return date
    }

    func time(_ date: Date) -> String {
        date.formatted(
            Date.FormatStyle(
                date: .omitted, time: .shortened, locale: locale, calendar: calendar, timeZone: calendar.timeZone))
    }
}
