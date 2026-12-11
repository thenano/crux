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
    public var deload: Bool
    public var weeks: [Week]

    public init(name: String, deload: Bool = false, weeks: [Week]) {
        self.name = name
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
}
