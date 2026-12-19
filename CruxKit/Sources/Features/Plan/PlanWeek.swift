import Domain
import Foundation

/// The Plan tab: every block, and any week of the plan as Mon–Sun rows of a short focus and minutes.
public struct PlanWeek: Equatable, Sendable {
    public struct Day: Equatable, Sendable {
        public let weekday: Weekday
        public let date: Date
        public let today: Bool
        public let done: Bool
        /// The day's lead: its first climbing exercise, else its first; nil on a rest day.
        public let focus: String?
        /// The rest in brief: "max hangs, pull-up, mobility".
        public let extra: String
        public let minutes: Int
        /// Where it trains, and whether that's a crag day with no set length.
        public let place: String
        public let outside: Bool
    }

    /// One block of the whole plan; tapping it shows its first week.
    public struct Stage: Equatable, Sendable {
        public let name: String
        public let weeks: Int
        public let deload: Bool
        /// Holds today's week.
        public let current: Bool
        /// Holds the week on screen.
        public let shown: Bool
        /// Its first week, counted over the whole plan.
        public let first: Int
    }

    public let block: String
    public let deload: Bool
    /// The week on screen, from 0 over the whole plan, of `total`.
    public let index: Int
    public let total: Int
    /// The week on screen is this week.
    public let isCurrent: Bool
    public let days: [Day]
    public let stages: [Stage]

    /// Shows week `showing` (this week when nil); nil once the plan is over.
    public init?(
        plan: Plan, showing: Int? = nil, at date: Date, done: Set<Session.ID>, built: (Session) -> TodayPlan?,
        calendar: Calendar
    ) {
        guard let now = plan.position(at: date, calendar: calendar) else { return nil }
        let weeks = plan.blocks.flatMap { b in b.weeks.map { (b, $0) } }
        let index = min(showing ?? now.index, weeks.count - 1)
        let (block, week) = weeks[index]
        let today = Weekday(date, calendar: calendar)
        let start = calendar.startOfDay(for: plan.start)
        let offset = index * 7 - Weekday(start, calendar: calendar).rawValue
        self.block = block.name
        deload = block.deload
        self.index = index
        total = weeks.count
        isCurrent = index == now.index
        days = Weekday.allCases.map { day in
            let session = week.sessions.first { $0.day == day }
            let plan = session.flatMap(built)
            let summary = session.map { _ in Self.summary(plan) }
            return Day(
                weekday: day, date: calendar.date(byAdding: .day, value: offset + day.rawValue, to: start)!,
                today: index == now.index && day == today,
                done: session.map { done.contains($0.id) } ?? false, focus: summary?.focus,
                extra: summary?.extra ?? "", minutes: summary?.minutes ?? 0, place: plan?.location ?? "",
                outside: plan?.outside ?? false)
        }
        var first = 0
        stages = plan.blocks.enumerated().map { k, b in
            defer { first += b.weeks.count }
            return Stage(
                name: b.name, weeks: b.weeks.count, deload: b.deload, current: k == now.block,
                shown: (first..<(first + b.weeks.count)).contains(index), first: first)
        }
    }

    static func summary(_ plan: TodayPlan?) -> (focus: String, extra: String, minutes: Int) {
        if let plan, plan.outside, let climb = plan.parts.last?.rows.first {
            return (climb.name, "\(plan.minutes)m warm-up", plan.minutes)
        }
        guard let plan, let lead = plan.rows.first(where: { $0.kind == .climbing }) ?? plan.rows.first else {
            return ("Nothing fits here", "", 0)
        }
        let others = plan.rows.filter { $0 != lead }
        let main = others.filter { $0.kind != .care }.prefix(2).map { $0.name.lowercased() }
        let extra = main + (others.contains { $0.kind == .care } ? ["mobility"] : [])
        return (lead.name, extra.joined(separator: ", "), plan.minutes)
    }
}
