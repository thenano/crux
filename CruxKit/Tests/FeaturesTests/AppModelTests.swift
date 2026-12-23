import Domain
import Foundation
import SwiftUI
import Testing

@testable import Features

/// A setup store whose saves or reads can fail.
actor FlakySetups: SetupRepository {
    struct Broken: Error {}
    var stored: Setup?
    var failSave = false
    var failRead = false
    func setup() throws -> Setup? {
        if failRead { throw Broken() }
        return stored
    }
    func save(_ setup: Setup) throws {
        if failSave { throw Broken() }
        stored = setup
    }
    func deleteAll() { stored = nil }
    func breakSaves() { failSave = true }
    func breakReads() { failRead = true }
}

actor BrokenPrograms: ProgramRepository {
    func programs() throws -> [Program] { throw FakeKeys.Broken() }
    func unread() throws -> [String] { throw FakeKeys.Broken() }
    func save(_ program: Program) throws { throw FakeKeys.Broken() }
    func deleteAll() {}
}

@MainActor
struct AppModelTests {
    let setups = FlakySetups()
    let usage = FakeUsage()
    let notifier = FakeNotifier()
    let program = TodayModelTests.program

    func app(researched: any ProgramRepository = FakePrograms(), researcher: (any Researcher)? = nil) -> AppModel {
        AppModel(
            services: AppServices(
                programs: [program], setups: setups, logs: FakeLogs(), researched: researched, usage: usage,
                keys: FakeKeys(), notifier: notifier, calendars: FakeCalendars(), researcher: { researcher },
                handoff: { StubHandoff(program: nil) }, advisor: nil,
                cues: { Cues() }, live: { Live() }, leadIn: .zero,
                now: { Date(timeIntervalSinceReferenceDate: 9 * 3_600) }, calendar: TodayModelTests.calendar))
    }

    func setup(typed: Bool = false) -> Setup {
        var goals = [Goal(id: UUID(), text: "fingers", role: .primary, programID: program.id)]
        if typed { goals.append(Goal(id: UUID(), text: "Shoulder stability", role: .secondary)) }
        return Setup(
            profile: Profile(
                ageBand: .adult, experience: .intermediate, days: [.monday, .wednesday],
                minutesPerSession: 60, locations: [Location(id: UUID(), name: "Home", equipment: ["hangboard"])]),
            goals: goals, locationID: nil, start: Date(timeIntervalSinceReferenceDate: 9 * 3_600))
    }

    @Test func aTappedReminderOpensToday() {
        let app = app()
        app.screen = .plan
        app.openToday()
        #expect(app.screen == .today)
    }

    @Test func firstLaunchOnboardsThenSavingOpensToday() async throws {
        let app = app()
        await app.load()
        #expect(app.loaded && app.today == nil && app.settings != nil)
        await app.finish(setup())
        #expect(app.today != nil && app.research == nil)
        #expect(await setups.stored != nil)
        let allowed = await usage.events.contains(.notificationsAllowed)
        #expect(await notifier.asked == 1 && allowed)
        app.openCalendar()
        #expect(app.calendarOpen && app.today?.keeper === app.keeper)
        await wait { await !usage.events.contains(.calendarOpened) }
    }

    @Test func declinedNotificationsScheduleNothingNew() async throws {
        await notifier.set(allow: false)
        let app = app()
        await app.load()
        await app.finish(setup())
        let allowed = await usage.events.contains(.notificationsAllowed)
        #expect(await notifier.asked == 1 && !allowed)
    }

    @Test func aFailedSaveKeepsTheOnboardingPagesUp() async throws {
        let app = app()
        await app.load()
        await setups.breakSaves()
        await app.finish(setup())
        #expect(app.today == nil && app.onboarding.unsaved)
        let page = OnboardingView(model: app.onboarding, done: { _ in })
        #expect(ImageRenderer(content: page.frame(width: 390, height: 844)).cgImage != nil)
    }

    @Test func anUnreadableSetupIsNeverOverwritten() async throws {
        await setups.breakReads()
        let app = app(researched: BrokenPrograms())
        await app.load()
        #expect(app.unreadable && !app.loaded && app.researched.isEmpty)
    }

    @Test func eraseStartsOver() async throws {
        try await setups.save(setup())
        let app = app()
        await app.load()
        #expect(app.today != nil)
        app.open(Goal(id: UUID(), text: "surf", role: .secondary))
        #expect(app.flows.count == 1)
        app.aiKey.draft = "sk-ant-api03-abcdefghijklmnop"
        await app.aiKey.save()
        await wait { await notifier.pending.isEmpty }
        await app.settings?.deleteAll()
        #expect(app.today == nil && app.loaded && !app.unreadable && !app.aiKey.saved && app.keeper.slots.isEmpty)
        #expect(await notifier.pending.isEmpty)
    }

