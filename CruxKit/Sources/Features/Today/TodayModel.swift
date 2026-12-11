import Domain
import Foundation
import Observation
import Synchronization

/// The next planned session, built for the current location.
public struct TodaySession: Equatable, Sendable {
    public let sessionID: Session.ID
    public let date: Date
    public let isToday: Bool
    public let steps: [Step]
    public let names: [Exercise.ID: String]
    public let plan: TodayPlan
    /// Equipment to ask about before starting, when the location can't do every exercise yet.
    public let question: Equipment?

    /// Nothing to run until the location can do at least one exercise.
    public var canStart: Bool { !steps.isEmpty }
}

/// Today (design 2): schedules the user's goals, picks the next session not yet done, and builds it for the sticky
/// location. Equipment is asked about on demand, one item at a time, and saved to the location.
@MainActor @Observable
public final class TodayModel {
    public private(set) var setup: Setup
    public private(set) var today: TodaySession?
    /// The Plan tab's view of the current week.
    public private(set) var week: PlanWeek?
    /// The location chips are open under the pill.
    public private(set) var choosingPlace = false
    let programs: [Program]
    let schedule: Schedule
    /// The lead goal's Program names the session: the primary goal, as the Planner leads with it, else the most urgent.
    let title: String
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
        let planned = setup.goals.compactMap { goal in
            programs.first { $0.id == goal.programID }.map { PlannedProgram(program: $0, role: goal.role) }
        }
        title = planned.sorted { Self.lead($0) < Self.lead($1) }.prefix(1).map(\.program.goal).joined()
        schedule = Planner(makeID: Self.stableIDs()).schedule(
            planned, days: setup.profile.days, minutesPerSession: setup.profile.minutesPerSession, start: setup.start)
    }

    /// Goals nothing bundled fits; they wait for research.
    public var needsResearch: [Goal] {
        setup.goals.filter { goal in !programs.contains { $0.id == goal.programID } }
    }

    public func refresh() async {
        let done = Set(((try? await logs.logs()) ?? []).map(\.sessionID))
        today = build(skipping: done)
        week = PlanWeek(
            plan: schedule.plan, at: now(), done: done, names: schedule.library.mapValues(\.name), calendar: calendar)
    }

    public func answer(has: Bool) async {
        guard let item = today?.question else { return }
        setup.answer(item, has: has)
        await usage.record(.equipmentAnswered)
        await save()
    }

    public func togglePlaces() {
        choosingPlace.toggle()
    }

    public func use(_ location: Location.ID) async {
        choosingPlace = false
        setup.use(location)
        await usage.record(.locationChanged)
        await save()
    }

    func save() async {
        try? await store.save(setup)
        await refresh()
    }

    func build(skipping done: Set<Session.ID>) -> TodaySession? {
        var from = now()
        while let next = schedule.plan.next(from: from, calendar: calendar) {
            guard done.contains(next.session.id) else { return build(next.session, on: next.date) }
            from = calendar.date(byAdding: .day, value: 1, to: next.date)!
        }
        return nil
    }

    func build(_ session: Session, on date: Date) -> TodaySession? {
        let location = setup.location ?? Location(id: UUID(), name: "No equipment", equipment: [])
        guard let built = try? SessionBuilder(library: schedule.library, location: location).build(session.items)
        else { return nil }
        let names = schedule.library.mapValues(\.name)
        return TodaySession(
            sessionID: session.id, date: date, isToday: calendar.isDate(date, inSameDayAs: now()), steps: built.steps,
            names: names,
            plan: TodayPlan(title: title, location: location.name, steps: built.steps, names: names),
            question: setup.location?.question(for: built.missing, order: session.items.map(\.exerciseID)))
    }

    static func lead(_ planned: PlannedProgram) -> (Int, Int) {
        (planned.role == .primary ? 0 : 1, planned.role.rawValue)
    }

    /// Same setup, same session ids on every launch, so logs keep pointing at their planned session.
    static func stableIDs() -> @Sendable () -> UUID {
        let count = Mutex(0)
        return {
            let k = count.withLock { n in
                n += 1
                return n
            }
            return UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", k))!
        }
    }
}
