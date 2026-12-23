import Foundation

/// A researched Program and the role its goal plays in the plan.
public struct PlannedProgram: Sendable {
    public let program: Program
    public let role: GoalRole
    /// For an injury: its Program follows the user's phase, not the calendar.
    public let stage: RehabStage?

    public init(program: Program, role: GoalRole, stage: RehabStage? = nil) {
        self.program = program
        self.role = role
        self.stage = stage
    }
}

/// Work that didn't fit. Shown to the user to choose; never silently dropped.
public struct Tradeoff: Hashable, Sendable {
    public enum Reason: Hashable, Sendable {
        /// No day had room in the session length.
        case time
        /// More sessions a week than there are training days to take them.
        case days
        /// Contraindicated while this region is injured.
        case injury(Region)
        /// Neither it nor an alternative runs with the equipment at this day's place.
        case equipment(Weekday)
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
    /// Each Program's exercises, by the same ids.
    public var members: [Program.ID: Set<Exercise.ID>] = [:]
}

/// Lays any number of Programs onto the user's week by goal role. The primary (else highest role) sets the blocks; all
/// Programs share one 3:1 deload grid (`deloadOn` can shift a deload a week). Same movements merge across Programs, the
/// higher role's dose winning. What doesn't fit comes back as `tradeoffs`.
public struct Planner: Sendable {
    /// Hard weeks between shared deloads.
    public static let deloadEvery = 3
    /// Plan weeks a deload should land on when it can: one hard week early or late (her weak stretch, `Cycle`).
    public var deloadOn: Set<Int> = []
    /// Whether each week up to this one was a deload: rebuilding never moves one already trained.
    public var lived: [Bool] = []
    public var timing: SessionTiming
    let makeID: @Sendable () -> UUID

    public init(timing: SessionTiming = SessionTiming(), makeID: @escaping @Sendable () -> UUID) {
        self.timing = timing
        self.makeID = makeID
    }

    public func schedule(
        _ goals: [PlannedProgram], days: Set<Weekday>, minutesPerSession: Int, start: Date,
        conditions: Set<Region> = [], weeks: Int? = nil,
        cragDays: Set<Weekday> = [], places: [Weekday: Set<Equipment>] = [:], light: Set<Weekday> = [],
        lightMinutes: Int = Profile.defaultLightMinutes
    ) -> Schedule {
        let byRole = goals.enumerated().sorted { ($0.element.role, $0.offset) < ($1.element.role, $1.offset) }
        let (library, programs) = Self.merge(byRole.map(\.element))
        guard let lead = programs.first(where: { $0.role == .primary }) ?? programs.min(by: { $0.role < $1.role })
        else { return Schedule(plan: Plan(start: start, blocks: []), tradeoffs: [], library: [:]) }
        let slots = leadWeeks(weeks.map { fitted(lead.program, to: $0) } ?? lead.program)

        var tradeoffs: [Tradeoff] = []
        var built: [Week] = []
        var specs: [WeekSpec] = []
        for (index, slot) in slots.enumerated() {
            let leadSpec = Self.staged(lead, at: index).map { slot.spec.deload ? Self.deload(of: $0) : $0 } ?? slot.spec
            specs.append(leadSpec)
            let weekly = programs.compactMap { planned -> ProgramWeek? in
                if planned.program.id == lead.program.id { return ProgramWeek(planned, leadSpec) }
                return (Self.staged(planned, at: index) ?? week(slot.step, of: planned)).map {
                    ProgramWeek(planned, leadSpec.deload ? Self.deload(of: $0) : $0)
                }
            }
            let allotted = Self.allot(weekly, library: library, conditions: conditions)
            tradeoffs += allotted.unsafe.map {
                Tradeoff(week: index, programID: $0.program, items: $0.items, reason: .injury($0.region))
            }
            var placer = Placement(
                library: library, timing: timing, minutes: minutesPerSession, crag: cragDays, places: places,
                light: light.subtracting(cragDays), lightMinutes: lightMinutes)
            let placed = placer.place(
                allotted.kept, lead: lead.program.id, leadSessions: leadSpec.sessions, days: days.sorted())
            tradeoffs += placed.unplaced.map { Tradeoff(week: index, programID: $0.0, items: $0.1, reason: $0.2) }
            tradeoffs += placer.missing.map {
                Tradeoff(week: index, programID: $0.0, items: $0.2, reason: .equipment($0.1))
            }
            built.append(Week(sessions: placed.sessions.map { Session(id: makeID(), day: $0.0, items: $0.1) }))
        }

        return Schedule(
            plan: Plan(start: start, blocks: Self.blocks(specs, built)), tradeoffs: tradeoffs,
            library: library,
            members: programs.reduce(into: [:]) { $0[$1.program.id] = Set($1.program.exercises.map(\.id)) })
    }

