import Domain
import Foundation
import SwiftUI
import Testing

@testable import Features

@MainActor
struct TodayModelTests {
    static let hang = Exercise(
        id: "hang", name: "Max hang", regions: [.fingers], demand: .strength, mode: .timed,
        variants: [Variant(equipment: ["hangboard"], load: .edge)])
    static let pull = Exercise(
        id: "pull", name: "Pull-up", regions: [.pull], demand: .strength, mode: .reps,
        variants: [Variant(equipment: ["pull-up-bar"], load: .addedKg), Variant(equipment: ["rings"], load: .addedKg)])
    static let program = Program(
        id: UUID(), goal: "Finger strength", exercises: [hang, pull],
        phases: [
            ProgramPhase(
                name: "Base", weeks: 2, sessionsPerWeek: 2,
                items: [
                    Prescription(
                        exerciseID: "hang", sets: 2, dose: .time(.seconds(10)), load: .edge(mm: 20, kg: 0),
                        rest: .seconds(120), targetRPE: RPE(8)),
                    Prescription(
                        exerciseID: "pull", sets: 2, dose: .reps(5), load: .addedKg(0), rest: .seconds(90),
                        targetRPE: RPE(8)),
                ])
        ], claims: [], sources: [])

    static var calendar: Calendar {
        var c = Calendar(identifier: .iso8601)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }
    // 2001-01-01 is a Monday.
    let monday = Date(timeIntervalSinceReferenceDate: 9 * 3_600)
    let home = Location(id: UUID(), name: "Home", equipment: ["hangboard"])
    let gym = Location(id: UUID(), name: "Gym", equipment: ["hangboard", "pull-up-bar"])
    let store = FakeSetups()
    let logs = FakeLogs()
    let usage = FakeUsage()

    func setup(goals: [Goal]? = nil) -> Setup {
        Setup(
            profile: Profile(
                ageBand: .adult, experience: .intermediate, grades: [], days: [.monday, .wednesday],
                minutesPerSession: 60, locations: [home, gym]),
            goals: goals ?? [Goal(id: UUID(), text: "fingers", role: .primary, programID: Self.program.id)],
            locationID: home.id, start: monday)
    }

    func model(_ setup: Setup, at date: Date? = nil) async -> TodayModel {
        let m = TodayModel(
            setup: setup, programs: [Self.program], store: store, logs: logs, usage: usage,
            now: { [monday] in date ?? monday }, calendar: Self.calendar)
        await m.refresh()
        return m
    }

    @Test func todaysSessionAtTheCurrentLocationAsksForMissingEquipment() async {
        let m = await model(setup())
        #expect(m.today?.plan.title == "Finger strength" && m.today?.plan.location == "Home")
        #expect(m.today?.canStart == true)
        #expect(m.week?.week == 1 && m.week?.days.first?.today == true)
        #expect(m.today?.plan.rows.map(\.name) == ["Max hang"] && m.today?.isToday == true)
        #expect(m.today?.question == "pull-up-bar")
    }

    @Test func answeringSavesToTheLocationAndRebuilds() async {
        let m = await model(setup())
        await m.answer(has: false)
        #expect(m.today?.question == "rings")
        await m.answer(has: true)
        #expect(m.today?.question == nil && m.today?.plan.rows.map(\.name) == ["Max hang", "Pull-up"])
        #expect(await store.stored?.location?.equipment == ["hangboard", "rings"])
        #expect(await usage.events.filter { $0 == .equipmentAnswered }.count == 2)
    }

    @Test func changingLocationIsSticky() async {
        let m = await model(setup())
        await m.use(gym.id)
        #expect(m.today?.plan.location == "Gym" && m.today?.question == nil)
        #expect(await store.stored?.locationID == gym.id)
        #expect(await usage.events.contains(.locationChanged))
    }

