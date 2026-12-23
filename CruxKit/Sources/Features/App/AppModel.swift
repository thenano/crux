import Domain
import Foundation

/// What the app runs on, built by the composition root.
public struct AppServices {
    public var programs: [Program]
    public var setups: any SetupRepository
    public var logs: any SessionLogRepository
    public var researched: any ProgramRepository
    public var usage: any UsageCounter
    public var keys: any KeyStore
    public var notifier: any Notifier
    public var calendars: any CalendarStore
    /// Research with the stored key; nil without one (the Claude app handoff is offered instead).
    public var researcher: () -> (any Researcher)?
    public var handoff: () -> any ResearchHandoff
    public var advisor: (any PlanAdvisor)?
    /// Plan feedback with the stored key; nil without one (the Claude app handoff is offered instead).
    public var claude: () -> (any PlanAdvisor)?
    public var cues: @MainActor () -> (any CuePlayer)?
    public var live: @MainActor () -> (any LivePresenter)?
    /// Keeps research going outside the app.
    public var background: (any Backgrounding)?
    public var leadIn: Duration
    public var now: @Sendable () -> Date
    public var calendar: Calendar

    public init(
        programs: [Program], setups: any SetupRepository, logs: any SessionLogRepository,
        researched: any ProgramRepository, usage: any UsageCounter, keys: any KeyStore, notifier: any Notifier,
        calendars: any CalendarStore,
        researcher: @escaping () -> (any Researcher)?, handoff: @escaping () -> any ResearchHandoff,
        advisor: (any PlanAdvisor)?, claude: @escaping () -> (any PlanAdvisor)? = { nil },
        cues: @escaping @MainActor () -> (any CuePlayer)?,
        live: @escaping @MainActor () -> (any LivePresenter)?, background: (any Backgrounding)? = nil,
        leadIn: Duration, now: @escaping @Sendable () -> Date, calendar: Calendar
    ) {
        self.background = background
        self.programs = programs
        self.setups = setups
        self.logs = logs
        self.researched = researched
        self.usage = usage
        self.keys = keys
        self.notifier = notifier
        self.calendars = calendars
        self.researcher = researcher
        self.handoff = handoff
        self.advisor = advisor
        self.claude = claude
        self.cues = cues
        self.live = live
        self.leadIn = leadIn
        self.now = now
        self.calendar = calendar
    }
}

/// The app's flow: first launch shows onboarding; after that, Today for the saved setup, with the workout, Edit plan,
/// plan feedback and research on top.
@MainActor @Observable
public final class AppModel {
    let services: AppServices
    public private(set) var onboarding: Onboarding
    public private(set) var today: TodayModel?
    public private(set) var loaded = false
    /// The saved setup exists but can't be read (e.g. after a format change); never overwritten silently.
    public private(set) var unreadable = false
    public private(set) var settings: DataSettings?
    public let aiKey: AIKey
    public private(set) var researched: [Program] = []
    public var runner: WorkoutRunner?
    public var editing: Onboarding?
    public var feedback: FeedbackFlow?
    public var research: ResearchFlow?
    /// Runs still going or waiting for approval, by goal, so leaving the screen doesn't lose them.
    var flows: [Goal.ID: ResearchFlow] = [:]
    /// Results already on screen once; they don't reopen by themselves.
    var reviewed: Set<Program.ID> = []
    public enum Screen: Hashable, Sendable { case today, plan, settings }
    /// The tab on screen.
    public var screen = Screen.today
    /// The calendar screen, from the Plan tab.
    public var calendarOpen = false
    public let keeper: AgendaKeeper
    /// Set on save; research opens once the edit pages have closed (two covers can't change in one update).
    var pendingResearch = false

    public init(services: AppServices) {
        self.services = services
        onboarding = Onboarding(programs: services.programs, usage: services.usage, now: services.now)
        aiKey = AIKey(keys: services.keys, usage: services.usage)
        keeper = AgendaKeeper(
            notifier: services.notifier, calendars: services.calendars, calendar: services.calendar, now: services.now)
    }

    var programs: [Program] { services.programs + researched }

    public func load() async {
        settings = DataSettings(
            setups: services.setups, logs: services.logs, programs: services.researched, usage: services.usage,
            keys: services.keys, erased: { [weak self] in await self?.erased() })
        researched = (try? await services.researched.programs()) ?? []
        do {
            if let saved = try await services.setups.setup() { show(saved) }
            loaded = true
        } catch {
            unreadable = true
        }
    }

    /// From onboarding or Edit plan: Today opens only once the setup is saved (a failed save leaves the pages up to
    /// try again), the plan is rebuilt with logs kept, and a typed goal is researched next as the last step.
    public func finish(_ setup: Setup) async {
        guard (try? await services.setups.save(setup)) != nil else {
            (editing ?? onboarding).unsaved = true
            return
        }
        let kept = Set(setup.goals.map(\.id))
        for (id, flow) in flows where !kept.contains(id) {
            flow.cancel()
            flows[id] = nil
        }
        show(setup)
        pendingResearch = true
        if editing == nil {
            researchNext()
            await askNotifications()
        } else {
            editing = nil
        }
    }

