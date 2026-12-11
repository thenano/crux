import Foundation

/// A researched Program and the role its goal plays in the plan.
public struct PlannedProgram: Sendable {
    public let program: Program
    public let role: GoalRole

    public init(program: Program, role: GoalRole) {
        self.program = program
        self.role = role
    }
}

/// Work that didn't fit. Shown to the user to choose; never silently dropped.
public struct Tradeoff: Hashable, Sendable {
    public enum Reason: Hashable, Sendable {
        /// No day had room in the session length.
        case time
        /// The week's hard sets on this region were already at the limit.
        case regionLoad(Region)
    }

    public let week: Int
    public let programID: Program.ID
    public let items: [Prescription]
    public let reason: Reason
}

public struct Schedule: Hashable, Sendable {
    public let plan: Plan
    public let tradeoffs: [Tradeoff]
    /// Every exercise the plan uses, keyed by the ids its sessions reference (merged and de-clashed).
    public let library: [Exercise.ID: Exercise]
}

/// Lays any number of Programs onto the user's week by goal role. The primary (else highest role) sets blocks and
/// deloads; the rest follow its deloads. Same movements merge across Programs, the higher role's dose winning. Each
/// region has a weekly hard-set limit shared by all Programs. What doesn't fit comes back as `tradeoffs`.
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
        _ goals: [PlannedProgram], days: Set<Weekday>, minutesPerSession: Int, start: Date,
        budget: RegionBudget = RegionBudget(), conditions: Set<Region> = []
    ) -> Schedule {
        let (library, programs) = Self.merge(goals)
        guard let lead = programs.first(where: { $0.role == .primary }) ?? programs.min(by: { $0.role < $1.role })
        else { return Schedule(plan: Plan(start: start, blocks: []), tradeoffs: [], library: [:]) }
        let leadWeeks = primaryWeeks(lead.program)
        let byPriority = programs.enumerated().sorted { ($0.element.role, $0.offset) < ($1.element.role, $1.offset) }
            .map(\.element)

        var tradeoffs: [Tradeoff] = []
        var built: [Week] = []
        for (index, leadSpec) in leadWeeks.enumerated() {
            var weekly: [(PlannedProgram, WeekSpec)] = []
            for planned in byPriority {
                if planned.program.id == lead.program.id {
                    weekly.append((planned, leadSpec))
                } else if let spec = week(index, of: planned) {
                    weekly.append((planned, leadSpec.deload ? Self.deload(of: spec) : spec))
                }
            }
            let allotted = Self.allot(weekly, library: library, budget: budget, conditions: conditions)
            tradeoffs += allotted.over.map {
                Tradeoff(week: index, programID: $0.program, items: $0.items, reason: .regionLoad($0.region))
            }
            let placed = place(
                allotted.kept, lead: lead.program.id, leadSessions: leadSpec.sessions, days: days.sorted(),
                minutes: minutesPerSession, inputOrder: programs.map(\.program.id))
            tradeoffs += placed.unplaced.map { Tradeoff(week: index, programID: $0.0, items: $0.1, reason: .time) }
            built.append(Week(sessions: placed.sessions.map { Session(id: makeID(), day: $0.0, items: $0.1) }))
        }

        var blocks: [Block] = []
        for (spec, week) in zip(leadWeeks, built) {
            if let last = blocks.last, last.name == spec.name, last.deload == spec.deload {
                blocks[blocks.count - 1].weeks.append(week)
            } else {
                blocks.append(Block(name: spec.name, deload: spec.deload, weeks: [week]))
            }
        }
        return Schedule(plan: Plan(start: start, blocks: blocks), tradeoffs: tradeoffs, library: library)
    }

    struct Allotment {
        var kept: [(PlannedProgram, WeekSpec)] = []
        var over: [(program: Program.ID, region: Region, items: [Prescription])] = []
    }

    /// In priority order: drops items already planned this week (merged movements) and moves items that would push a
    /// region past its weekly limit into `over`.
    static func allot(
        _ weekly: [(PlannedProgram, WeekSpec)], library: [Exercise.ID: Exercise], budget: RegionBudget,
        conditions: Set<Region>
    ) -> Allotment {
        var result = Allotment()
        var load: [Region: Double] = [:]
        var seen: Set<Exercise.ID> = []
        for (planned, var spec) in weekly {
            var kept: [Prescription] = []
            var over: [Region: [Prescription]] = [:]
            for item in spec.items where seen.insert(item.exerciseID).inserted {
                let perSession = library[item.exerciseID].map { budget.load(of: item, exercise: $0) } ?? [:]
                let added = perSession.mapValues { $0 * Double(spec.sessions) }
                if let region = added.keys.sorted().first(where: {
                    load[$0, default: 0] + added[$0]! > budget.limit(for: $0, conditions: conditions)
                }) {
                    over[region, default: []].append(item)
                } else {
                    for (region, sets) in added { load[region, default: 0] += sets }
                    kept.append(item)
                }
            }
            result.over += over.keys.sorted().map { (planned.program.id, $0, over[$0]!) }
            spec.items = kept
            result.kept.append((planned, spec))
        }
        return result
    }

    /// The lead's sessions spread over `days`; the rest, in input order, join a session with room, else take a free
    /// day (not accessories), else come back unplaced. Empty days are left out.
    func place(
        _ allotted: [(PlannedProgram, WeekSpec)], lead: Program.ID, leadSessions: Int, days: [Weekday], minutes: Int,
        inputOrder: [Program.ID]
    ) -> (sessions: [(Weekday, [Prescription])], unplaced: [(Program.ID, [Prescription])]) {
        let specs = Dictionary(uniqueKeysWithValues: allotted.map { ($0.0.program.id, $0) })
        let limit = Duration.seconds(minutes * 60)
        var sessions: [Weekday: [Prescription]] = [:]
        for day in Self.spread(leadSessions, over: days) { sessions[day] = specs[lead]!.1.items }
        var unplaced: [(Program.ID, [Prescription])] = []
        for id in inputOrder where id != lead {
            guard let (planned, spec) = specs[id], !spec.items.isEmpty else { continue }
            var candidates = Self.spread(spec.sessions, over: days)
            candidates += days.filter { !candidates.contains($0) }
            if planned.role == .accessory { candidates = candidates.filter { sessions[$0] != nil } }
            var placed = 0
            for day in candidates where placed < spec.sessions {
                let items = sessions[day, default: []] + spec.items
                guard duration(of: items) <= limit else { continue }
                sessions[day] = items
                placed += 1
            }
            unplaced += Array(repeating: (id, spec.items), count: spec.sessions - placed)
        }
        return (
            sessions.keys.sorted().compactMap { day in sessions[day]!.isEmpty ? nil : (day, sessions[day]!) }, unplaced
        )
    }

    struct WeekSpec: Equatable {
        var name: String
        var deload: Bool
        var sessions: Int
        var items: [Prescription]
    }

    /// A non-lead Program's week; maintenance repeats its last week for as long as the plan runs.
    func week(_ index: Int, of planned: PlannedProgram) -> WeekSpec? {
        let weeks = Self.weeks(of: planned.program)
        if index < weeks.count { return weeks[index] }
        return planned.role == .maintenance ? weeks.last : nil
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
