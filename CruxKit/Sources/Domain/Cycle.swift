import Foundation

/// Opt-in period tracking. Stays on this phone; never sent to AI. Evidence: design/cycle-research.md.
public struct Cycle: Hashable, Codable, Sendable {
    public struct Period: Hashable, Codable, Sendable {
        public var start: Date
        public var heavy: Bool

        public init(start: Date, heavy: Bool = false) {
            self.start = start
            self.heavy = heavy
        }
    }

    /// Hormonal contraception: no predictable window, and missed bleeds can be expected, so neither the pattern nor
    /// the missed-period flag applies.
    public var hormonal: Bool
    /// Oldest first.
    public var periods: [Period]
    /// When the user last answered a flag; only flags raised after it show.
    public var answered: Date
    /// The user confirmed easing the predicted weak window (see `pattern`).
    public var ease: Bool
    /// When the user last answered the ease suggestion; asked again only after a new period.
    public var asked: Date

    public init(hormonal: Bool, periods: [Period] = [], answered: Date = .distantPast) {
        self.hormonal = hormonal
        self.periods = periods
        self.answered = answered
        ease = false
        asked = .distantPast
    }

    enum CodingKeys: String, CodingKey { case hormonal, periods, answered, ease, asked }

    /// Logs saved before easing existed decode without it.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        hormonal = try c.decode(Bool.self, forKey: .hormonal)
        periods = try c.decode([Period].self, forKey: .periods)
        answered = try c.decode(Date.self, forKey: .answered)
        ease = try c.decodeIfPresent(Bool.self, forKey: .ease) ?? false
        asked = try c.decodeIfPresent(Date.self, forKey: .asked) ?? .distantPast
    }
}

/// A reason to see a clinician. Education, not diagnosis.
public enum CycleFlag: Hashable, Sendable {
    /// No period for 3 months: the primary REDs flag (Mountjoy 2023, IOC consensus).
    case missed
    /// Heavy bleeding raises iron-deficiency risk (Bruinvels 2016; Pedlar 2018).
    case heavy
}

extension Cycle {
    /// Days without a period that count as missed (≥ 3 months; Mountjoy 2023).
    public static let missedDays = 90
    /// A tap this soon after the last start is the same period, not a new one.
    public static let sameDays = 10

    public func flags(now: Date, calendar: Calendar) -> [CycleFlag] {
        guard let last = periods.last else { return [] }
        var flags: [CycleFlag] = []
        let missedAt = calendar.date(byAdding: .day, value: Self.missedDays, to: last.start)!
        if !hormonal, now >= missedAt, answered < missedAt { flags.append(.missed) }
        if last.heavy, answered < last.start { flags.append(.heavy) }
        return flags
    }

    /// The period logged in the last `sameDays` days, if any.
    public func recent(now: Date, calendar: Calendar) -> Period? {
        periods.last.flatMap { days(from: $0.start, to: now, calendar: calendar) < Self.sameDays ? $0 : nil }
    }

    /// Days before the predicted period that make the weak window: her report and Lattice's late-luteal advice
    /// (practitioner); the size is our assumption.
    public static let windowDays = 7
    /// Cycles count as regular, so predictable, when each is within this many days of their mean (design).
    public static let drift = 3

    /// The last 3 whole cycles' starts, when there are 3 and they're regular; never on hormonal contraception.
    func regularStarts(calendar: Calendar) -> [Date]? {
        guard !hormonal, periods.count >= 4 else { return nil }
        let starts = periods.suffix(4).map { calendar.startOfDay(for: $0.start) }
        let lengths = zip(starts, starts.dropFirst()).map { days(from: $0, to: $1, calendar: calendar) }
        let mean = Double(lengths.reduce(0, +)) / Double(lengths.count)
        return lengths.allSatisfy { abs(Double($0) - mean) <= Double(Self.drift) } ? starts : nil
    }

    /// Her own pattern, not a population rule: in at least 2 of the last 3 regular cycles, "weak" answers fell in the
    /// week before the next period, at least twice as often as in the rest of that cycle.
    public func pattern(_ logs: [SessionLog], calendar: Calendar) -> Bool {
        guard let starts = regularStarts(calendar: calendar) else { return false }
        let hits = zip(starts, starts.dropFirst()).filter { start, next in
            let window = calendar.date(byAdding: .day, value: -Self.windowDays, to: next)!
            let answers = logs.filter { $0.date >= start && $0.date < next }.compactMap { log in
                log.readiness.map { (inside: log.date >= window, weak: $0 == .weak) }
            }
            let inside = answers.filter(\.inside), outside = answers.filter { !$0.inside }
            let weakIn = inside.filter(\.weak).count, weakOut = outside.filter(\.weak).count
            return weakIn > 0 && weakIn * outside.count >= 2 * weakOut * inside.count
        }
        return hits.count >= 2
    }

    /// Whether `date` falls in the predicted weak window of the current cycle (next start from the mean length).
    public func window(contains date: Date, calendar: Calendar) -> Bool {
        guard let starts = regularStarts(calendar: calendar) else { return false }
        let mean = Double(days(from: starts[0], to: starts[3], calendar: calendar)) / 3
        let next = calendar.date(byAdding: .day, value: Int(mean.rounded()), to: starts[3])!
        let from = calendar.date(byAdding: .day, value: -Self.windowDays, to: next)!
        return date >= from && date < next
    }

    func days(from: Date, to: Date, calendar: Calendar) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: from), to: calendar.startOfDay(for: to)).day!
    }
}
