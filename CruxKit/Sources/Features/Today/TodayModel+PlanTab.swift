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
        let slots = items.map { item in
            PlanContext.Slot(
                id: item.slot, name: Self.name(item.exerciseID, in: programs),
                alternatives: options(for: item, at: available).map { ($0, Self.name($0, in: programs)) })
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
            block: week.flatMap { shown in plan.blocks.first { $0.weeks.contains(plan.weeks[shown.index]) }?.type },
            sets: setup.sets)
    }

    /// What a slot could swap to: its other options, only those this place can run, or the row would vanish with
    /// no swap back.
    func options(for item: Prescription, at available: Set<Equipment>) -> [Exercise.ID] {
        var seen: Set<Exercise.ID> = [item.exerciseID]
        return ([item.slot] + item.alternatives).filter {
            seen.insert($0).inserted && library[$0]?.variant(with: available) != nil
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

    /// What didn't fit the week on screen: each exercise once, with why.
    public var skipped: [Skipped] {
        guard let week else { return [] }
        var seen: Set<Skipped> = []
        let goals = setup.goals.reduce(into: [Program.ID: String]()) { goals, goal in
            if let id = goal.programID, goals[id] == nil { goals[id] = goal.text }
        }
        return tradeoffs.filter { $0.week == week.index }.compactMap { t in goals[t.programID].map { (t, $0) } }
            .flatMap { tradeoff, goal in
                tradeoff.items.map { item in
                    let need = need(item, for: tradeoff.reason)
                    return Skipped(
                        goal: goal, name: Self.name(item.exerciseID, in: programs),
                        reason: need.map { "\($0.place) has no \(Equipment.label($0.item).lowercased())" }
                            ?? Self.reason(tradeoff.reason, minutes: setup.profile.minutesPerSession),
                        need: need.map { Skipped.Need(equipment: $0.item, place: $0.id) })
                }
            }
            .filter { seen.insert($0).inserted }
    }

    /// The one item that would let `item` (or an alternative) run at the place of an equipment tradeoff's day.
    func need(_ item: Prescription, for reason: Tradeoff.Reason) -> (item: Equipment, id: Location.ID, place: String)? {
        guard case .equipment(let day) = reason, let place = setup.location(on: day) else { return nil }
        let exercises = programs.flatMap(\.exercises)
        let options = ([item.exerciseID] + item.alternatives).compactMap { id in exercises.first { $0.id == id } }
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

    public func videoOpened() {
        Task { [usage] in await usage.record(.videoOpened) }
    }
}
