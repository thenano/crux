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

    /// Same plan with each session's id derived from its date (at most one session a day), so a session logged on a
    /// day stays done when the plan is rebuilt, reshaped or restarted.
    public func keyed() -> Plan {
        let first = Int((start.timeIntervalSinceReferenceDate / 86_400).rounded(.down))
        var week = 0
        var copy = self
        for b in copy.blocks.indices {
            for w in copy.blocks[b].weeks.indices {
                copy.blocks[b].weeks[w].sessions = copy.blocks[b].weeks[w].sessions.map { session in
                    let day = first + week * 7 + session.day.rawValue - 1
                    let id = String(format: "%08X-0000-0000-0000-000000000000", day)
                    return Session(id: UUID(uuidString: id)!, day: session.day, items: session.items)
                }
                week += 1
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
        let first = calendar.startOfDay(for: start)
        let day = max(calendar.startOfDay(for: date), first)
        return calendar.dateComponents([.day], from: first, to: day).day! / 7
    }

    /// The first session on or after `date`'s day, with the day it falls on; nil once the plan is over.
    public func next(from date: Date, calendar: Calendar) -> (session: Session, date: Date)? {
        let first = calendar.startOfDay(for: start)
        let today = max(calendar.startOfDay(for: date), first)
        for (w, week) in weeks.enumerated().dropFirst(weekIndex(of: date, calendar)) {
            for session in week.sessions.sorted(by: { $0.day < $1.day }) {
                let offset = w * 7 + session.day.rawValue - Self.weekday(first, calendar).rawValue
                let day = calendar.date(byAdding: .day, value: offset, to: first)!
                if day >= today { return (session, day) }
            }
        }
        return nil
    }

    /// Start of the Monday of `date`'s week; plans start there so their weeks are Mon–Sun.
    public static func monday(of date: Date, calendar: Calendar) -> Date {
        let day = calendar.startOfDay(for: date)
        return calendar.date(byAdding: .day, value: 1 - weekday(day, calendar).rawValue, to: day)!
    }

    public static func weekday(_ date: Date, _ calendar: Calendar) -> Weekday {
        Weekday(rawValue: (calendar.component(.weekday, from: date) + 5) % 7 + 1)!
    }
}
