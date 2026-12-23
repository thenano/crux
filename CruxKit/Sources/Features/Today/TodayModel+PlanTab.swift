import Domain
import Foundation

/// The Plan tab: weeks, open days, what didn't fit, and plan feedback.
extension TodayModel {
    /// What the AI may change, for plan feedback, with the swaps the user could pick. Pain goals' slots only when the
    /// user agreed to share them this time (`health`).
    public func adviceContext(health: Bool) -> PlanContext {
        let rehab = health ? [] : Set(setup.planned.filter(setup.isHealth).compactMap(\.programID))
        let locked = Set(
            programs.filter { rehab.contains($0.id) }.flatMap(\.phases).flatMap(\.items).map(\.slot))
        let available = setup.location?.available ?? Equipment.everyday
        var seen: Set<Exercise.ID> = []
        let items = plan.weeks.flatMap(\.sessions).flatMap(\.items).filter {
            !locked.contains($0.slot) && seen.insert($0.slot).inserted
        }
        let sessions = week.map { plan.weeks[$0.index].sessions } ?? []
        let slots = items.map { item in
            let shown = sessions.reduce(into: [Weekday: (id: Exercise.ID, name: String)]()) { names, session in
                let run = session.items.first { $0.slot == item.slot }
                names[session.day] = run.flatMap { library[$0.exerciseID].map { ($0.id, $0.name) } }
            }
            return PlanContext.Slot(
                id: item.slot, name: Self.name(item.exerciseID, in: programs),
                alternatives: options(for: item, at: available).map { ($0, Self.name($0, in: programs)) },
                shown: shown)
        }
        let lines = (week?.days ?? []).compactMap { day in
            // Day and length only: a day's summary can name rehab work, which never leaves.
            day.focus.map { _ in "\(day.weekday.short): \(day.minutes) min" }
        }
        return PlanContext(
            slots: slots, minuteChoices: Onboarding.minuteChoices, minutes: setup.profile.minutesPerSession,
            days: setup.profile.days, order: setup.order, place: setup.location?.name ?? "",
            equipment: setup.location?.equipment ?? [], week: lines, places: setup.profile.locations.map(\.name),
            dayPlaces: setup.profile.days.reduce(into: [:]) { names, day in
                names[day] = setup.location(for: Session(id: UUID(), day: day, items: []))?.name
            },
            block: week.flatMap { shown in plan.blocks.first { $0.weeks.contains(plan.weeks[shown.index]) }?.type }
                .flatMap { $0 == .rehab && !health ? nil : $0 },
            sets: setup.sets, sessions: sessionLines(hiding: locked))
    }

    /// Each session of the shown week: its day and its shareable slots by part; a crag day's warm-up is fixed.
    func sessionLines(hiding locked: Set<Exercise.ID>) -> [String] {
        guard let index = week?.index, plan.weeks.indices.contains(index) else { return [] }
        return plan.weeks[index].sessions.map { session in
            let day = "\(session.day.rawValue) \(session.day.short)"
            if setup.atCrag(session) { return day + " crag: fixed warm-up, not editable" }
            let parts = SessionPart.allCases.compactMap { part -> String? in
                let slots = session.items.filter { !locked.contains($0.slot) && library[$0.exerciseID]?.part == part }
                    .map(\.slot)
                return slots.isEmpty ? nil : "\(part.rawValue): " + slots.joined(separator: ", ")
            }
            return "\(day) " + parts.joined(separator: "; ")
        }
    }

    /// What a slot could swap to: its other options, only those the user's injuries allow and this place can run, or
    /// the row would vanish with no swap back.
    func options(for item: Prescription, at available: Set<Equipment>) -> [Exercise.ID] {
        var seen: Set<Exercise.ID> = [item.exerciseID]
        let allowed = PlanBuilder.allows(setup, programs)
        return ([item.slot] + item.alternatives).filter { id in
            guard seen.insert(id).inserted, let exercise = library[id] else { return false }
            return allowed.isSatisfied(by: exercise) && exercise.variant(with: available) != nil
        }
    }

    /// Applies edits the user approved from plan feedback, as one save.
    public func apply(_ edits: [PlanEdit]) async {
        await commit(.feedbackApplied) { setup in edits.forEach { setup.apply($0) } }
    }

