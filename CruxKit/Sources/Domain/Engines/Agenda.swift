import Foundation

/// Which reminders and calendar the user keeps. Reminders are on until turned off; the calendar is opt-in.
public struct Alerts: Hashable, Codable, Sendable {
    public var sessions = true
    public var followUps = true
    public var recap = true
    /// Asks whether a due period came; only with period tracking on.
    public var period = true
    public var calendar = false

    public init() {}

    enum CodingKeys: String, CodingKey { case sessions, followUps, recap, period, calendar }

    /// Switches saved before the period one decode with it on.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sessions = try c.decode(Bool.self, forKey: .sessions)
        followUps = try c.decode(Bool.self, forKey: .followUps)
        recap = try c.decode(Bool.self, forKey: .recap)
        period = try c.decode(Bool.self, forKey: .period, default: true)
        calendar = try c.decode(Bool.self, forKey: .calendar)
    }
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

extension Slot {
    /// The same entry: an all-day event reads back at midnight, and its id already names its day.
    func shows(_ other: Slot) -> Bool {
        guard allDay, other.allDay else { return self == other }
        return id == other.id && place == other.place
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
    public enum Kind: String, Sendable { case session, followUp, recap, period }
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
    /// Free slots start 06:00 to 21:00 and end by 22:00.
    static let earliest = 6 * 60
    static let latest = evening + 60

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
        let window = window(from: now)
        return plan.weeks.enumerated().flatMap { w, week in
            week.sessions.compactMap { session -> Slot? in
                let day = plan.date(week: w, day: session.day, calendar: calendar)
                guard window.start <= day, day < window.end, !done.contains(session.id) else { return nil }
                let place = setup.location(for: session)
                let minutes = setup.sessionStarts[session.id] ?? setup.profile.start(on: session.day)
                let start = calendar.date(minutes: minutes, on: day)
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
        let length = slot.end.timeIntervalSince(slot.start)
        let usual = calendar.minutes(of: slot.start)
        let latest = calendar.date(minutes: Self.latest, on: slot.start)
        return stride(from: Self.earliest, through: Self.evening, by: Self.step)
            .map { (minutes: $0, start: calendar.date(minutes: $0, on: slot.start)) }
            .filter { option in
                let moved = Slot(
                    id: slot.id, start: option.start, end: option.start + length, allDay: false, place: slot.place)
                return moved.end <= latest && clash(moved, busy: busy) == nil
            }
            .min { abs($0.minutes - usual) < abs($1.minutes - usual) }?.start
    }

    /// What to notify, after `now` and within `days`: session starts, a due follow-up, the Sunday recap. Days to ask
    /// about a due period reach further, as she may not open Crux before then.
    public func reminders(
        _ slots: [Slot], alerts: Alerts, followUp: Date?, cycle: Cycle? = nil, now: Date
    ) -> [Reminder] {
        var all: [Reminder] = []
        if alerts.sessions {
            all += slots.map { slot in
                let at = slot.start.addingTimeInterval(-Double(Self.lead) * 60)
                let length = Profile.label(minutes: Int(slot.end.timeIntervalSince(slot.start) / 60))
                return slot.allDay
                    ? Reminder(kind: .session, at: at, title: "Crag day", body: slot.place)
                    : Reminder(
                        kind: .session, at: at, title: "Training at \(time(slot.start))",
                        body: "\(length) at \(slot.place)")
            }
        }
        if alerts.followUps, let due = followUp {
            all.append(
                Reminder(
                    kind: .followUp, at: waking(due), title: "How did your last session go?",
                    body: "A quick check is waiting."))
        }
        let window = window(from: now)
        if alerts.recap {
            all += (0..<Self.days).map { calendar.adding(days: $0, to: window.start) }
                .filter { Weekday($0, calendar: calendar) == Self.recap.day }
                .map { day in
                    Reminder(
                        kind: .recap, at: calendar.date(minutes: Self.recap.at, on: day),
                        title: "Your week", body: "See how it went.")
                }
        }
        all = all.filter { $0.at < window.end }
        if alerts.period, let cycle {
            all += cycle.reminders(calendar: calendar).map { day in
                Reminder(
                    kind: .period, at: calendar.date(minutes: Self.morning, on: day), title: "Did it come?",
                    body: "Tap to log it.")
            }
        }
        return all.filter { $0.at > now }.sorted { $0.at < $1.at }
    }

    /// The days the calendar and reminders cover, from `now`'s.
    public func window(from now: Date) -> DateInterval {
        let today = calendar.startOfDay(for: now)
        return DateInterval(start: today, end: calendar.adding(days: Self.days, to: today))
    }

    /// What to save and delete so the Crux calendar holds `want` and nothing else.
    public static func changes(_ want: [Slot], have: [Slot]) -> (save: [Slot], delete: [Session.ID]) {
        let wanted = Set(want.map(\.id))
        return (
            want.filter { slot in !have.contains { $0.shows(slot) } }, have.map(\.id).filter { !wanted.contains($0) }
        )
    }

    /// `date`, or the next morning when it falls at night.
    func waking(_ date: Date) -> Date {
        let minutes = calendar.minutes(of: date)
        if minutes < Self.morning { return calendar.date(minutes: Self.morning, on: date) }
        if minutes > Self.evening {
            return calendar.date(minutes: Self.morning, on: calendar.adding(days: 1, to: date))
        }
        return date
    }

    func time(_ date: Date) -> String {
        date.formatted(
            Date.FormatStyle(
                date: .omitted, time: .shortened, locale: locale, calendar: calendar, timeZone: calendar.timeZone))
    }
}
