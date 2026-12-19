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
    /// What she chose for her weak stretch (see `pattern`); nil until she does.
    public var choice: Choice?
    /// Her weak stretch while `choice` is set, kept current from her logs; nil when the pattern fades.
    public var weak: Stretch?
    /// When she last answered the suggestion; asked again only after a new period.
    public var asked: Date

    public enum Choice: String, Codable, Sendable {
        /// The deload lands on the week holding the stretch (after 2–4 hard weeks).
        case deload
        /// The stretch's days train as a weak day.
        case ease
    }

    public init(hormonal: Bool, periods: [Period] = [], answered: Date = .distantPast) {
        self.hormonal = hormonal
        self.periods = periods
        self.answered = answered
        asked = .distantPast
    }

    enum CodingKeys: String, CodingKey { case hormonal, periods, answered, choice, weak, asked }

    /// Logs saved before choices existed decode without it.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        hormonal = try c.decode(Bool.self, forKey: .hormonal)
        periods = try c.decode([Period].self, forKey: .periods)
        answered = try c.decode(Date.self, forKey: .answered)
        choice = try c.decodeIfPresent(Choice.self, forKey: .choice)
        weak = try c.decodeIfPresent(Stretch.self, forKey: .weak)
        asked = try c.decode(Date.self, forKey: .asked, default: .distantPast)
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
        let missedAt = calendar.adding(days: Self.missedDays, to: last.start)
        if !hormonal, now >= missedAt, answered < missedAt { flags.append(.missed) }
        if last.heavy, answered < last.start { flags.append(.heavy) }
        return flags
    }

    /// The period logged in the last `sameDays` days, if any.
    public func recent(now: Date, calendar: Calendar) -> Period? {
        periods.last.flatMap { calendar.days(from: $0.start, to: now) < Self.sameDays ? $0 : nil }
    }

    /// Stretch length: a week, from her report and Lattice's advice (practitioner); our assumption.
    public static let stretchDays = 7
    /// Cycles count as regular, so predictable, when each is within this many days of their mean (design).
    public static let drift = 3
    /// Whole cycles looked at, and how many must agree. Every stretch is tested, so chance clusters are likely with
    /// ~3 sessions a week: 3 of 4 rather than 2 of 3 (our assumption).
    public static let cycles = 4
    public static let agree = 3
    /// How far past the asked date predictions reach, so the stretch of the cycle running then is found.
    static let lookaheadDays = 60

    /// The last `cycles` whole cycles' starts plus the current one, when regular; never on hormonal contraception.
    func regularStarts(calendar: Calendar) -> [Date]? {
        guard !hormonal, periods.count > Self.cycles else { return nil }
        let starts = periods.suffix(Self.cycles + 1).map { calendar.startOfDay(for: $0.start) }
        let lengths = zip(starts, starts.dropFirst()).map { calendar.days(from: $0, to: $1) }
        let mean = Double(lengths.reduce(0, +)) / Double(lengths.count)
        return lengths.allSatisfy { abs(Double($0) - mean) <= Double(Self.drift) } ? starts : nil
    }

    /// Her own pattern, not a population rule: the stretch where `answer` fell, in at least `agree` of the last
    /// `cycles` regular cycles, at least twice as often as in the rest of that cycle. Most such cycles wins, then the
    /// most answers, then the earliest stretch.
    public func pattern(_ answer: Readiness, in logs: [SessionLog], calendar: Calendar) -> Stretch? {
        guard let starts = regularStarts(calendar: calendar) else { return nil }
        let cycles = Array(zip(starts, starts.dropFirst()))
        let scored = Stretch.all.map { stretch in
            let counts = cycles.map { start, next in
                let range = stretch.range(start: start, next: next, calendar: calendar)
                let answers = logs.filter { $0.date >= start && $0.date < next }.compactMap { log in
                    log.readiness.map { (inside: range.contains(log.date), match: $0 == answer) }
                }
                let inside = answers.filter(\.inside), outside = answers.filter { !$0.inside }
                let hitIn = inside.filter(\.match).count, hitOut = outside.filter(\.match).count
                return hitIn > 0 && hitIn * outside.count >= 2 * hitOut * inside.count ? hitIn : 0
            }
            return (stretch, cycles: counts.filter { $0 > 0 }.count, answers: counts.reduce(0, +))
        }
        let best = scored.filter { $0.cycles >= Self.agree }.max {
            ($0.cycles, $0.answers) < ($1.cycles, $1.answers)
        }
        return best?.0
    }

    /// Plan weeks (from `planStart`) holding the middle day of each predicted weak stretch, for the deload.
    public func deloadWeeks(planStart: Date, weeks: Int, calendar: Calendar) -> Set<Int> {
        guard choice == .deload, let weak else { return [] }
        let start = calendar.startOfDay(for: planStart)
        let end = calendar.adding(days: weeks * 7, to: start)
        return Set(
            ranges(weak, until: end, calendar: calendar).compactMap { range in
                let middle = calendar.adding(days: Self.stretchDays / 2, to: range.lowerBound)
                let day = calendar.days(from: start, to: middle)
                return day >= 0 ? day / 7 : nil
            })
    }

    /// Offer a choice for her weak stretch: once per period, until she picks one.
    public func suggests(weak: Stretch?) -> Bool {
        guard weak != nil, choice == nil, let last = periods.last else { return false }
        return asked < last.start
    }

    /// Whether `date` is in a predicted weak stretch she chose to ease.
    public func eases(_ date: Date, calendar: Calendar) -> Bool {
        guard choice == .ease, let weak else { return false }
        return ranges(weak, until: date, calendar: calendar).contains { $0.contains(date) }
    }

    /// Predicted starts after the last one (mean length), up to `until`.
    func predicted(until: Date, calendar: Calendar) -> [Date] {
        guard let starts = regularStarts(calendar: calendar) else { return [] }
        let mean = Int(
            (Double(calendar.days(from: starts[0], to: starts.last!)) / Double(Self.cycles))
                .rounded())
        return Array(
            sequence(first: starts.last!) { calendar.adding(days: mean, to: $0) }
                .prefix { $0 <= until })
    }

    /// The days `stretch` covers in each cycle from the current one up to `until`, by prediction.
    func ranges(_ stretch: Stretch, until: Date, calendar: Calendar) -> [Range<Date>] {
        let starts = predicted(until: calendar.adding(days: Self.lookaheadDays, to: until), calendar: calendar)
        return zip(starts, starts.dropFirst()).map { stretch.range(start: $0, next: $1, calendar: calendar) }
            .filter { $0.lowerBound <= until }
    }
}

/// A week of the cycle, counted from the period's start (first half) or back from the next one (second half), so
/// end-of-cycle symptoms line up even when lengths vary.
public enum Stretch: Hashable, Codable, Sendable {
    /// Days `n`…`n + 6` after the start (day 0 = first day of bleeding).
    case after(Int)
    /// The week ending `n` days before the next start.
    case before(Int)

    /// Both halves of a ~28-day cycle, a day apart.
    static let all = (0...7).map(Stretch.after) + (0...7).map(Stretch.before)

    func range(start: Date, next: Date, calendar: Calendar) -> Range<Date> {
        let (from, offset) =
            switch self {
            case .after(let n): (start, n)
            case .before(let n): (next, -n - Cycle.stretchDays)
            }
        let lower = calendar.adding(days: offset, to: from)
        return lower..<calendar.adding(days: Cycle.stretchDays, to: lower)
    }

    /// "days 1–7 of your cycle", "the week before your period".
    public var text: String {
        switch self {
        case .after(let n): "days \(n + 1)–\(n + Cycle.stretchDays) of your cycle"
        case .before(0): "the week before your period"
        case .before(let n): "\(n + Cycle.stretchDays)–\(n + 1) days before your period"
        }
    }
}