    /// End of onboarding: reminders need the user's yes; allowed, they're scheduled at once.
    func askNotifications() async {
        await services.usage.record(.notificationsAsked)
        guard await services.notifier.authorize() else { return }
        await services.usage.record(.notificationsAllowed)
        await today?.refresh()
    }

    public func openCalendar() {
        calendarOpen = true
        Task { await services.usage.record(.calendarOpened) }
    }

    func erased() async {
        today = nil
        research = nil
        feedback = nil
        flows.values.forEach { $0.cancel() }
        flows = [:]
        aiKey.erased()
        await keeper.clear()
        researched = []
        unreadable = false
        onboarding = Onboarding(programs: services.programs, usage: services.usage, now: services.now)
        loaded = true
    }

    /// Rebuilds the plan and loads it at once, so the Plan tab is current even before Today is opened.
    func show(_ setup: Setup) {
        let model = TodayModel(
            setup: setup, programs: programs, store: services.setups, logs: services.logs, usage: services.usage,
            now: services.now, calendar: services.calendar)
        model.keeper = keeper
        today = model
        Task { await model.refresh() }
    }

    public func edit() {
        guard let today else { return }
        editing = Onboarding(
            editing: today.setup, programs: programs, usage: services.usage, planEnded: today.week == nil,
            now: services.now)
    }

    /// A "pain logged" row: the edit pages, open on the pain questions for that area.
    public func triage(_ region: Region) {
        edit()
        editing?.check(pain: region)
    }

    /// After the edit pages close: research a typed goal saved there.
    public func researchNext() {
        guard pendingResearch else { return }
        pendingResearch = false
        if let goal = today?.needsResearch.first { open(goal) }
    }

    public func askFeedback() {
        guard let today else { return }
        feedback = FeedbackFlow(
            health: today.hasHealth, context: today.adviceContext(health:), apply: today.apply,
            preview: today.preview, usage: services.usage, local: services.advisor, claude: services.claude())
    }

    public func start(_ session: TodaySession) {
        guard let today else { return }
        runner = WorkoutRunner(
            sessionID: session.sessionID, steps: session.steps, names: session.names, howTo: session.howTo,
            logs: services.logs,
            usage: services.usage, now: services.now, cues: services.cues(), live: services.live(),
            leadIn: services.leadIn, place: session.plan.location, readiness: session.readiness,
            rehab: today.setup.rehabExercises(in: today.library, members: today.members))
    }

    /// The workout cover went away, closed or finished: its Live Activity ends and Today picks up the new log.
    public func workoutEnded(_ runner: WorkoutRunner) async {
        runner.endLive()
        await runner.pending?.value
        await today?.refresh()
    }

    /// Research a typed goal: with the stored key when there is one, otherwise through the Claude app. A pain goal's
    /// name goes out only after the user agrees on that screen; conditions never do. An approved Program is stored on
    /// device and joins the plan.
    public func open(_ goal: Goal) {
        if let flow = flows[goal.id], Self.keeps(flow) {
            research = flow
            return
        }
        guard let setup = today?.setup else { return }
        let flow = ResearchFlow(
            goal: goal, health: setup.isHealth(goal), request: setup.researchRequest(for: goal),
            injured: setup.injuredRegions(in: programs), direct: self.services.researcher(), key: aiKey,
            handoff: services.handoff(), usage: services.usage, now: services.now, background: services.background,
            approved: adopt)
        flows[goal.id] = flow
        research = flow
    }

    /// The research screen closes. A result seen there won't reopen on return.
    public func closeResearch() {
        if let id = research.flatMap(Self.result) { reviewed.insert(id) }
        research = nil
    }

    /// A tapped reminder: what it asks is on Today.
    public func openToday() { screen = .today }

    /// Crux is back in the foreground: Today catches up with the date, and a result that finished out of sight opens
    /// for review, once.
    public func returned() {
        runner?.comeBack()
        if runner == nil { Task { await today?.refresh() } }
        guard research == nil, runner == nil, editing == nil else { return }
        research = flows.values.first { Self.result($0).map { !reviewed.contains($0) } ?? false }
        if let id = research.flatMap(Self.result) { reviewed.insert(id) }
    }

    /// Crux left the screen.
    public func left() { runner?.leave() }

    static func result(_ flow: ResearchFlow) -> Program.ID? {
        if case .approve(let program) = flow.stage { program.id } else { nil }
    }

    /// Worth reopening: still running, or a result waiting for approval.
    static func keeps(_ flow: ResearchFlow) -> Bool {
        switch flow.stage {
        case .working, .approve: true
        default: false
        }
    }

    /// Today's line under a goal's research row while a run is out of sight.
    public func researchStatus(_ goal: Goal) -> String? {
        switch flows[goal.id]?.stage {
        case .working: flows[goal.id]?.stepText
        case .approve: "Ready to review"
        default: nil
        }
    }

    /// The setup is saved first, so a stored Program is never left without its goal (a goal pointing at a missing
    /// Program just asks for research again).
    func adopt(_ goal: Goal, _ program: Program) async -> Bool {
        guard var setup = today?.setup, setup.goals.contains(where: { $0.id == goal.id }) else { return false }
        setup.adopt(program, for: goal.id)
        do {
            try await services.setups.save(setup)
            try await services.researched.save(program)
        } catch {
            return false
        }
        researched.append(program)
        show(setup)
        return true
    }
}