    /// One Program's share of a plan week.
    struct ProgramWeek {
        let id: Program.ID
        let role: GoalRole
        var spec: WeekSpec

        init(_ planned: PlannedProgram, _ spec: WeekSpec) {
            id = planned.program.id
            role = planned.role
            self.spec = spec
        }
    }

    struct Allotment {
        var kept: [ProgramWeek] = []
        var unsafe: [(program: Program.ID, region: Region, items: [Prescription])] = []
    }

    /// In priority order: drops items already planned this week (merged movements). An item contraindicated by an
    /// injured region runs as its first safe alternative, else goes into `unsafe`; no place can swap to an unsafe one.
    static func allot(
        _ weekly: [ProgramWeek], library: [Exercise.ID: Exercise], conditions: Set<Region>
    ) -> Allotment {
        var result = Allotment()
        var seen: Set<Exercise.ID> = []
        for var week in weekly {
            var kept: [Prescription] = []
            var unsafe: [Region: [Prescription]] = [:]
            let harms = { (id: Exercise.ID) in library[id]?.contraindications.intersection(conditions).min() }
            for var item in week.spec.items where seen.insert(item.exerciseID).inserted {
                item.alternatives.removeAll { harms($0) != nil }
                guard let region = harms(item.exerciseID) else {
                    kept.append(item)
                    continue
                }
                let safe = item.alternatives.first { library[$0]?.mode == item.dose.mode && !seen.contains($0) }
                if let safe {
                    seen.insert(safe)
                    item.run(as: safe)
                    kept.append(item)
                } else {
                    unsafe[region, default: []].append(item)
                }
            }
            result.unsafe += unsafe.keys.sorted().map { (week.id, $0, unsafe[$0]!) }
            week.spec.items = kept
            result.kept.append(week)
        }
        return result
    }

    /// Consecutive weeks with the same phase name, type and deload flag form one block.
    static func blocks(_ specs: [WeekSpec], _ weeks: [Week]) -> [Block] {
        var blocks: [Block] = []
        for (spec, week) in zip(specs, weeks) {
            if let last = blocks.last, last.name == spec.name, last.type == spec.type, last.deload == spec.deload {
                blocks[blocks.count - 1].weeks.append(week)
            } else {
                blocks.append(Block(name: spec.name, type: spec.type, deload: spec.deload, weeks: [week]))
            }
        }
        return blocks
    }

    struct WeekSpec: Equatable {
        var name: String
        var type: PhaseType
        var deload: Bool
        var sessions: Int
        var items: [Prescription]
    }

    /// A non-lead Program's week; one shorter than the plan repeats its last working week.
    func week(_ index: Int, of planned: PlannedProgram) -> WeekSpec? {
        let weeks = Self.weeks(of: planned.program)
        return index < weeks.count ? weeks[index] : weeks.last { !$0.deload } ?? weeks.last
    }

    /// An injury's plan week, by the phase it's in; nil for any other goal.
    static func staged(_ planned: PlannedProgram, at index: Int) -> WeekSpec? {
        let phases = planned.program.phases.filter { !$0.deload }
        guard let stage = planned.stage, !phases.isEmpty else { return nil }
        return week(of: phases[stage.phase(at: index, in: phases)])
    }

