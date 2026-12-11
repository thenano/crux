import Domain
import Foundation

/// The Plan tab (design 7): the current block and week, a Mon–Sun strip, and this week's sessions.
public struct PlanWeek: Equatable, Sendable {
    public struct Day: Equatable, Sendable {
        public let weekday: Weekday
        public let planned: Bool
        public let done: Bool
        public let today: Bool
    }

    public struct Item: Equatable, Sendable {
        public let day: Weekday
        public let names: String
        public let done: Bool
    }

    /// One block of the whole plan, to inspect before reaching it.
    public struct Stage: Equatable, Sendable {
        public let name: String
        public let weeks: Int
        public let deload: Bool
        public let current: Bool
        /// Every exercise the block's first week uses, in session order.
        public let names: [String]
    }

    public let block: String
    public let deload: Bool
    /// 1-based week within the block, of `weeks`.
    public let week: Int
    public let weeks: Int
    public let days: [Day]
    public let sessions: [Item]
    /// Per week of the block: past weeks full, this week by sessions done, later weeks empty.
    public let progress: [Double]
    public let stages: [Stage]

    public init?(
        plan: Plan, at date: Date, done: Set<Session.ID>, names: [Exercise.ID: String], calendar: Calendar
    ) {
        guard let at = plan.position(at: date, calendar: calendar) else { return nil }
        let block = plan.blocks[at.block]
        let sessions = block.weeks[at.week].sessions.sorted { $0.day < $1.day }
        let today = Plan.weekday(date, calendar)
        self.block = block.name
        deload = block.deload
        week = at.week + 1
        weeks = block.weeks.count
        days = Weekday.allCases.map { day in
            let mine = sessions.filter { $0.day == day }
            return Day(
                weekday: day, planned: !mine.isEmpty, done: mine.contains { done.contains($0.id) }, today: day == today)
        }
        func unique(_ items: [Prescription]) -> [String] {
            var seen: [String] = []
            for name in items.map({ names[$0.exerciseID] ?? $0.exerciseID }) where !seen.contains(name) {
                seen.append(name)
            }
            return seen
        }
        self.sessions = sessions.map { session in
            Item(
                day: session.day, names: unique(session.items).joined(separator: ", "), done: done.contains(session.id))
        }
        stages = plan.blocks.enumerated().map { k, b in
            let first = b.weeks.prefix(1).flatMap(\.sessions).sorted { $0.day < $1.day }
            return Stage(
                name: b.name, weeks: b.weeks.count, deload: b.deload, current: k == at.block,
                names: unique(first.flatMap(\.items)))
        }
        let share =
            sessions.isEmpty ? 0 : Double(sessions.filter { done.contains($0.id) }.count) / Double(sessions.count)
        progress = block.weeks.indices.map { $0 < at.week ? 1 : $0 == at.week ? share : 0 }
    }
}