    /// Why hangboard and campus work are missing, when the plan would have had some.
    public var fingerNote: String? {
        let planned = Set(setup.planned.compactMap(\.programID))
        let held = programs.filter { planned.contains($0.id) }.contains { program in
            let gated = Set(program.exercises.filter(PlanBuilder.gate(setup).isSatisfied(by:)).map(\.id))
            return program.phases.contains { $0.items.contains { gated.contains($0.exerciseID) } }
        }
        guard held, let gate = setup.profile.fingerGate else { return nil }
        return switch gate {
        case .newClimber:
            "Hangboard and campus work start after 6–12 months of climbing; climbing builds your fingers first."
        case .growing: "No hangboard or campus work while fingers are still growing (until about 17)."
        }
    }

    /// What didn't fit the week on screen, one card per goal: how much of the goal still landed this week, why the
    /// rest didn't, and each exercise once.
    public var skippedGoals: [SkippedGoal] {
        guard let week else { return [] }
        let misses = misses(in: week.index).uniqued()
        let items = plan.weeks[week.index].sessions.flatMap(\.items)
        return misses.map(\.program).uniqued().map { id in
            let mine = misses.filter { $0.program == id }
            let options = Set(
                programs.filter { $0.id == id }.flatMap(\.phases).flatMap(\.items)
                    .flatMap { [$0.exerciseID] + $0.alternatives })
            let landed = Set(items.filter { options.contains($0.slot) || options.contains($0.exerciseID) }.map(\.slot))
            return SkippedGoal(
                goal: mine[0].item.goal, scheduled: landed.count, total: landed.union(mine.map(\.slot)).count,
                summary: Self.summary(mine.map(\.cause)), items: mine.map(\.item).uniqued())
        }
    }

    /// One skipped exercise of a goal's program, and what kept it out.
    struct Miss: Hashable {
        let program: Program.ID
        let slot: Exercise.ID
        let cause: Cause
        let item: Skipped
    }

    /// Why work didn't fit, as the summary groups it: equipment by the item and place that would unlock it.
    enum Cause: Hashable {
        case time, days, injury(Region), lacks(Equipment, place: String), place
    }

    /// Every exercise a goal's program lost in week `index`, with why.
    func misses(in index: Int) -> [Miss] {
        let goals = setup.goals.reduce(into: [Program.ID: String]()) { goals, goal in
            if let id = goal.programID, goals[id] == nil { goals[id] = goal.text }
        }
        return tradeoffs.filter { $0.week == index }.compactMap { t in goals[t.programID].map { (t, $0) } }
            .flatMap { tradeoff, goal in
                let reason = reported(tradeoff.reason)
                return tradeoff.items.map { item in
                    let need = need(item, for: reason)
                    let skipped = Skipped(
                        goal: goal, name: Self.name(item.exerciseID, in: programs),
                        reason: need.map { "\($0.place) has no \(Equipment.label($0.item).lowercased())" }
                            ?? Self.reason(reason, minutes: setup.profile.minutesPerSession),
                        need: need.map { Skipped.Need(equipment: $0.item, place: $0.id) })
                    return Miss(
                        program: tradeoff.programID, slot: item.slot,
                        cause: need.map { .lacks($0.item, place: $0.place) } ?? Self.cause(reason),
                        item: skipped)
                }
            }
    }

    /// An injury named as you reported it: golfer's elbow also spares the fingers, but the reason is the elbow.
    func reported(_ reason: Tradeoff.Reason) -> Tradeoff.Reason {
        let mine = setup.conditions.filter(\.isActive)
        guard case .injury(let region) = reason, !mine.contains(where: { $0.region == region }),
            let cause = mine.first(where: { spares(region, for: $0) })
        else { return reason }
        return cause.region.map(Tradeoff.Reason.injury) ?? reason
    }

    /// `condition`'s rehab works `region`, so other goals leave it alone.
    func spares(_ region: Region, for condition: Condition) -> Bool {
        let program = setup.goals.first { $0.id == condition.goalID }?.programID
        return programs.first { $0.id == program }?.exercises
            .contains { $0.demand == .rehab && $0.regions.contains(region) } ?? false
    }

