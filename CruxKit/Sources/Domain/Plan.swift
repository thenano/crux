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

public enum BlockFocus: String, Codable, Sendable {
    case base, strength, power, powerEndurance, performance, deload
}

/// 3–4 week mesocycle.
public struct Block: Hashable, Codable, Sendable {
    public var focus: BlockFocus
    public var weeks: [Week]

    public init(focus: BlockFocus, weeks: [Week]) {
        self.focus = focus
        self.weeks = weeks
    }
}

/// Macrocycle from start to the primary goal.
public struct Plan: Hashable, Codable, Sendable {
    public var start: Date
    public var blocks: [Block]

    public init(start: Date, blocks: [Block]) {
        self.start = start
        self.blocks = blocks
    }

    public var weeks: [Week] { blocks.flatMap(\.weeks) }
}
