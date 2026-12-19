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
        /// Contraindicated while this region is injured.
        case injury(Region)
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

/// Lays any number of Programs onto the user's week by goal role. The primary (else highest role) sets the blocks; all
/// Programs share one 3:1 deload grid (`deloadOn` can shift a deload a week). Same movements merge across Programs, the higher role's dose winning. Each
/// region has a weekly hard-set limit shared by all Programs. What doesn't fit comes back as `tradeoffs`.
public struct Planner: Sendable {
    /// Hard weeks between shared deloads.
    public static let deloadEvery = 3
    /// Plan weeks a deload should land on when it can: one hard week early or late (her weak stretch, `Cycle`).
    public var deloadOn: Set<Int> = []
    public var timing: SessionTiming
    let makeID: @Sendable () -> UUID

    public init(timing: SessionTiming = SessionTiming(), makeID: @escaping @Sendable () -> UUID) {
        self.timing = timing
        self.makeID = makeID
    }

    public func schedule(
        _ goals: [PlannedProgram], days: Set<Weekday>, minutesPerSession: Int, start: Date,
        budget: RegionBudget = RegionBudget(), conditions: Set<Region> = [], weeks: Int? = nil,
        cragDays: Set<Weekday> = []
    ) -> Schedule {
        let byRole = goals.enumerated().sorted { ($0.element.role, $0.offset) < ($1.element.role, $1.offset) }
        let (library, programs) = Self.merge(byRole.map(\.element))
        guard let lead = programs.first(where: { $0.role == .primary }) ?? programs.min(by: { $0.role < $1.role })
        else { return Schedule(plan: Plan(start: start, blocks: []), tradeoffs: [], library: [:]) }
        let slots = leadWeeks(weeks.map { fitted(lead.program, to: $0) } ?? lead.program)

        var tradeoffs: [Tradeoff] = []
        var built: [Week] = []
        for (index, slot) in slots.enumerated() {
            let leadSpec = slot.spec
            let weekly = programs.compactMap { planned -> ProgramWeek? in
                if planned.program.id == lead.program.id { return ProgramWeek(planned, leadSpec) }
                return week(slot.step, of: planned).map {
                    ProgramWeek(planned, leadSpec.deload ? Self.deload(of: $0) : $0)
                }
            }
            let allotted = Self.allot(weekly, library: library, budget: budget, conditions: conditions)
            tradeoffs += allotted.over.map {
                Tradeoff(week: index, programID: $0.program, items: $0.items, reason: .regionLoad($0.region))
            }
            tradeoffs += allotted.unsafe.map {
                Tradeoff(week: index, programID: $0.program, items: $0.items, reason: .injury($0.region))
            }
            let placed = place(
                allotted.kept, lead: lead.program.id, leadSessions: leadSpec.sessions, days: days.sorted(),
                minutes: minutesPerSession, library: library, crag: cragDays)
            tradeoffs += placed.unplaced.map { Tradeoff(week: index, programID: $0.0, items: $0.1, reason: .time) }
            built.append(Week(sessions: placed.sessions.map { Session(id: makeID(), day: $0.0, items: $0.1) }))
        }

        return Schedule(
            plan: Plan(start: start, blocks: Self.blocks(slots.map(\.spec), built)), tradeoffs: tradeoffs,
            library: library)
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
        var over: [(program: Program.ID, region: Region, items: [Prescription])] = []
        var unsafe: [(program: Program.ID, region: Region, items: [Prescription])] = []
    }

    /// In priority order: drops items already planned this week (merged movements), moves items contraindicated by an
    /// injured region into `unsafe`, and items that would push a region past its weekly limit into `over`.
    static func allot(
        _ weekly: [ProgramWeek], library: [Exercise.ID: Exercise], budget: RegionBudget,
        conditions: Set<Region>
    ) -> Allotment {
        var result = Allotment()
        var load: [Region: Double] = [:]
        var seen: Set<Exercise.ID> = []
        for var week in weekly {
            var kept: [Prescription] = []
            var over: [Region: [Prescription]] = [:]
            var unsafe: [Region: [Prescription]] = [:]
            for item in week.spec.items where seen.insert(item.exerciseID).inserted {
                if let region = library[item.exerciseID]?.contraindications.intersection(conditions).min() {
                    unsafe[region, default: []].append(item)
                    continue
                }
                let perSession = library[item.exerciseID].map { budget.load(of: item, exercise: $0) } ?? [:]
                let added = perSession.mapValues { $0 * Double(week.spec.sessions) }
                if let region = added.keys.sorted().first(where: {
                    load[$0, default: 0] + added[$0]! > budget.limit(for: $0, conditions: conditions)
                }) {
                    over[region, default: []].append(item)
                } else {
                    for (region, sets) in added { load[region, default: 0] += sets }
                    kept.append(item)
                }
            }
            result.over += over.keys.sorted().map { (week.id, $0, over[$0]!) }
            result.unsafe += unsafe.keys.sorted().map { (week.id, $0, unsafe[$0]!) }
            week.spec.items = kept
            result.kept.append(week)
        }
        return result
    }

