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
    /// Training days that only take core, mobility and care (no climbing or finger work), at their own length. Unset:
    /// none.
    public var lightDays: Set<Weekday>?
    public var lightMinutes: Int?
    /// Max test, optional: most kg added for a 10 s two-hand hang on a 20 mm edge.
    public var hangMaxKg: Double?
    /// Max test, optional: heaviest one-hand lift from a 20 mm edge.
    public var liftMaxKg: Double?
    /// Usual start per training day, in minutes after midnight. Unset day: `defaultStart`.
    public var starts: [Weekday: Int]?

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

extension Profile {
    /// A light day's length when none was picked.
    public static let defaultLightMinutes = 30

    /// Light days that are training days.
    public var light: Set<Weekday> { (lightDays ?? []).intersection(days) }

    /// How long `day`'s session may run.
    public func minutes(on day: Weekday) -> Int {
        light.contains(day) ? lightMinutes ?? Self.defaultLightMinutes : minutesPerSession
    }

    /// "45 min", "1 h", "1 h 30".
    public static func label(minutes: Int) -> String {
        minutes < 60 ? "\(minutes) min" : "\(minutes / 60) h" + (minutes % 60 == 0 ? "" : " \(minutes % 60)")
    }

    /// 18:00, when the user hasn't picked a start.
    public static let defaultStart = 18 * 60

    /// When `day`'s session usually starts, in minutes after midnight.
    public func start(on day: Weekday) -> Int { starts?[day] ?? Self.defaultStart }

    public var fingerGate: FingerGate? { Self.fingerGate(ageBand, experience) }

    public static func fingerGate(_ ageBand: AgeBand, _ experience: Experience) -> FingerGate? {
        ageBand == .under18 ? .growing : experience == .new ? .newClimber : nil
    }
}
