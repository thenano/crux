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

    public init(hormonal: Bool, periods: [Period] = [], answered: Date = .distantPast) {
        self.hormonal = hormonal
        self.periods = periods
        self.answered = answered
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

    func days(from: Date, to: Date, calendar: Calendar) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: from), to: calendar.startOfDay(for: to)).day!
    }
}