    @Test func editingThenSavingResearchesATypedGoalOnceThePagesClose() async throws {
        try await setups.save(setup())
        let app = app()
        app.researchNext()
        app.edit()
        #expect(app.editing == nil)
        await app.load()
        app.edit()
        #expect(app.editing != nil)
        await app.finish(setup(typed: true))
        #expect(app.editing == nil && app.research == nil)
        app.researchNext()
        #expect(app.research?.goal.text == "Shoulder stability")
        app.triage(.fingers)
        #expect(app.editing != nil)
    }

    @Test func aNewTypedGoalIsResearchedRightAway() async throws {
        let app = app()
        await app.load()
        await app.finish(setup(typed: true))
        #expect(app.research != nil)
    }

    @Test func researchKeepsRunningOutOfSight() async throws {
        // Has a claim, so the safety gate keeps it.
        let gate = Gate(program: ResearchFlowTests().program)
        let app = app(researcher: gate)
        try await setups.save(setup(typed: true))
        await app.load()
        let typed = app.today!.setup.goals[1]
        #expect(app.researchStatus(typed) == nil)
        app.open(typed)
        let flow = try #require(app.research)
        let running = Task { await flow.researchDirectly() }
        await wait { flow.progress != .checking(done: 0, of: 2) }
        app.research = nil
        #expect(app.researchStatus(typed) == "Step 2 of 3 · Checking sources · 1 of 2")
        app.open(typed)
        #expect(app.research === flow)
        gate.open.yield()
        await running.value
        #expect(app.researchStatus(typed) == "Ready to review")
        await flow.discard()
        app.open(typed)
        #expect(app.research !== flow && app.researchStatus(typed) == nil)
    }

    @Test func aResultThatArrivedWhileAwayReopensOnceOnReturn() async throws {
        let gate = Gate(program: ResearchFlowTests().program)
        let app = app(researcher: gate)
        try await setups.save(setup(typed: true))
        await app.load()
        app.open(app.today!.setup.goals[1])
        let flow = try #require(app.research)
        let running = Task { await flow.researchDirectly() }
        await wait { flow.progress == nil }
        app.closeResearch()
        app.returned()
        #expect(app.research == nil)
        gate.open.yield()
        await running.value
        app.returned()
        #expect(app.research === flow)
        app.closeResearch()
        app.returned()
        #expect(app.research == nil)
    }

    @Test func droppingAGoalStopsItsResearch() async throws {
        let app = app(researcher: Gate(program: ResearchFlowTests().program))
        try await setups.save(setup(typed: true))
        await app.load()
        app.open(app.today!.setup.goals[1])
        #expect(app.flows.count == 1)
        await app.finish(setup())
        #expect(app.flows.isEmpty)
    }

    @Test func anApprovedProgramJoinsThePlan() async throws {
        let researched = FakePrograms()
        let app = app(researched: researched)
        let goal = Goal(id: UUID(), text: "Shoulder stability", role: .secondary)
        #expect(await !app.adopt(goal, program))
        app.open(goal)
        #expect(app.research == nil)
        try await setups.save(setup(typed: true))
        await app.load()
        let shoulder = Program(
            id: UUID(), goal: "Shoulder stability", exercises: program.exercises, phases: program.phases, claims: [],
            sources: [])
        let typed = app.today!.setup.goals[1]
        #expect(await app.adopt(typed, shoulder))
        #expect(app.researched == [shoulder] && app.today?.setup.goals[1].programID == shoulder.id)
        #expect(await researched.stored == [shoulder])
        #expect(await !app.adopt(Goal(id: UUID(), text: "gone", role: .secondary), shoulder))
        await setups.breakSaves()
        #expect(await !app.adopt(typed, shoulder))
        await app.today?.save()
        #expect(app.today?.unsaved == true)
    }

    @Test func feedbackAndWorkoutsRunFromToday() async throws {
        let app = app()
        app.askFeedback()
        #expect(app.feedback == nil)
        try await setups.save(setup())
        await app.load()
        await app.today?.refresh()
        app.askFeedback()
        #expect(app.feedback != nil)
        let today = try #require(app.today?.today)
        app.start(today)
        let runner = try #require(app.runner)
        #expect(runner.howTo == today.howTo && today.howTo.values.contains { !$0.isEmpty })
        app.left()
        #expect(runner.away)
        app.returned()
        #expect(!runner.away)
        await app.workoutEnded(runner)
    }
}
