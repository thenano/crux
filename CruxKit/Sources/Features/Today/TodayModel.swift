import Domain
import Foundation
import Observation

/// The next planned session, built for the current location.
public struct TodaySession: Equatable, Sendable {
    public let sessionID: Session.ID
    public let day: Weekday
    public let date: Date
    public let isToday: Bool
    public let steps: [Step]
    public let names: [Exercise.ID: String]
    public let plan: TodayPlan
    public var readiness: Readiness?
    /// Weak by her own cycle pattern, not her answer today.
    public var eased: Bool

    /// Nothing to run until the location can do at least one exercise.
    public var canStart: Bool { !steps.isEmpty }
}

/// Today (design 2): schedules the user's goals, picks the next session not yet done, and builds it for the sticky
/// location with the equipment ticked for it in onboarding (or Edit plan); exercises it can't do are left out.
@MainActor @Observable
public final class TodayModel {
    public private(set) var setup: Setup
    public private(set) var today: TodaySession?
    /// The Plan tab's week on screen.
    public private(set) var week: PlanWeek?
    /// The Plan tab's week on screen, over the whole plan; nil follows this week.
    var shownWeek: Int?
    var done: Set<Session.ID> { Set(logged.keys) }
    /// Done sessions by plan session, shown as logged.
    var logged: [Session.ID: SessionLog] = [:]
    /// Today's planned session is logged, so today reads as done rather than rest.
    public private(set) var trainedToday = false
    /// Quiet chronic conditions with pain logged since last asked.
    public private(set) var flareUps: [Condition] = []
    /// Regions with pain logged and no condition yet: each asks to check it.
    public private(set) var newPains: [Region] = []
    /// Rehab conditions to ask "since last session?" about.
    public private(set) var followUps: [Condition] = []
    /// Rehab phase suggestions, for the user to confirm.
    public private(set) var rehab: [RehabSuggestion] = []
    /// A set more or less, from two matching post-session amount answers.
    public private(set) var volume: PlanEdit?
    /// Regions this week spikes on, when that's why `volume` offers a set less.
    public private(set) var spikes: [Region] = []
    /// Chronic conditions flaring up, until the user says they've settled.
    public var flaring: [Condition] { setup.conditions.filter { $0.chronic && $0.flaring } }
    /// The Plan tab's opened day of the week on screen, and its session as built for the current location.
    public private(set) var openDay: Weekday?
    public private(set) var dayPlan: TodayPlan?
    let programs: [Program]
    /// Session ids come from their place in the plan, so logs survive rebuilds.
    var plan: Plan
    var library: [Exercise.ID: Exercise]
    /// The lead goal's Program names the session: the primary goal, as the Planner leads with it, else the most urgent.
    var title: String
    let store: any SetupRepository
    let logs: any SessionLogRepository
    let usage: any UsageCounter
    let now: () -> Date
    let calendar: Calendar

    public init(
        setup: Setup, programs: [Program], store: any SetupRepository, logs: any SessionLogRepository,
        usage: any UsageCounter, now: @escaping () -> Date, calendar: Calendar
    ) {
        self.setup = setup
        self.programs = programs
        self.store = store
        self.logs = logs
        self.usage = usage
        self.now = now
        self.calendar = calendar
        (plan, library, title) = Self.schedule(setup, programs)
    }

    static func schedule(_ setup: Setup, _ programs: [Program]) -> (Plan, [Exercise.ID: Exercise], String) {
        let planned = setup.planned.compactMap { goal in
            programs.first { $0.id == goal.programID }.map {
                var program = Variety(start: setup.start, goal: goal.id).apply(
                    to: $0, available: setup.equipment, swaps: setup.swaps)
                let gated = Set(program.exercises.filter(Self.gate(setup).isSatisfied(by:)).map(\.id))
                for p in program.phases.indices {
                    program.phases[p].items.removeAll {
                        setup.removed.contains($0.slot) || gated.contains($0.exerciseID)
                    }
                    guard goal.role != .rehab else { continue }
                    for i in program.phases[p].items.indices {
                        program.phases[p].items[i].sets = VolumeRule.sets(
                            program.phases[p].items[i].sets, offset: setup.sets)
                    }
                }
                return PlannedProgram(program: program, role: goal.role)
            }
        }
        let title = planned.sorted { Self.lead($0) < Self.lead($1) }.prefix(1).map(\.program.goal).joined()
        var planner = Planner(makeID: UUID.init)
        planner.deloadOn =
            setup.profile.cycle?.deloadWeeks(
                planStart: setup.start, weeks: setup.weeks ?? 52, calendar: Calendar(identifier: .gregorian)) ?? []
        let schedule = planner.schedule(
            planned, days: setup.profile.days, minutesPerSession: setup.profile.minutesPerSession, start: setup.start,
            conditions: setup.injuredRegions(in: programs), weeks: setup.weeks, cragDays: setup.cragDays)
        var plan = schedule.plan
        if setup.profile.detrained == true {
            plan = Self.rampIn(plan, library: schedule.library)
        }
        return (plan.keyed(), schedule.library, title)
    }