    /// Stretches or squeezes the hard phases in proportion, then nudges the longest so the plan, recovery weeks
    /// included, ends as near `weeks` as it can; every phase keeps at least a week.
    func fitted(_ program: Program, to weeks: Int) -> Program {
        var p = program
        let hard = p.phases.indices.filter { !p.phases[$0].deload }
        let total = max(1, hard.map { p.phases[$0].weeks }.reduce(0, +))
        let share = Double(weeks) * Double(total) / Double(max(1, Self.weeks(of: p).count))
        for i in hard {
            p.phases[i].weeks = max(1, Int((Double(p.phases[i].weeks) * share / Double(total)).rounded()))
        }
        var best = p
        for _ in 0..<(2 * weeks) {
            let diff = weeks - leadWeeks(p).count
            if abs(diff) < abs(weeks - leadWeeks(best).count) { best = p }
            guard diff != 0,
                let k = hard.filter({ diff > 0 || p.phases[$0].weeks > 1 }).max(by: {
                    p.phases[$0].weeks < p.phases[$1].weeks
                })
            else { break }
            p.phases[k].weeks += diff > 0 ? 1 : -1
        }
        return best
    }

    /// A plan week: what the lead Program does, and which of its weeks (`step`) every Program is on. A shared
    /// deload repeats the step before it, lighter, so every Program pauses rather than losing a week.
    struct GridWeek {
        var spec: WeekSpec
        var step: Int
    }

    /// The lead's weeks on the shared grid: a deload after every `deloadEvery` hard weeks, for all Programs.
    func leadWeeks(_ program: Program) -> [GridWeek] {
        var result: [GridWeek] = []
        var hard = 0
        for (step, week) in Self.weeks(of: program).enumerated() {
            if week.deload {  // only a Program's final deload or taper is left (`weeks(of:)`)
                hard = 0
            } else if due(hard: hard, at: result.count), let last = result.last {
                result.append(GridWeek(spec: Self.deload(of: last.spec), step: last.step))
                hard = 0
            }
            result.append(GridWeek(spec: week, step: step))
            hard += week.deload ? 0 : 1
        }
        return result
    }

    /// Every `deloadEvery` hard weeks; with `deloadOn`, one early to land on it, or one late when the next week is it.
    func due(hard: Int, at index: Int) -> Bool {
        if lived.indices.contains(index) { return lived[index] }
        guard !deloadOn.isEmpty else { return hard == Self.deloadEvery }
        if deloadOn.contains(index) { return hard >= Self.deloadEvery - 1 }
        return hard == Self.deloadEvery + 1 || (hard == Self.deloadEvery && !deloadOn.contains(index + 1))
    }

    /// A Program's weeks in order. Its own deloads give way to the shared grid (one rhythm across Programs, and one
    /// to align with a cycle); a deload or taper that ends it stays.
    static func weeks(of program: Program) -> [WeekSpec] {
        program.phases.enumerated().filter { !$1.deload || $0 == program.phases.count - 1 }.flatMap { _, phase in
            Array(repeating: week(of: phase), count: phase.weeks)
        }
    }

    static func week(of phase: ProgramPhase) -> WeekSpec {
        WeekSpec(
            name: phase.name, type: phase.type, deload: phase.deload, sessions: phase.sessionsPerWeek,
            items: phase.items)
    }

    /// Same week at half the sets (rounded up).
    static func deload(of week: WeekSpec) -> WeekSpec {
        var items = week.items
        for i in items.indices { items[i].sets = (items[i].sets + 1) / 2 }
        return WeekSpec(name: "Deload", type: .deload, deload: true, sessions: week.sessions, items: items)
    }

    /// `count` days spread evenly across `days` (sorted).
    static func spread(_ count: Int, over days: [Weekday]) -> [Weekday] {
        guard !days.isEmpty else { return [] }
        let n = min(count, days.count)
        return (0..<n).map { days[$0 * days.count / n] }
    }
}
