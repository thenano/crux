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
    /// Each exercise's cues and video, for the workout.
    public let howTo: [Exercise.ID: HowTo]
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
    /// A session built for the current location: its steps, exercise names and how Today shows it.
    typealias Built = (steps: [Step], names: [Exercise.ID: String], plan: TodayPlan)

    public internal(set) var setup: Setup
    public internal(set) var today: TodaySession?
    /// The Plan tab's week on screen.
    public internal(set) var week: PlanWeek?
    /// Work the planner couldn't fit, by week.
    var tradeoffs: [Tradeoff] = []
    /// The Plan tab's week on screen, over the whole plan; nil follows this week.
    var shownWeek: Int?
    var done: Set<Session.ID> { Set(logged.keys) }
    /// Done sessions by plan session, shown as logged.
    var logged: [Session.ID: SessionLog] = [:]
    /// Today's planned session is logged, so today reads as done rather than rest.
    public internal(set) var trainedToday = false
    /// Quiet chronic conditions with pain logged since last asked.
    public internal(set) var flareUps: [Condition] = []
    /// Regions with pain logged and no condition yet: each asks to check it.
    public internal(set) var newPains: [Region] = []
    /// Rehab conditions to ask "since last session?" about.
    public internal(set) var followUps: [Condition] = []
    /// Rehab phase suggestions, for the user to confirm.
    public internal(set) var rehab: [RehabSuggestion] = []
    /// A set more or less, from two matching post-session amount answers.
    public internal(set) var volume: PlanEdit?
    /// Regions this week spikes on, when that's why `volume` offers a set less.
    public internal(set) var spikes: [Region] = []
    /// The Plan tab's opened day of the week on screen, and its session as built for the current location.
    public internal(set) var openDay: Weekday?
    public internal(set) var dayPlan: TodayPlan?
    /// When a rehab follow-up next falls due, for its reminder.
    var followUpDue: Date?
    /// Reminders and calendar, kept after every refresh; none in tests that don't need them.
    public var keeper: AgendaKeeper?
    /// Clashes the user kept.
    public internal(set) var kept: Set<Session.ID> = []
    let programs: [Program]
    /// Session ids come from their place in the plan, so logs survive rebuilds.
    var plan: Plan
    /// The week it was built in: rehab holds its phase, so a new week builds it again.
    var builtWeek: Int?
    var library: [Exercise.ID: Exercise]
    /// Each exercise's latest logged sets, for its next load.
    var last: [Exercise.ID: Loading.Last] = [:]
    /// The lead goal's Program names the session: the primary goal, as the Planner leads with it, else the most urgent.
    var title: String
    /// Each Program's exercises, by the library's ids: what an injury's Program runs counts as training it.
    var members: [Program.ID: Set<Exercise.ID>]
    /// The injury being called healed, until confirmed.
    var healing: Condition.ID?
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
        (plan, library, title, tradeoffs, members) =
            PlanBuilder.build(setup, programs, now: now(), calendar: calendar).parts
        builtWeek = plan.position(at: now(), calendar: calendar)?.index
    }

    /// Keeps the change for the rest of the plan and rebuilds it.
    public func change(_ change: TodayPlan.Change) async {
        switch change {
        case .swap(let swap): await commit(.exerciseSwapped) { $0.swaps[swap.slot] = swap.to }
        case .remove(let slot): await commit(.exerciseRemoved) { $0.removed.insert(slot) }
        case .restore(let slot): await commit(.exerciseRestored) { $0.removed.remove(slot) }
        case .restoreDay(let edit): await commit(.exerciseRestored) { $0.dayEdits.removeAll { $0 == edit } }
        case .lacks(let item, let place): await commit(.equipmentLacking) { $0.lacks(item, at: place) }
        case .placeOnce(let session, let place): await commit(.locationChanged) { $0.sessionPlaces[session] = place }
        case .placeEvery(let day, let place): await commit(.locationChanged) { $0.places[day] = place }
        case .placeMain(let place): await commit(.locationChanged) { $0.use(place) }
        case .fit(let session, let fit):
            await commit(fit == .trim ? .sessionTrimmed : .sessionKeptLong) { $0.fits[session] = fit }
        }
    }

    /// The plan has pain goals (rehab or care), whose exercises name the pain.
    public var hasHealth: Bool { setup.planned.contains(where: setup.isHealth) }

    /// Her own weak and strong stretches, from her logs (`Cycle.pattern`).
    public internal(set) var weakStretch: Stretch?
    public internal(set) var strongStretch: Stretch?

    /// The next period is due: ask whether it came. Set on refresh, so a new day asks again.
    public internal(set) var periodDue = false
    /// When she last logged or moved a period: it stays on screen that day, however far back it was moved.
    var periodTouched: Date?

    /// The plan again after a change it depends on; deloads up to this week stay where they were.
    func reschedule() {
        let week = plan.position(at: now(), calendar: calendar)?.index
        if let week, plan.start == setup.start {
            setup.lived = plan.blocks.flatMap { b in b.weeks.map { _ in b.deload } }.prefix(week + 1).map(\.self)
        }
        builtWeek = week
        (plan, library, title, tradeoffs, members) =
            PlanBuilder.build(setup, programs, now: now(), calendar: calendar).parts
    }

    /// One user change: edit the setup, rebuild the plan unless it can't change, count the control, save (which
    /// refreshes).
    func commit(_ event: UsageEvent, reschedule: Bool = true, _ edit: (inout Setup) -> Void) async {
        edit(&setup)
        if reschedule { self.reschedule() }
        await usage.record(event)
        await save()
    }

    /// "How do you feel?" for today's session: weak lightens it; any answer is logged with the session.
    public func ready(_ readiness: Readiness) async {
        guard let id = today?.sessionID else { return }
        let event: UsageEvent =
            switch readiness {
            case .weak: .readinessWeak
            case .normal: .readinessNormal
            case .strong: .readinessStrong
            }
        await commit(event, reschedule: false) { $0.readiness[id] = readiness }
    }

    /// Where a condition is, else the pain as the user typed it.
    public func area(of condition: Condition) -> String {
        condition.region.map(Self.area) ?? setup.goals.first { $0.id == condition.goalID }?.text ?? "Injury"
    }

    public static func area(_ region: Region) -> String {
        BodyArea(region: region)?.title ?? region.rawValue.capitalized
    }

    static func name(_ id: Exercise.ID, in programs: [Program]) -> String {
        programs.lazy.flatMap(\.exercises).first { $0.id == id }?.name ?? id
    }

    /// Goals nothing bundled fits; they wait for research.
    public var needsResearch: [Goal] {
        setup.goals.filter { goal in !programs.contains { $0.id == goal.programID } }
    }

    public func refresh() async {
        if plan.position(at: now(), calendar: calendar)?.index != builtWeek { reschedule() }
        let all = (try? await logs.logs()) ?? []
        logged = all.filter { $0.unfinished != true }.reduce(into: [:]) { $0[$1.sessionID] = $1 }
        flareUps = setup.flareUps(in: all, exercises: library, members: members)
        newPains = setup.newPains(in: all, exercises: library, members: members)
        weakStretch = setup.profile.cycle?.pattern(.weak, in: all, calendar: calendar)
        strongStretch = setup.profile.cycle?.pattern(.strong, in: all, calendar: calendar)
        if let cycle = setup.profile.cycle, cycle.choice != nil, cycle.weak != weakStretch {
            setup.profile.cycle?.weak = weakStretch
            reschedule()
            try? await store.save(setup)  // not `save()`: that refreshes, and this is the refresh
        }
        periodDue = setup.profile.cycle?.asksIfStarted(now: now(), calendar: calendar) ?? false
        // After the cycle may have moved deloads, so eased weeks are this plan's.
        last = Loading.last(in: all) { [plan, setup, calendar] in
            Loading.mayIncrease(after: $0, in: plan, detrained: setup.profile.detrained == true, calendar: calendar)
        }
        followUps = setup.followUpsDue(in: all, exercises: library, members: members, now: now())
        followUpDue = setup.followUpDue(in: all, exercises: library, members: members)
        rehab = setup.rehabAdvice(in: all, exercises: library, members: members, now: now()).map(RehabSuggestion.init)
        volume = VolumeRule().suggest(all, since: setup.volumeAsked, offset: setup.sets)
        spikes = []
        if volume == nil, setup.sets > -VolumeRule.limit, let at = plan.position(at: now(), calendar: calendar) {
            let start = calendar.adding(days: at.index * 7, to: Plan.firstDay(plan.start, calendar: calendar))
            if setup.volumeAsked < start {
                spikes = RegionLoad().spikes(
                    plan.weeks[at.index], logs: all, library: library, start: start, calendar: calendar)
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
        await keeper?.update(self)
    }

    /// Starting the next session on a rest day is counted, to see whether rest days hold; after today's is done it
    /// isn't a rest day, so it isn't counted.
    @discardableResult public func trainAnyway() -> Task<Void, Never>? {
        trainedToday ? nil : Task { [usage] in await usage.record(.trainedOnRestDay) }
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
        // Every program's exercises: the plan may have dropped one since.
        let known = library.merging(programs.flatMap(\.exercises).map { ($0.id, $0) }) { mine, _ in mine }
        return TodayPlan(logged: log, names: known.mapValues(\.name), kinds: known.mapValues(Self.kind))
    }

    /// The last change couldn't be saved: it holds only until Crux closes.
    public private(set) var unsaved = false

    func save() async {
        unsaved = (try? await store.save(setup)) == nil
        await refresh()
    }

    func build(skipping done: Set<Session.ID>) -> TodaySession? {
        var from = now()
        while let next = plan.next(from: from, calendar: calendar) {
            guard done.contains(next.session.id) else { return build(next.session, on: next.date) }
            from = calendar.adding(days: 1, to: next.date)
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
            names: built.names, howTo: library.mapValues { HowTo(name: $0.name, cues: $0.cues, video: Self.video($0)) },
            plan: built.plan, readiness: readiness, eased: eased)
    }

    /// A session as the current location can run it.
    func built(_ session: Session, readiness: Readiness? = nil) -> Built? {
        var session = session
        let readiness = readiness ?? setup.readiness[session.id]
        session.items = readiness?.adjust(session.items, library: library) ?? session.items
        if let crag = setup.location(for: session), crag.isCrag {
            let items = CragDay.warmUp(
                session.items, equipment: crag.available,
                fingers: setup.profile.fingerGate == nil && !setup.injuredRegions(in: programs).contains(.fingers))
            guard var warm = built(session, items: items) else { return nil }
            warm.plan.climbOutside(cragFocus(for: session))
            return warm
        }
        guard let whole = built(session, items: session.items) else { return nil }
        let limit = setup.profile.minutes(on: session.day)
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

    /// The program's name, unless it's a climbing program and this day has none.
    func heading(_ items: [Prescription]) -> String {
        let climbing = programs.contains { $0.goal == title && $0.exercises.contains { $0.part == .climbing } }
        return climbing && !items.contains { library[$0.exerciseID]?.part == .climbing }
            ? PartSections.title(.strength) : title
    }

    /// `items` of a session as the current location can run them.
    func built(_ session: Session, items: [Prescription]) -> Built? {
        let location = setup.location(for: session) ?? Location(id: UUID(), name: "No equipment", equipment: [])
        guard
            let steps = try? SessionBuilder(
                library: library, location: location,
                loading: Loading(bodyweightKg: setup.profile.weightKg, last: last),
                order: setup.order
            ).build(items)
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
            title: heading(items), location: location.name, steps: steps, names: names,
            media: library.compactMapValues(Self.video), cues: library.mapValues(\.cues), swaps: swaps,
            slots: slots, needs: needs, order: items.map(\.exerciseID),
            kinds: library.mapValues(Self.kind).merging(items.filter(\.care).map { ($0.exerciseID, .care) }) { $1 })
        plan.session = session.id
        plan.place = location.id
        plan.limit = setup.profile.minutes(on: session.day)
        plan.fit = setup.fits[session.id]
        return (steps, names, plan)
    }

    /// Its demo, only over https.
    static func video(_ exercise: Exercise) -> URL? {
        exercise.media?.scheme == "https" ? exercise.media : nil
    }

    static func kind(_ exercise: Exercise) -> TodayPlan.Kind {
        exercise.part == .climbing ? .climbing : exercise.demand == .rehab ? .care : .strength
    }

}

/// A rehab phase suggestion on Today.
public struct RehabSuggestion: Identifiable, Sendable {
    public let condition: Condition
    public let advice: RehabAdvice
    public var id: Condition.ID { condition.id }
}
