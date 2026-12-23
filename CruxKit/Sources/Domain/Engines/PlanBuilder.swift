import Foundation

/// The plan for a setup: each goal's Program with its picks (`Variety`), removals, finger gate, care flags and set
/// offset, scheduled together (`Planner`), and ramped in after time off.
public struct PlanBuilder: Sendable {
    public let plan: Plan
    public let library: [Exercise.ID: Exercise]
    /// The lead goal's Program, for Today's heading.
    public let title: String
    public let tradeoffs: [Tradeoff]

    /// Each Program's exercises, by the library's ids.
    public let members: [Program.ID: Set<Exercise.ID>]

    public var parts: (Plan, [Exercise.ID: Exercise], String, [Tradeoff], [Program.ID: Set<Exercise.ID>]) {
        (plan, library, title, tradeoffs, members)
    }

    public static func build(_ setup: Setup, _ programs: [Program], now: Date, calendar: Calendar) -> PlanBuilder {
        let planned = setup.planned.compactMap { goal in
            programs.first { $0.id == goal.programID }.map {
                var program = Variety(start: setup.start, goal: goal.id).apply(
                    to: $0, available: setup.equipment, swaps: setup.swaps, others: programs)
                let gated = Set(program.exercises.filter(Self.gate(setup).isSatisfied(by:)).map(\.id))
                let modes = program.exercises.reduce(into: [:]) { $0[$1.id] = $1.mode }
                program.editItems { item in
                    item.alternatives.removeAll(where: gated.contains)
                    let open = item.alternatives.first { modes[$0] == item.dose.mode }
                    if gated.contains(item.exerciseID), let open { item.run(as: open) }
                    item.care = goal.role.isHealth
                    if goal.role != .rehab { item.sets = VolumeRule.sets(item.sets, offset: setup.sets) }
                }
                for p in program.phases.indices {
                    program.phases[p].items.removeAll {
                        setup.removed.contains($0.slot) || gated.contains($0.exerciseID)
                    }
                }
                return PlannedProgram(
                    program: program, role: goal.role, stage: setup.stage(of: goal, now: now, calendar: calendar))
            }
        }
        let title = planned.sorted { Self.lead($0) < Self.lead($1) }.prefix(1).map(\.program.goal).joined()
        var planner = Planner(makeID: UUID.init)
        planner.deloadOn =
            setup.profile.cycle?.deloadWeeks(
                planStart: setup.start, weeks: setup.weeks ?? Setup.weekRange.upperBound, calendar: calendar) ?? []
        planner.lived = setup.lived
        let schedule = planner.schedule(
            planned, days: setup.profile.days, minutesPerSession: setup.profile.minutesPerSession, start: setup.start,
            conditions: setup.injuredRegions(in: programs), weeks: setup.weeks, cragDays: setup.cragDays,
            places: setup.profile.days.reduce(into: [:]) { $0[$1] = setup.location(on: $1)?.available },
            light: setup.profile.light, lightMinutes: setup.profile.lightMinutes ?? Profile.defaultLightMinutes)
        var plan = Self.dayEdits(
            schedule.plan, setup.dayEdits,
            library: schedule.library.filter { allows(setup, programs).isSatisfied(by: $0.value) })
        if setup.profile.detrained == true {
            plan = Self.rampIn(plan, library: schedule.library)
        }
        return PlanBuilder(
            plan: plan.keyed(), library: Self.withCrag(schedule.library), title: title,
            tradeoffs: schedule.tradeoffs, members: schedule.members)
    }

    /// After time off, the first `rampWeeks` train as a weak day would (⅔ sets, RPE −1 on hard work). Length is our
    /// assumption; that capacity drops with time off is not (Bosquet 2013).
    static let rampWeeks = 3

    static func rampIn(_ plan: Plan, library: [Exercise.ID: Exercise]) -> Plan {
        var plan = plan
        plan.editWeeks { index, week in
            guard index < rampWeeks else { return }
            for s in week.sessions.indices {
                week.sessions[s].items = Readiness.weak.adjust(week.sessions[s].items, library: library)
            }
        }
        return plan
    }

    /// `library` plus the crag warm-up's own exercises.
    static func withCrag(_ library: [Exercise.ID: Exercise]) -> [Exercise.ID: Exercise] {
        var library = library
        for exercise in CragDay.exercises where library[exercise.id] == nil { library[exercise.id] = exercise }
        return library
    }

    /// Each session with the user's day edits, in the order they were made.
    static func dayEdits(_ plan: Plan, _ edits: [DayEdit], library: [Exercise.ID: Exercise]) -> Plan {
        guard !edits.isEmpty else { return plan }
        var plan = plan
        plan.editWeeks { _, week in
            for s in week.sessions.indices {
                let day = week.sessions[s].day
                week.sessions[s].items = edits.reduce(week.sessions[s].items) {
                    $1.apply(to: $0, on: day, library: library)
                }
            }
        }
        return plan
    }

    /// Isolated finger work, when the profile holds it back; else nothing.
    public static func gate(_ setup: Setup) -> Specification<Exercise> {
        setup.profile.fingerGate == nil ? Specification { _ in false } : .isolatesFingers
    }

    /// What a swap may bring in: nothing an injury rules out, nor what the finger gate holds back.
    public static func allows(_ setup: Setup, _ programs: [Program]) -> Specification<Exercise> {
        let gate = gate(setup)
        return .safe(with: setup.injuredRegions(in: programs)) && Specification { !gate.isSatisfied(by: $0) }
    }

    static func lead(_ planned: PlannedProgram) -> (Int, Int) {
        (planned.role == .primary ? 0 : 1, planned.role.rawValue)
    }
}
