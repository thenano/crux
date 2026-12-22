import Foundation

public struct Session: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    public var day: Weekday
    public var items: [Prescription]

    public init(id: UUID, day: Weekday, items: [Prescription]) {
        self.id = id
        self.day = day
        self.items = items
    }
}

public struct Week: Hashable, Codable, Sendable {
    public var sessions: [Session]

    public init(sessions: [Session]) {
        self.sessions = sessions
    }
}

/// Mesocycle: a phase of the lead Program (the primary goal, else the highest role), or a deload week.
public struct Block: Hashable, Codable, Sendable {
    public var name: String
    public var type: PhaseType
    public var deload: Bool
    public var weeks: [Week]

    public init(name: String, type: PhaseType, deload: Bool = false, weeks: [Week]) {
        self.name = name
        self.type = type
        self.deload = deload
        self.weeks = weeks
    }
}

/// Macrocycle from start to the end of the lead Program.
public struct Plan: Hashable, Codable, Sendable {
    public var start: Date
    public var blocks: [Block]

    public init(start: Date, blocks: [Block]) {
        self.start = start
        self.blocks = blocks
    }

    public var weeks: [Week] { blocks.flatMap(\.weeks) }

    /// Changes every week in order, with its index across blocks.
    public mutating func editWeeks(_ edit: (Int, inout Week) -> Void) {
        var index = 0
        for b in blocks.indices {
            for w in blocks[b].weeks.indices {
                edit(index, &blocks[b].weeks[w])
                index += 1
            }
        }
    }

    /// Same plan with each session's id derived from its date (at most one session a day), so a session logged on a
    /// day stays done when the plan is rebuilt, reshaped or restarted.
    public func keyed() -> Plan {
        let first = Int((start.timeIntervalSinceReferenceDate / 86_400).rounded(.down))
        var copy = self
        copy.editWeeks { index, week in
            week.sessions = week.sessions.map { session in
                let day = first + index * 7 + session.day.rawValue - 1
                let id = String(format: "%08X-0000-0000-0000-000000000000", day)
                return Session(id: UUID(uuidString: id)!, day: session.day, items: session.items)
            }
        }
        return copy
    }

    /// Where a date falls: block, week within it, and week overall. Before the start counts as the first week.
    public struct Position: Hashable, Sendable {
        public let block: Int
        public let week: Int
        public let index: Int
    }

    public func position(at date: Date, calendar: Calendar) -> Position? {
        let index = weekIndex(of: date, calendar)
        var first = 0
        for (b, block) in blocks.enumerated() {
            if index < first + block.weeks.count { return Position(block: b, week: index - first, index: index) }
            first += block.weeks.count
        }
        return nil
    }

    func weekIndex(of date: Date, _ calendar: Calendar) -> Int {
        max(0, calendar.days(from: Self.firstDay(start, calendar: calendar), to: date)) / 7
    }

    /// The first session on or after `date`'s day, with the day it falls on; nil once the plan is over.
    public func next(from date: Date, calendar: Calendar) -> (session: Session, date: Date)? {
        let today = max(calendar.startOfDay(for: date), Self.firstDay(start, calendar: calendar))
        for (w, week) in weeks.enumerated().dropFirst(weekIndex(of: date, calendar)) {
            for session in week.sessions.sorted(by: { $0.day < $1.day }) {
                let day = self.date(week: w, day: session.day, calendar: calendar)
                if day >= today { return (session, day) }
            }
        }
        return nil
    }

    /// Start of `day` in plan week `week` (0-based), counted from the plan's first day.
    public func date(week: Int, day: Weekday, calendar: Calendar) -> Date {
        let first = Self.firstDay(start, calendar: calendar)
        return calendar.adding(days: week * 7 + day.rawValue - Weekday(first, calendar: calendar).rawValue, to: first)
    }

    /// The plan's first day: `start` is midnight where the plan was made, so further west it reads as the day before
    /// its Monday.
    public static func firstDay(_ start: Date, calendar: Calendar) -> Date {
        let monday = monday(of: calendar.adding(days: 3, to: start), calendar: calendar)
        let early = monday.timeIntervalSince(start)
        return (0..<Self.zones).contains(early) ? monday : calendar.startOfDay(for: start)
    }

    /// The widest gap between inhabited time zones that keeps a Monday start off the Sunday before it.
    static let zones: TimeInterval = 22 * 3_600

    /// Start of the Monday of `date`'s week; plans start there so their weeks are Mon–Sun.
    public static func monday(of date: Date, calendar: Calendar) -> Date {
        let day = calendar.startOfDay(for: date)
        return calendar.adding(days: 1 - Weekday(day, calendar: calendar).rawValue, to: day)
    }
}