    @Test func aSessionDoneTodayMovesToTheNextDay() async {
        let first = await model(setup())
        let id = first.today!.sessionID
        await logs.save(SessionLog(id: UUID(), sessionID: id, date: monday))
        let m = await model(setup())
        #expect(m.today?.isToday == false && m.today?.sessionID != id)
        #expect(
            m.today?.date == Self.calendar.date(byAdding: .day, value: 2, to: Self.calendar.startOfDay(for: monday)))
    }

    @Test func sessionIDsAreStableAcrossLaunches() async {
        let a = await model(setup())
        let b = await model(setup())
        #expect(a.today?.sessionID == b.today?.sessionID)
    }

    @Test func goalsWithoutAProgramNeedResearch() async {
        let typed = Goal(id: UUID(), text: "surf pop-up", role: .primary)
        let m = await model(setup(goals: [typed]))
        #expect(m.today == nil && m.needsResearch == [typed])
        var picked: [Goal] = []
        let view = TodayView(model: m, start: { _ in }, research: { picked.append($0) })
        #expect(ImageRenderer(content: view.frame(width: 390, height: 844)).cgImage != nil)
        view.pick(typed)()
        #expect(picked == [typed])
    }

    @Test func afterThePlanEndsNothingIsScheduled() async {
        let m = await model(setup(), at: monday.addingTimeInterval(30 * 86_400))
        #expect(m.today == nil && m.needsResearch.isEmpty)
    }

    @Test func unreadableLogsCountAsNothingDone() async {
        let m = TodayModel(
            setup: setup(), programs: [Self.program], store: store, logs: BrokenLogs(), usage: usage,
            now: { [monday] in monday }, calendar: Self.calendar)
        await m.refresh()
        #expect(m.today?.isToday == true)
    }

    @Test func aSessionThatCannotBeBuiltShowsNothing() async {
        var broken = Self.program
        broken.phases[0].items[0].exerciseID = "ghost"
        let m = TodayModel(
            setup: setup(goals: [Goal(id: UUID(), text: "x", role: .primary, programID: broken.id)]),
            programs: [broken],
            store: store, logs: logs, usage: usage, now: { [monday] in monday }, calendar: Self.calendar)
        await m.refresh()
        #expect(m.today == nil)
    }

    @Test func thePrimaryGoalNamesTheSession() async {
        let elbow = Program(
            id: UUID(), goal: "Elbow", exercises: Self.program.exercises, phases: Self.program.phases, claims: [],
            sources: [])
        let goals = [
            Goal(id: UUID(), text: "elbow", role: .rehab, programID: elbow.id),
            Goal(id: UUID(), text: "fingers", role: .primary, programID: Self.program.id),
        ]
        let m = TodayModel(
            setup: setup(goals: goals), programs: [Self.program, elbow], store: store, logs: logs, usage: usage,
            now: { [monday] in monday }, calendar: Self.calendar)
        await m.refresh()
        #expect(m.today?.plan.title == "Finger strength")
    }

    @Test func noLocationBuildsWithNoEquipment() async {
        var s = setup()
        s.profile.locations = []
        let m = await model(s)
        #expect(m.today?.plan.location == "No equipment" && m.today?.plan.rows.isEmpty == true)
        #expect(m.today?.canStart == false)
        _ = render(m)
        await m.answer(has: true)
        #expect(m.today?.question == nil)
    }

    func render(_ m: TodayModel, start: @escaping (TodaySession) -> Void = { _ in }) -> TodayView {
        let view = TodayView(model: m, start: start, research: { _ in })
        #expect(ImageRenderer(content: view.frame(width: 390, height: 844)).cgImage != nil)
        return view
    }

    @Test func viewStartsOnlyOnTapAndItsControlsReachTheModel() async {
        let m = await model(setup())
        var started: [Session.ID] = []
        let view = render(m) { started.append($0.sessionID) }
        #expect(started.isEmpty)
        view.begin(m.today!)()
        #expect(started == [m.today!.sessionID])
        m.togglePlaces()
        #expect(m.choosingPlace)
        _ = render(m)
        view.answer(true)
        view.use(gym.id)
        for _ in 0..<50 where await usage.events.count < 2 { await Task.yield() }
        #expect(Set(await usage.events) == [.equipmentAnswered, .locationChanged])
        for _ in 0..<50 where m.choosingPlace { await Task.yield() }
        #expect(!m.choosingPlace)
        let row = TodayRow(row: .init(name: "Hips", dose: "1 × 8", load: "", inRest: true))
        #expect(ImageRenderer(content: row.frame(width: 390)).cgImage != nil)
    }

    @Test func viewRendersFutureAndEmptyDays() async {
        let done = await model(setup())
        await logs.save(SessionLog(id: UUID(), sessionID: done.today!.sessionID, date: monday))
        _ = render(await model(setup()))
        _ = render(await model(setup(goals: [Goal(id: UUID(), text: "surf", role: .primary)])))
        _ = render(await model(setup(), at: monday.addingTimeInterval(30 * 86_400)))
        #expect(TodayView.name("pull-up-bar") == "a pull up bar")
        #expect(TodayView.empty([]) == "Your plan has no more sessions.")
        #expect(
            TodayView.empty([Goal(id: UUID(), text: "surf", role: .primary)])
                == "Research your goal to add it to the plan.")
    }
}