    /// The lead's sessions spread over `days`, off crag days when enough others are free; the rest, in priority order,
    /// join a session with room, else take a free day, else come back unplaced, crag days last. Accessories go last as
    /// add-ons (`addOns`). A crag day only warms up (`CragDay`), so hard work goes elsewhere when the week allows; a
    /// crag day left empty still gets the lead's session to warm up from. Empty days are left out.
    func place(
        _ allotted: [ProgramWeek], lead: Program.ID, leadSessions: Int, days: [Weekday], minutes: Int,
        library: [Exercise.ID: Exercise], crag: Set<Weekday> = []
    ) -> (sessions: [(Weekday, [Prescription])], unplaced: [(Program.ID, [Prescription])]) {
        let limit = Duration.seconds(minutes * 60)
        let off = days.filter { !crag.contains($0) }
        let outside = days.filter { crag.contains($0) }
        let leadItems = allotted.first { $0.id == lead }!.spec.items
        var sessions: [Weekday: [Prescription]] = [:]
        let leadDays =
            off.count >= leadSessions
            ? Self.spread(leadSessions, over: off) : off + Self.spread(leadSessions - off.count, over: outside)
        for day in leadDays { sessions[day] = leadItems }
        var unplaced: [(Program.ID, [Prescription])] = []
        let others = allotted.filter { $0.id != lead && !$0.spec.items.isEmpty }
        for week in others where week.role != .accessory {
            let spec = week.spec
            var candidates = Self.spread(spec.sessions, over: off)
            candidates += (off + outside).filter { !candidates.contains($0) }
            var placed = 0
            for day in candidates where placed < spec.sessions {
                let items = sessions[day, default: []] + spec.items
                guard length(of: items, library) <= limit else { continue }
                sessions[day] = items
                placed += 1
            }
            unplaced += Array(repeating: (week.id, spec.items), count: spec.sessions - placed)
        }
        unplaced += addOns(
            others.filter { $0.role == .accessory }, into: &sessions, days: off + outside, limit: limit,
            library: library, crag: crag)
        for day in outside where sessions[day] == nil && !leadItems.isEmpty { sessions[day] = leadItems }
        return (
            sessions.keys.sorted().compactMap { day in sessions[day]!.isEmpty ? nil : (day, sessions[day]!) }, unplaced
        )
    }

    /// Accessories (base strength, mobility) go in one item at a time, taking turns across Programs so each area gets
    /// some, into the sessions with the most room, up to their sessions a week. What finds no room then fills one free
    /// day as its own session. Items placed fewer times than asked come back per Program.
    func addOns(
        _ weeks: [ProgramWeek], into sessions: inout [Weekday: [Prescription]], days: [Weekday], limit: Duration,
        library: [Exercise.ID: Exercise], crag: Set<Weekday> = []
    ) -> [(Program.ID, [Prescription])] {
        let longest = weeks.map(\.spec.items.count).max() ?? 0
        let turns = (0..<longest).flatMap { k in weeks.filter { k < $0.spec.items.count }.map { ($0, $0.spec.items[k]) }
        }
        // Crag days only warm up, so add-ons there would never run.
        let trained = sessions.keys.sorted().filter { !crag.contains($0) }
        let free = days.first { sessions[$0] == nil && !crag.contains($0) }
        var short: [Program.ID: [Prescription]] = [:]
        var left: [(ProgramWeek, Prescription)] = []
        for (week, item) in turns {
            let roomiest = trained.sorted { length(of: sessions[$0]!, library) < length(of: sessions[$1]!, library) }
            var placed = 0
            for day in roomiest where placed < week.spec.sessions {
                guard length(of: sessions[day]! + [item], library) <= limit else { continue }
                sessions[day]!.append(item)
                placed += 1
            }
            if placed == 0 {
                left.append((week, item))
            } else if placed < week.spec.sessions {
                short[week.id, default: []].append(item)
            }
        }
        for (week, item) in left {
            if let free, length(of: sessions[free, default: []] + [item], library) <= limit {
                sessions[free, default: []].append(item)
                if week.spec.sessions == 1 { continue }
            }
            short[week.id, default: []].append(item)
        }
        return weeks.compactMap { w in short[w.id].map { (w.id, $0) } }
    }

    func length(of items: [Prescription], _ library: [Exercise.ID: Exercise]) -> Duration {
        items.reduce(Duration.zero) { $0 + timing.length(of: $1, exercise: library[$1.exerciseID]) }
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

    /// A non-lead Program's week; maintenance repeats its last week for as long as the plan runs.
    func week(_ index: Int, of planned: PlannedProgram) -> WeekSpec? {
        let weeks = Self.weeks(of: planned.program)
        if index < weeks.count { return weeks[index] }
        return planned.role == .maintenance ? weeks.last : nil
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
        guard !deloadOn.isEmpty else { return hard == Self.deloadEvery }
        if deloadOn.contains(index) { return hard >= Self.deloadEvery - 1 }
        return hard == Self.deloadEvery + 1 || (hard == Self.deloadEvery && !deloadOn.contains(index + 1))
    }

    /// A Program's weeks in order. Its own deloads give way to the shared grid (one rhythm across Programs, and one
    /// to align with a cycle); a deload or taper that ends it stays.
    static func weeks(of program: Program) -> [WeekSpec] {
        program.phases.enumerated().filter { !$1.deload || $0 == program.phases.count - 1 }.flatMap { _, phase in
            Array(
                repeating: WeekSpec(
                    name: phase.name, type: phase.type, deload: phase.deload, sessions: phase.sessionsPerWeek,
                    items: phase.items
                ),
                count: phase.weeks
            )
        }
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
