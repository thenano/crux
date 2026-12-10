import Foundation

/// Side-program sessions that didn't fit the user's days or session length. Shown for consent, never auto-added.
public struct Unplaced: Hashable, Sendable {
    public let week: Int
    public let programID: Program.ID
    public let items: [Prescription]
}

public struct Schedule: Hashable, Sendable {
    public let plan: Plan
    public let unplaced: [Unplaced]
}

/// Lays Programs onto the user's week. The first Program is primary and sets the blocks; the rest are side
/// Programs that join existing sessions when they fit, else take a free day, else come back as `unplaced`.
/// Adds a deload week after every `deloadEvery` hard weeks unless the Program deloads first.
public struct Planner: Sendable {
    public var deloadEvery: Int
    public var secondsPerRep: Duration
    let makeID: @Sendable () -> UUID

    public init(
        deloadEvery: Int = 3, secondsPerRep: Duration = .seconds(3), makeID: @escaping @Sendable () -> UUID
    ) {
        self.deloadEvery = deloadEvery
        self.secondsPerRep = secondsPerRep
        self.makeID = makeID
    }

    public func schedule(
        _ programs: [Program], days: Set<Weekday>, minutesPerSession: Int, start: Date
    ) -> Schedule {
        guard let primary = programs.first else { return Schedule(plan: Plan(start: start, blocks: []), unplaced: []) }
        let weeks = primaryWeeks(primary)
        let sides = programs.dropFirst().map { ($0.id, Self.weeks(of: $0)) }
        let order = days.sorted()
        let budget = Duration.seconds(minutesPerSession * 60)

        var unplaced: [Unplaced] = []
        var built: [Week] = []
        for (index, spec) in weeks.enumerated() {
            var sessions: [Weekday: [Prescription]] = [:]
            for day in Self.spread(spec.sessions, over: order) { sessions[day] = spec.items }
            for (id, sideWeeks) in sides where index < sideWeeks.count {
                let side = sideWeeks[index]
                var candidates = Self.spread(side.sessions, over: order)
                candidates += order.filter { !candidates.contains($0) }
                var placed = 0
                for day in candidates where placed < side.sessions {
                    let items = (sessions[day] ?? []) + side.items
                    guard duration(of: items) <= budget else { continue }
                    sessions[day] = items
                    placed += 1
                }
                for _ in placed..<side.sessions {
                    unplaced.append(Unplaced(week: index, programID: id, items: side.items))
                }
            }
            built.append(
                Week(sessions: sessions.keys.sorted().map { Session(id: makeID(), day: $0, items: sessions[$0]!) })
            )
        }

        var blocks: [Block] = []
        for (spec, week) in zip(weeks, built) {
            if let last = blocks.last, last.name == spec.name, last.deload == spec.deload {
                blocks[blocks.count - 1].weeks.append(week)
            } else {
                blocks.append(Block(name: spec.name, deload: spec.deload, weeks: [week]))
            }
        }
        return Schedule(plan: Plan(start: start, blocks: blocks), unplaced: unplaced)
    }

    struct WeekSpec: Equatable {
        var name: String
        var deload: Bool
        var sessions: Int
        var items: [Prescription]
    }

    func primaryWeeks(_ program: Program) -> [WeekSpec] {
        var result: [WeekSpec] = []
        var hard = 0
        for week in Self.weeks(of: program) {
            if week.deload {
                hard = 0
            } else if hard == deloadEvery, let last = result.last {
                result.append(Self.deload(of: last))
                hard = 0
            }
            result.append(week)
            hard += week.deload ? 0 : 1
        }
        return result
    }

    static func weeks(of program: Program) -> [WeekSpec] {
        program.phases.flatMap { phase in
            Array(
                repeating: WeekSpec(
                    name: phase.name, deload: phase.deload, sessions: phase.sessionsPerWeek, items: phase.items
                ),
                count: phase.weeks
            )
        }
    }

    /// Same week at half the sets (rounded up).
    static func deload(of week: WeekSpec) -> WeekSpec {
        var items = week.items
        for i in items.indices { items[i].sets = (items[i].sets + 1) / 2 }
        return WeekSpec(name: "Deload", deload: true, sessions: week.sessions, items: items)
    }

    /// `count` days spread evenly across `days` (sorted).
    static func spread(_ count: Int, over days: [Weekday]) -> [Weekday] {
        guard !days.isEmpty else { return [] }
        let n = min(count, days.count)
        return (0..<n).map { days[$0 * days.count / n] }
    }

    /// Rough session length: every set's work plus its rest.
    func duration(of items: [Prescription]) -> Duration {
        items.reduce(.zero) { total, item in
            let work: Duration =
                switch item.dose {
                case .time(let t): t
                case .reps(let n): secondsPerRep * n
                }
            return total + (work + item.rest) * item.sets
        }
    }
}