    /// Keeps the change for the rest of the plan and rebuilds it.
    public func change(_ change: TodayPlan.Change) async {
        switch change {
        case .swap(let swap):
            setup.swaps[swap.slot] = swap.to
            await usage.record(.exerciseSwapped)
        case .remove(let slot):
            setup.removed.insert(slot)
            await usage.record(.exerciseRemoved)
        case .restore(let slot):
            setup.removed.remove(slot)
            await usage.record(.exerciseRestored)
        case .lacks(let item, let place):
            setup.lacks(item, at: place)
            await usage.record(.equipmentLacking)
        case .placeOnce(let session, let place):
            setup.sessionPlaces[session] = place
            await usage.record(.locationChanged)
        case .placeEvery(let day, let place):
            setup.places[day] = place
            await usage.record(.locationChanged)
        case .placeMain(let place):
            setup.use(place)
            await usage.record(.locationChanged)
        case .fit(let session, let fit):
            setup.fits[session] = fit
            await usage.record(fit == .trim ? .sessionTrimmed : .sessionKeptLong)
        }
        (plan, library, title) = Self.schedule(setup, programs)
        await save()
    }

    /// The plan has pain goals (rehab or care), whose exercises name the pain.
    public var hasHealth: Bool { setup.planned.contains(where: setup.isHealth) }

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
            day.focus.map { _ in "\(DayMark.short(day.weekday)): \(day.minutes) min" }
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
        for edit in edits { setup.apply(edit) }
        (plan, library, title) = Self.schedule(setup, programs)
        await usage.record(.feedbackApplied)
        await save()
    }

    /// Whether a chronic condition is flaring up (from a flare-up question) or still is (from a settled question).
    /// Flaring runs its care as rehab; settled lets it rest again.
    public func answer(_ condition: Condition.ID, flaring: Bool) async {
        setup.answer(condition, flaring: flaring, now: now())
        flareUps.removeAll { $0.id == condition }
        (plan, library, title) = Self.schedule(setup, programs)
        await usage.record(flaring ? .flareUp : .notFlaring)
        await save()
    }

    /// The user answered a pain row: checking it (triage follows) or not now. Either way it stops asking until new pain.
    public func check(pain region: Region, dismissed: Bool) async {
        setup.painChecked[region] = now()
        newPains.removeAll { $0 == region }
        await usage.record(dismissed ? .painDismissed : .painChecked)
        await save()
    }

    /// Opt-in period tracking is on.
    public var tracksCycle: Bool { setup.profile.cycle != nil }
    /// The period logged in the last few days, if any: shown instead of "Period started".
    public var period: Cycle.Period? { setup.profile.cycle?.recent(now: now(), calendar: calendar) }
    public var cycleFlags: [CycleFlag] { setup.profile.cycle?.flags(now: now(), calendar: calendar) ?? [] }
    /// Her own weak and strong stretches, from her logs (`Cycle.pattern`).
    public private(set) var weakStretch: Stretch?
    public private(set) var strongStretch: Stretch?
    /// Offer a choice for her weak stretch: once per period, until she picks one.
    public var cycleSuggested: Bool {
        guard weakStretch != nil, let cycle = setup.profile.cycle, cycle.choice == nil else { return false }
        return cycle.asked < cycle.periods.last!.start
    }

    /// Her answer to the weak-stretch card; nil is "not now". Either way, not asked again this cycle.
    public func choose(_ choice: Cycle.Choice?) async {
        setup.profile.cycle?.choice = choice
        setup.profile.cycle?.weak = weakStretch
        setup.profile.cycle?.asked = now()
        reschedule()
        let event: UsageEvent =
            switch choice {
            case .deload: .cycleDeloadChosen
            case .ease: .cycleEaseApplied
            case nil: .cycleEaseDismissed
            }
        await usage.record(event)
        await save()
    }

    public func stopCycleChoice() async {
        setup.profile.cycle?.choice = nil
        setup.profile.cycle?.asked = now()
        reschedule()
        await usage.record(.cycleEaseStopped)
        await save()
    }

    func eased(_ date: Date) -> Bool { setup.profile.cycle?.eases(date, calendar: calendar) ?? false }

    /// The plan again after a change it depends on.
    func reschedule() { (plan, library, title) = Self.schedule(setup, programs) }

    public func periodStarted() async {
        guard tracksCycle, period == nil else { return }
        setup.profile.cycle?.periods.append(Cycle.Period(start: now()))
        reschedule()
        await usage.record(.periodLogged)
        await save()
    }

    public func period(heavy: Bool) async {
        guard let cycle = setup.profile.cycle, period != nil else { return }
        setup.profile.cycle?.periods[cycle.periods.count - 1].heavy = heavy
        await usage.record(.periodHeavy)
        await save()
    }

    public func undoPeriod() async {
        guard period != nil else { return }
        setup.profile.cycle?.periods.removeLast()
        reschedule()
        await usage.record(.periodUndone)
        await save()
    }

    /// The user read the clinician flags; they show again only for a new reason.
    public func answerCycleFlags() async {
        setup.profile.cycle?.answered = now()
        await usage.record(.cycleFlagAnswered)
        await save()
    }

    public func followUp(_ condition: Condition.ID, _ trend: Trend) async {
        setup.followUp(condition, trend, now: now())
        await usage.record(.rehabFollowUp)
        await save()
        await refresh()
    }

    /// A phase suggestion: applied moves the phase and rebuilds the plan; not now waits for the next session.
    public func answer(_ suggestion: RehabSuggestion, apply: Bool) async {
        setup.answer(suggestion.condition.id, suggestion.advice, apply: apply, now: now())
        rehab.removeAll { $0.id == suggestion.id }
        (plan, library, title) = Self.schedule(setup, programs)
        let event: UsageEvent =
            !apply || suggestion.advice == .clinician
            ? .rehabDismissed : suggestion.advice == .advance ? .rehabAdvanced : .rehabSteppedBack
        await usage.record(event)
        await save()
        today = build(skipping: done)
    }

    /// "How do you feel?" for today's session: weak lightens it; any answer is logged with the session.
    public func ready(_ readiness: Readiness) async {
        guard let id = today?.sessionID else { return }
        setup.readiness[id] = readiness
        today = build(skipping: done)
        let event: UsageEvent =
            switch readiness {
            case .weak: .readinessWeak
            case .normal: .readinessNormal
            case .strong: .readinessStrong
            }
        await usage.record(event)
        await save()
    }

    /// The volume suggestion, applied or not now; either way only later answers count.
    public func answerVolume(apply: Bool) async {
        if apply, let volume { setup.apply(volume) }
        setup.volumeAsked = now()
        volume = nil
        (plan, library, title) = Self.schedule(setup, programs)
        await usage.record(apply ? .volumeApplied : .volumeDismissed)
        await save()
    }

    /// After time off, the first `rampWeeks` train as a weak day would (⅔ sets, RPE −1 on hard work). Length is our
    /// assumption; that capacity drops with time off is not (Bosquet 2013).
    static let rampWeeks = 3

    static func rampIn(_ plan: Plan, library: [Exercise.ID: Exercise]) -> Plan {
        var plan = plan
        var left = rampWeeks
        for b in plan.blocks.indices {
            for w in plan.blocks[b].weeks.indices where left > 0 {
                left -= 1
                for s in plan.blocks[b].weeks[w].sessions.indices {
                    plan.blocks[b].weeks[w].sessions[s].items = Readiness.weak.adjust(
                        plan.blocks[b].weeks[w].sessions[s].items, library: library)
                }
            }
        }
        return plan
    }

    /// Isolated finger work, when the profile holds it back; else nothing.
    static func gate(_ setup: Setup) -> Specification<Exercise> {
        setup.profile.fingerGate == nil ? Specification { _ in false } : .isolatesFingers
    }

    /// Why hangboard and campus work are missing, when the plan would have had some.
    public var fingerNote: String? {
        let planned = Set(setup.planned.compactMap(\.programID))
        let held = programs.filter { planned.contains($0.id) }.contains { program in
            let gated = Set(program.exercises.filter(Self.gate(setup).isSatisfied(by:)).map(\.id))
            return program.phases.contains { $0.items.contains { gated.contains($0.exerciseID) } }
        }
        guard held, let gate = setup.profile.fingerGate else { return nil }
        return switch gate {
        case .newClimber:
            "Hangboard and campus work start after 6–12 months of climbing; climbing builds your fingers first."
        case .growing: "No hangboard or campus work while fingers are still growing (until about 17)."
        }
    }

    /// Where a condition is, as the user named it.
    public static func area(_ condition: Condition) -> String {
        area(condition.region)
    }

    public static func area(_ region: Region) -> String {
        BodyArea.allCases.first { $0.region == region }?.title ?? region.rawValue.capitalized
    }

    /// Removed slots by name, to restore from the Plan tab.
    public var removed: [(slot: Exercise.ID, name: String)] {
        setup.removed.sorted().map { ($0, Self.name(setup.swaps[$0] ?? $0, in: programs)) }
    }

    static func name(_ id: Exercise.ID, in programs: [Program]) -> String {
        programs.lazy.flatMap(\.exercises).first { $0.id == id }?.name ?? id
    }

    /// Goals nothing bundled fits; they wait for research.
    public var needsResearch: [Goal] {
        setup.goals.filter { goal in !programs.contains { $0.id == goal.programID } }
    }

    public func refresh() async {
        let all = (try? await logs.logs()) ?? []
        logged = all.reduce(into: [:]) { $0[$1.sessionID] = $1 }
        flareUps = setup.flareUps(in: all, exercises: library)
        newPains = setup.newPains(in: all, exercises: library)
        weakStretch = setup.profile.cycle?.pattern(.weak, in: all, calendar: calendar)
        strongStretch = setup.profile.cycle?.pattern(.strong, in: all, calendar: calendar)
        if let cycle = setup.profile.cycle, cycle.choice != nil, cycle.weak != weakStretch {
            setup.profile.cycle?.weak = weakStretch
            reschedule()
            try? await store.save(setup)
        }
        followUps = setup.followUpsDue(in: all, exercises: library, now: now())
        rehab = setup.rehabAdvice(in: all, exercises: library, now: now()).map(RehabSuggestion.init)
        volume = VolumeRule().suggest(all, since: setup.volumeAsked, offset: setup.sets)
        spikes = []
        if volume == nil, setup.sets > -VolumeRule.limit, let at = plan.position(at: now(), calendar: calendar) {
            let start = calendar.date(byAdding: .day, value: at.index * 7, to: calendar.startOfDay(for: plan.start))!
            if setup.volumeAsked < start {
                spikes = RegionBudget().spikes(plan.weeks[at.index], logs: all, library: library, start: start)
                volume = spikes.isEmpty ? nil : .sets(setup.sets - 1)
            }
        }
        today = build(skipping: done)
        showWeek()
        dayPlan = openDay.flatMap(dayPlan(for:))
        trainedToday =
            plan.next(from: now(), calendar: calendar).map {
                calendar.isDate($0.date, inSameDayAs: now()) && done.contains($0.session.id)
            } ?? false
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

    /// Starting the next session on a rest day is counted, to see whether rest days hold; after today's is done it
    /// isn't a rest day, so it isn't counted.
    @discardableResult public func trainAnyway() -> Task<Void, Never>? {
        trainedToday ? nil : Task { [usage] in await usage.record(.trainedOnRestDay) }
    }

    /// The shown week's session on `day`, as the current location can run it.
    func dayPlan(for day: Weekday) -> TodayPlan? {
        week.flatMap { plan.weeks[$0.index].sessions.first { $0.day == day } }.flatMap(shown)
    }

    /// What a crag day's climbing is for, from the block the session sits in.
    func cragFocus(for session: Session) -> (title: String, detail: String) {
        let block = plan.blocks.first { $0.weeks.contains { $0.sessions.contains { $0.id == session.id } } }
        let focus = CragFocus(type: block?.type ?? .base, rehab: setup.limited)
        let lead = setup.goals.first { $0.role == .primary }?.text.lowercased() ?? ""
        return focus.describe(bouldering: lead.contains("boulder"))
    }

    /// A done session as logged; any other as it would be built now.
    func shown(_ session: Session) -> TodayPlan? {
        guard let log = logged[session.id] else { return built(session)?.plan }
        return TodayPlan(logged: log, names: library.mapValues(\.name), kinds: library.mapValues(Self.kind))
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

    func save() async {
        try? await store.save(setup)
        await refresh()
    }

    func build(skipping done: Set<Session.ID>) -> TodaySession? {
        var from = now()
        while let next = plan.next(from: from, calendar: calendar) {
            guard done.contains(next.session.id) else { return build(next.session, on: next.date) }
            from = calendar.date(byAdding: .day, value: 1, to: next.date)!
        }
        return nil
    }

    func build(_ session: Session, on date: Date) -> TodaySession? {
        let eased = setup.readiness[session.id] == nil && eased(date)
        let readiness = setup.readiness[session.id] ?? (eased ? .weak : nil)
        guard let built = built(session, readiness: readiness) else { return nil }
        return TodaySession(
            sessionID: session.id, day: session.day, date: date, isToday: calendar.isDate(date, inSameDayAs: now()),
            steps: built.steps,
            names: built.names, plan: built.plan, readiness: readiness, eased: eased)
    }

    /// A session as the current location can run it.
    func built(_ session: Session, readiness: Readiness? = nil) -> (
        steps: [Step], names: [Exercise.ID: String], plan: TodayPlan
    )? {
        var session = session
        let readiness = readiness ?? setup.readiness[session.id]
        session.items = readiness?.adjust(session.items, library: library) ?? session.items
        if setup.location(for: session)?.isCrag == true {
            guard var warm = built(session, items: CragDay.warmUp(session.items, library: library)) else { return nil }
            warm.plan.climbOutside(cragFocus(for: session))
            return warm
        }
        guard let whole = built(session, items: session.items) else { return nil }
        let limit = setup.profile.minutesPerSession
        let fit = setup.fits[session.id]
        guard whole.plan.minutes > limit, fit != .keep else { return whole }
        var result = whole
        if fit == .trim {
            let items = Trimmer.trim(session.items) { built(session, items: $0)!.plan.minutes <= limit }
            result = built(session, items: items)!
        }
        result.plan.over = whole.plan.minutes - limit
        return result
    }

    /// `items` of a session as the current location can run them.
    func built(_ session: Session, items: [Prescription]) -> (
        steps: [Step], names: [Exercise.ID: String], plan: TodayPlan
    )? {
        let location = setup.location(for: session) ?? Location(id: UUID(), name: "No equipment", equipment: [])
        guard
            let built = try? SessionBuilder(library: library, location: location, order: setup.order).build(items)
        else { return nil }
        let names = library.mapValues(\.name)
        let swaps = items.reduce(into: [Exercise.ID: [TodayPlan.Swap]]()) { swaps, item in
            swaps[item.exerciseID] = options(for: item, at: location.available).map {
                TodayPlan.Swap(slot: item.slot, to: $0, name: names[$0]!)
            }
        }
        let slots = items.reduce(into: [Exercise.ID: Exercise.ID]()) { $0[$1.exerciseID] = $1.slot }
        let needs = library.mapValues { exercise in
            (exercise.variant(with: location.available)?.equipment ?? []).subtracting(Equipment.everyday).sorted()
        }
        var plan = TodayPlan(
            title: title, location: location.name, steps: built.steps, names: names,
            media: library.compactMapValues { $0.media?.scheme == "https" ? $0.media : nil }, swaps: swaps,
            slots: slots, needs: needs, order: items.map(\.exerciseID), kinds: library.mapValues(Self.kind))
        plan.session = session.id
        plan.place = location.id
        plan.limit = setup.profile.minutesPerSession
        plan.fit = setup.fits[session.id]
        return (built.steps, names, plan)
    }

    static func kind(_ exercise: Exercise) -> TodayPlan.Kind {
        exercise.part == .climbing ? .climbing : [.mobility, .rehab].contains(exercise.demand) ? .care : .strength
    }

    static func lead(_ planned: PlannedProgram) -> (Int, Int) {
        (planned.role == .primary ? 0 : 1, planned.role.rawValue)
    }

}

/// A rehab phase suggestion on Today.
public struct RehabSuggestion: Identifiable, Sendable {
    public let condition: Condition
    public let advice: RehabAdvice
    public var id: Condition.ID { condition.id }
}
