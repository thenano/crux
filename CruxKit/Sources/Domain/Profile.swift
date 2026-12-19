public enum AgeBand: String, CaseIterable, Codable, Sendable {
    case under18, adult, over40, over55
}

public enum Experience: String, CaseIterable, Codable, Sendable {
    case new, intermediate, advanced
}

/// Why isolated finger work is held back.
public enum FingerGate: Sendable {
    case newClimber, growing
}

/// Stores the minimum: no name, email or birthdate. Sex, weight, cycle only when opted in.
public struct Profile: Hashable, Codable, Sendable {
    public var ageBand: AgeBand
    public var experience: Experience
    public var grades: [Grade]
    public var days: Set<Weekday>
    public var minutesPerSession: Int
    public var locations: [Location]
    public var weightKg: Double?
    /// Period tracking, when opted in; nil otherwise.
    public var cycle: Cycle?
    /// Not training regularly in the last 3 months: the plan's first weeks start lighter (losses grow with time off:
    /// Bosquet 2013). Unset: training.
    public var detrained: Bool?

    public init(
        ageBand: AgeBand, experience: Experience, grades: [Grade], days: Set<Weekday>,
        minutesPerSession: Int, locations: [Location], weightKg: Double? = nil, cycle: Cycle? = nil
    ) {
        self.ageBand = ageBand
        self.experience = experience
        self.grades = grades
        self.days = days
        self.minutesPerSession = minutesPerSession
        self.locations = locations
        self.weightKg = weightKg
        self.cycle = cycle
    }
}

/// ISO weekday, Monday = 1.
public enum Weekday: Int, CaseIterable, Codable, Sendable, Comparable {
    case monday = 1, tuesday, wednesday, thursday, friday, saturday, sunday

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

extension Profile {
    public var fingerGate: FingerGate? {
        ageBand == .under18 ? .growing : experience == .new ? .newClimber : nil
    }
}