    static func cause(_ reason: Tradeoff.Reason) -> Cause {
        switch reason {
        case .time: .time
        case .days: .days
        case .injury(let region): .injury(region)
        case .equipment: .place
        }
    }

    /// "2 need more time · 1 needs bands at Home": each cause once, in first-seen order, with its count.
    static func summary(_ causes: [Cause]) -> String {
        causes.uniqued().map { cause in
            let n = causes.count { $0 == cause }
            let need = n == 1 ? "needs" : "need"
            return switch cause {
            case .time: "\(n) \(need) more time"
            case .days: "\(n) \(need) another training day"
            case .injury(let region): "\(n) held back for your \(area(region).lowercased())"
            case .lacks(let item, let place): "\(n) \(need) \(Equipment.label(item).lowercased()) at \(place)"
            case .place: "\(n) can't be done where planned"
            }
        }
        .joined(separator: " · ")
    }

    /// The one item that would let `item` (or an alternative) run at the place of an equipment tradeoff's day.
    func need(_ item: Prescription, for reason: Tradeoff.Reason) -> (item: Equipment, id: Location.ID, place: String)? {
        guard case .equipment(let day) = reason, let place = setup.location(on: day) else { return nil }
        let options = ([item.exerciseID] + item.alternatives).compactMap { library[$0] }
        let fewest = options.flatMap { $0.missing(from: place.available) }.min { $0.count < $1.count }
        guard let fewest, fewest.count == 1 else { return nil }
        return (fewest.first!, place.id, place.name)
    }

    /// Adds the equipment a skipped exercise needs to its place, then replans.
    public func have(_ skipped: Skipped) async {
        guard let need = skipped.need, let index = setup.profile.locations.firstIndex(where: { $0.id == need.place })
        else { return }
        await commit(.equipmentAdded) { $0.profile.locations[index].equipment.insert(need.equipment) }
    }

    static func reason(_ reason: Tradeoff.Reason, minutes: Int) -> String {
        switch reason {
        case .time: "No room in \(minutes) min sessions"
        case .injury(let region): "Held back for your \(area(region).lowercased())"
        case .equipment: "Can't be done where its days train"
        case .days: "More sessions than training days"
        }
    }

    /// Removed slots by name, to restore from the Plan tab.
    public var removed: [(slot: Exercise.ID, name: String)] {
        setup.removed.sorted().map { ($0, Self.name(setup.swaps[$0] ?? $0, in: programs)) }
    }

    func showWeek() {
        week = PlanWeek(
            plan: plan, showing: shownWeek, at: now(), done: done, built: shown, calendar: calendar)
    }

    /// Steps the Plan tab a week back or on, within the plan.
    @discardableResult public func step(_ by: Int) -> Task<Void, Never>? {
        guard let week, (0..<week.total).contains(week.index + by) else { return nil }
        shownWeek = week.index + by
        showWeek()
        return Task { [usage] in await usage.record(.planWeekStepped) }
    }

    /// Shows a block's first week on the Plan tab.
    @discardableResult public func show(stage: Int) -> Task<Void, Never>? {
        guard let first = week?.stages[stage].first else { return nil }
        shownWeek = first
        showWeek()
        return Task { [usage] in await usage.record(.planBlockOpened) }
    }

    /// The shown week's session on `day`, as the current location can run it.
    func dayPlan(for day: Weekday) -> TodayPlan? {
        week.flatMap { plan.weeks[$0.index].sessions.first { $0.day == day } }.flatMap(shown)
    }

    /// Opens a day of the shown week as a sheet.
    @discardableResult public func open(_ day: Weekday) -> Task<Void, Never>? {
        openDay = day
        dayPlan = dayPlan(for: day)
        return Task { [usage] in await usage.record(.planDayOpened) }
    }

    public func closeDay() {
        openDay = nil
        dayPlan = nil
    }

    /// A Plan tab goal card opened or closed.
    public func skippedToggled() {
        Task { [usage] in await usage.record(.planSkippedToggled) }
    }

    /// A row's video or exercise sheet opened.
    public func opened(_ event: UsageEvent) {
        Task { [usage] in await usage.record(event) }
    }
}
