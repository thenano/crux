import Foundation

/// ISO weekday, Monday = 1.
public enum Weekday: Int, CaseIterable, Codable, Sendable, Comparable {
    case monday = 1, tuesday, wednesday, thursday, friday, saturday, sunday

    public init(_ date: Date, calendar: Calendar) {
        self.init(rawValue: (calendar.component(.weekday, from: date) + 5) % 7 + 1)!
    }

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }

    /// "Monday"; for matching what people type and for labels.
    public var name: String {
        ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"][rawValue - 1]
    }

    /// "Mon".
    public var short: String { String(name.prefix(3)) }
}
