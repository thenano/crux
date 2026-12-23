import Domain
import Foundation
import SwiftUI
import Testing

@testable import Features

@MainActor
struct TodayModelTests {
    static let hang = Exercise(
        id: "hang", name: "Max hang", regions: [.fingers], demand: .strength, mode: .timed,
        variants: [Variant(equipment: ["hangboard"], load: .edge)], media: URL(string: "https://example.com/hang"))
    static let pull = Exercise(
        id: "pull", name: "Pull-up", regions: [.pull], demand: .strength, mode: .reps,
        variants: [Variant(equipment: ["pull-up-bar"], load: .addedKg), Variant(equipment: ["rings"], load: .addedKg)],
        media: URL(string: "http://example.com/pull"))
    static let program = Program(
        id: UUID(), goal: "Finger strength", exercises: [hang, pull],
        phases: [
            ProgramPhase(
                name: "Base", type: .base, weeks: 2, sessionsPerWeek: 2,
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
                ageBand: .adult, experience: .intermediate, days: [.monday, .wednesday],
                minutesPerSession: 60, locations: [home, gym]),
            goals: goals ?? [Goal(id: UUID(), text: "fingers", role: .primary, programID: Self.program.id)],
            locationID: home.id, start: monday)
    }

    /// Every day at the Gym, which can run the whole program.
    func atGym(goals: [Goal]? = nil) -> Setup {
        var s = setup(goals: goals)
        s.locationID = gym.id
        return s
    }

    func model(_ setup: Setup, at date: Date? = nil) async -> TodayModel {
        let m = TodayModel(
            setup: setup, programs: [Self.program], store: store, logs: logs, usage: usage,
            now: { [monday] in date ?? monday }, calendar: Self.calendar)
        await m.refresh()
        return m
    }

    @Test func todaysSessionAtTheCurrentLocationLeavesOutWhatItCantDo() async {
        let m = await model(setup())
        #expect(m.today?.plan.title == "Finger strength" && m.today?.plan.location == "Home")
        #expect(m.today?.canStart == true)
        #expect(m.week?.index == 0 && m.week?.days.first?.today == true)
        #expect(m.today?.plan.rows.map(\.name) == ["Max hang"] && m.today?.isToday == true)
    }

    @Test func aSwapStaysForTheRestOfThePlan() async throws {
        let row = Exercise(
            id: "row", name: "Inverted row", regions: [.pull], demand: .strength, mode: .reps,
            variants: [Variant(equipment: [], load: .bodyweight)])
        var program = Self.program
        program.exercises.append(row)
        program.phases[0].items[1].alternatives = ["row"]
        var s = setup()
        s.locationID = gym.id
        let m = TodayModel(
            setup: s, programs: [program], store: store, logs: logs, usage: usage, now: { [monday] in monday },
            calendar: Self.calendar)
        await m.refresh()
        let first = try #require(m.today?.plan.rows.flatMap(\.swaps).first)
        #expect(first.slot == "pull")
        let other = first.to == "row" ? "Inverted row" : "Pull-up"
        await m.change(.swap(first))
        #expect(m.today?.plan.rows.map(\.name).contains(other) == true)
        #expect(await store.stored?.swaps == ["pull": first.to])
        #expect(await usage.events.contains(.exerciseSwapped))
        let hang = try #require(m.today?.plan.rows.first { $0.name == "Max hang" })
        #expect(hang.slot == "hang" && m.removed.isEmpty)
        let pullSlot = try #require(m.adviceContext(health: false).slots.first { $0.id == "pull" })
        #expect(pullSlot.alternatives.map(\.id) == [first.to == "row" ? "pull" : "row"])
        let mobility = Exercise(id: "m", name: "m", regions: [.hips], demand: .mobility, mode: .timed)
        let rehab = Exercise(id: "r", name: "r", regions: [.elbows], demand: .rehab, mode: .timed)
        #expect(TodayModel.kind(mobility) == .strength && TodayModel.kind(rehab) == .care)
        #expect(TodayModel.kind(row) == .strength)
        await m.change(.remove(slot: "hang"))
        #expect(m.today?.plan.rows.contains { $0.name == "Max hang" } == false)
        #expect(m.removed.map(\.name) == ["Max hang"] && m.removed.map(\.slot) == ["hang"])
        #expect(await store.stored?.removed == ["hang"] && TodayModel.name("gone", in: []) == "gone")
        var changes: [TodayPlan.Change] = []
        let plan = PlanView(
            week: m.week, open: { _ in }, close: {}, step: { _ in }, showStage: { _ in }, opened: { _ in },
            change: { changes.append($0) }, removed: m.removed, feedback: {}, edit: {})
        #expect(ImageRenderer(content: plan.frame(width: 390, height: 1400)).cgImage != nil)
        plan.restore("hang")()
        #expect(changes == [.restore(slot: "hang")])
        await m.change(.restore(slot: "hang"))
        #expect(m.today?.plan.rows.contains { $0.name == "Max hang" } == true && m.removed.isEmpty)
        await m.change(.swap(.init(slot: "pull", to: "pull")))
        let pull = try #require(m.today?.plan.rows.first { $0.name == "Pull-up" })
        #expect(pull.needs == ["pull-up-bar"] && hang.needs == ["hangboard"])
        await m.change(.lacks("pull-up-bar", at: nil))
        #expect(m.today?.plan.rows.contains { $0.name == "Pull-up" } == false)
        #expect(await store.stored?.location?.equipment == ["hangboard"])
        let lacking = TodayRow(
            row: .init(name: "Max hang", dose: "", load: "", inRest: false, needs: ["hangboard"]), opened: { _ in },
            change: { changes.append($0) })
        #expect(ImageRenderer(content: lacking.menu()).cgImage != nil)
        lacking.lack("hangboard")()
        #expect(changes.last == .lacks("hangboard", at: nil))
        let events = await usage.events
        #expect(
            events.contains(.exerciseRemoved) && events.contains(.exerciseRestored)
                && events.contains(.equipmentLacking))
        var swapped: [TodayPlan.Change] = []
        let view = TodayRow(
            row: .init(name: "Pull-up", dose: "", load: "", inRest: false, swaps: [first], slot: "pull"),
            opened: { _ in }, change: { swapped.append($0) })
        #expect(ImageRenderer(content: view.frame(width: 390)).cgImage != nil)
        #expect(ImageRenderer(content: view.menu()).cgImage != nil)
        #expect(ImageRenderer(content: view.swipe()).cgImage != nil)
        view.exchange(first)()
        #expect(ImageRenderer(content: VStack(content: view.options)).cgImage != nil)
        view.remove()
        let bare = TodayRow(
            row: .init(name: "Pull-up", dose: "", load: "", inRest: false), opened: { _ in },
            change: { swapped.append($0) })
        bare.remove()
        #expect(ImageRenderer(content: bare.menu()).cgImage == nil)
        #expect(ImageRenderer(content: bare.swipe()).cgImage == nil)
        #expect(TodayRow.tint(.care) == Palette.rehab && TodayRow.tint(.climbing) == Palette.text)
        #expect(swapped == [.swap(first), .remove(slot: "pull")])
        TodayView(model: m, start: { _ in }, research: { _ in }).change(.swap(first))
        await wait { await usage.events.filter { $0 == .exerciseSwapped }.count < 3 }
        #expect(await usage.events.filter { $0 == .exerciseSwapped }.count == 3)
    }

    @Test func aSwapOnlyOffersWhatThisPlaceCanRun() async throws {
        let dip = Exercise(
            id: "dip", name: "Ring dip", regions: [.pull], demand: .strength, mode: .reps,
            variants: [Variant(equipment: ["rings"], load: .bodyweight)])
        let row = Exercise(
            id: "row", name: "Inverted row", regions: [.pull], demand: .strength, mode: .reps,
            variants: [Variant(equipment: [], load: .bodyweight)])
        var program = Self.program
        program.exercises += [dip, row]
        program.phases[0].items[1].alternatives = ["dip", "row"]
        var s = setup()
        s.profile.locations[0].equipment.insert("rings")
        s.locationID = gym.id
        s.swaps = ["pull": "pull"]
        s.removed = ["hang"]
        let m = TodayModel(
            setup: s, programs: [program], store: store, logs: logs, usage: usage, now: { [monday] in monday },
            calendar: Self.calendar)
        await m.refresh()
        let swaps = try #require(m.today?.plan.rows.first { $0.name == "Pull-up" }?.swaps)
        #expect(swaps.map(\.to) == ["row"] && swaps[0].name == "Inverted row")
        let swap = swaps[0]
        await m.change(.placeMain(home.id))
        #expect(m.today?.plan.rows.first { $0.name == "Pull-up" }?.swaps.map(\.to) == ["dip", "row"])
        await m.change(.swap(swap))
        await m.change(.remove(slot: "pull"))
        #expect(m.removed.map(\.name) == ["Max hang", "Inverted row"])
    }

    @Test func changingLocationIsSticky() async {
        let m = await model(setup())
        await m.change(.placeMain(gym.id))
        #expect(m.today?.plan.location == "Gym")
        #expect(await store.stored?.locationID == gym.id)
        #expect(await usage.events.contains(.locationChanged))
    }

    @Test func aSessionDoneTodayMovesToTheNextDay() async {
        let first = await model(setup())
        let id = first.today!.sessionID
        await logs.save(SessionLog(id: UUID(), sessionID: id, date: monday))
        let m = await model(setup())
        #expect(m.today?.isToday == false && m.today?.sessionID != id && m.trainedToday)
        #expect(m.trainAnyway() == nil)
        #expect(
            m.today?.date == Self.calendar.date(byAdding: .day, value: 2, to: Self.calendar.startOfDay(for: monday)))
        _ = render(m)
    }

    @Test func doneDaysShowWhatWasLoggedWhateverThePlanSaysNow() async throws {
        let first = await model(setup())
        let id = first.today!.sessionID
        await logs.save(
            SessionLog(
                id: UUID(), sessionID: id, date: monday,
                sets: [SetLog(exerciseID: "hang", load: .bodyweight, dose: .time(.seconds(10)))], place: "Home",
                minutes: 42))
        let m = await model(setup())
        await m.change(.placeMain(gym.id))
        let day = try #require(m.week?.days[0])
        #expect(day.done && day.place == "Home" && day.minutes == 42 && day.focus == "Max hang")
        #expect(m.week?.days[2].place == "Gym")
        await m.open(.monday)?.value
        #expect(m.dayPlan?.done == true && m.dayPlan?.rows.map(\.dose) == ["1 × 10s"])
        let view = PlanView(
            week: m.week, openDay: .monday, dayPlan: m.dayPlan, open: { _ in }, close: {}, step: { _ in },
            showStage: { _ in }, opened: { _ in }, change: { _ in }, feedback: {}, edit: {})
        #expect(ImageRenderer(content: view.sheet().frame(width: 390, height: 844)).cgImage != nil)
    }

    @Test func easySetsRaiseTheNextSessionsLoad() async throws {
        var s = atGym()
        s.profile.weightKg = 70
        let first = await model(s)
        let easy = SetLog(exerciseID: "pull", load: .addedKg(0), dose: .reps(5), rpe: RPE(6), target: .reps(5))
        await logs.save(
            SessionLog(id: UUID(), sessionID: first.today!.sessionID, date: monday, sets: [easy, easy]))
        let wednesday = Self.calendar.adding(days: 2, to: monday)
        let m = await model(s, at: wednesday)
        let pull = try #require(m.today?.plan.rows.first { $0.name == "Pull-up" })
        #expect(pull.load == Format.describe(Load.addedKg(4)))
    }

    @Test func aDayOpensAsASheetWithItsExercises() async {
        let m = await model(setup())
        await m.open(.wednesday)?.value
        #expect(m.openDay == .wednesday && m.dayPlan?.rows.map(\.name) == ["Max hang"])
        #expect(await usage.events == [.planDayOpened])
        var opened: [Weekday] = []
        var closed = 0
        let view = PlanView(
            week: m.week, openDay: m.openDay, dayPlan: m.dayPlan, open: { opened.append($0) }, close: { closed += 1 },
            step: { _ in }, showStage: { _ in }, opened: { _ in }, change: { _ in }, feedback: {}, edit: {})
        #expect(ImageRenderer(content: view.frame(width: 390, height: 844)).cgImage != nil)
        #expect(ImageRenderer(content: view.sheet().frame(width: 390, height: 844)).cgImage != nil)
        #expect(view.isOpen())
        view.select(.monday)()
        view.dismiss(true)
        view.dismiss(false)
        #expect(opened == [.monday] && closed == 1)
        m.closeDay()
        #expect(m.openDay == nil && m.dayPlan == nil)
        await m.open(.tuesday)?.value
        #expect(m.openDay == .tuesday && m.dayPlan == nil)
        let empty = PlanView(
            week: m.week, openDay: .tuesday, dayPlan: nil, open: { _ in }, close: {}, step: { _ in },
            showStage: { _ in }, opened: { _ in }, change: { _ in }, feedback: {}, edit: {})
        #expect(ImageRenderer(content: empty.sheet().frame(width: 390, height: 844)).cgImage != nil)
        await m.open(.wednesday)?.value
        await m.change(.placeMain(gym.id))
        #expect(m.dayPlan?.location == "Gym" && m.dayPlan?.rows.map(\.name) == ["Max hang", "Pull-up"])
        #expect(m.dayPlan?.rows.map(\.video) == [URL(string: "https://example.com/hang"), nil])
        let ended = await model(setup(), at: monday.addingTimeInterval(30 * 86_400))
        ended.open(.monday)
        #expect(ended.dayPlan == nil && ended.step(1) == nil && ended.show(stage: 0) == nil)
    }

    @Test func aSessionOverTheLengthIsTrimmedOrKeptForThatSession() async throws {
        var short = setup()
        short.profile.minutesPerSession = 3
        let m = await model(short)
        let whole = try #require(m.today?.plan)
        #expect(whole.minutes > 3 && whole.over == whole.minutes - 3 && whole.fit == nil && whole.limit == 3)
        var changes: [TodayPlan.Change] = []
        let note = FitNote(plan: whole, change: { changes.append($0) })
        #expect(ImageRenderer(content: note.frame(width: 390)).cgImage != nil)
        note.choose(.trim)()
        #expect(changes == [.fit(whole.session!, .trim)])
        await m.change(changes[0])
        let trimmed = try #require(m.today?.plan)
        #expect(trimmed.fit == .trim && trimmed.over == whole.over && trimmed.minutes < whole.minutes)
        #expect(trimmed.rows[0].dose.hasPrefix("1 × "))
        #expect(ImageRenderer(content: FitNote(plan: trimmed, change: { _ in }).frame(width: 390)).cgImage != nil)
        await m.change(.fit(whole.session!, .keep))
        #expect(m.today?.plan.over == nil && m.today?.plan.minutes == whole.minutes)
        #expect(await store.stored?.fits[whole.session!] == .keep)
        #expect(ImageRenderer(content: FitNote(plan: m.today!.plan, change: { _ in }).frame(width: 390)).cgImage == nil)
        let events = await usage.events
        #expect(events.contains(.sessionTrimmed) && events.contains(.sessionKeptLong))
        var orphan = whole
        orphan.session = nil
        FitNote(plan: orphan, change: { changes.append($0) }).choose(.keep)()
        #expect(changes.count == 1)
    }

    @Test func feedbackSeesTheEditableSlotsAndAppliesEditsInOneSave() async {
        let m = await model(setup())
        let context = m.adviceContext(health: false)
        // Home has no pull-up bar, so Monday's plan leaves pull-ups out.
        #expect(context.slots.map(\.id) == ["hang"] && context.slots[0].name == "Max hang")
        #expect(context.place == "Home" && context.equipment == ["hangboard"] && context.minutes == 60)
        #expect(context.week.first?.hasPrefix("Mon: ") == true && context.week.first?.contains("Max") == false)
        #expect(context.places == ["Home", "Gym"] && context.dayPlaces[.monday] == "Home")
        #expect(context.block == .base)
        await m.apply([.minutes(90), .remove(slot: "pull")])
        #expect(await store.stored?.profile.minutesPerSession == 90 && m.setup.removed == ["pull"])
        #expect(await usage.events.contains(.feedbackApplied))
        var bare = setup()
        bare.profile.locations = []
        bare.goals.append(Goal(id: UUID(), text: "knee", role: .rehab, programID: Self.program.id))
        let none = await model(bare, at: monday.addingTimeInterval(400 * 86_400))
        #expect(
            none.adviceContext(health: false).place.isEmpty && none.adviceContext(health: false).slots.isEmpty
                && none.adviceContext(health: false).week.isEmpty)
    }

    /// A pain slot that runs as a traverse at the Gym (Monday) and a brisk walk at Home (Wednesday).
    func walkModel() async -> TodayModel {
        let traverse = Exercise(
            id: "traverse", name: "Easy traverse", regions: [.legs], demand: .rehab, mode: .timed,
            variants: [Variant(equipment: ["pull-up-bar"], load: .bodyweight)])
        let walk = Exercise(
            id: "walk", name: "Brisk walk", regions: [.legs], demand: .rehab, mode: .timed,
            variants: [Variant(equipment: [], load: .bodyweight)])
        let care = Program(
            id: UUID(), goal: "Knee care", exercises: [traverse, walk],
            phases: [
                ProgramPhase(
                    name: "Base", type: .base, weeks: 2, sessionsPerWeek: 2,
                    items: [
                        Prescription(
                            exerciseID: "traverse", sets: 1, dose: .time(.seconds(1_200)), load: .bodyweight,
                            rest: .zero, targetRPE: RPE(3), alternatives: ["walk"], rotates: false)
                    ])
            ], claims: [], sources: [])
        var s = atGym(goals: [Goal(id: UUID(), text: "knee", role: .maintenance, programID: care.id)])
        s.places[.wednesday] = home.id
        s.swaps = ["traverse": "traverse"]
        let m = TodayModel(
            setup: s, programs: [care], store: store, logs: logs, usage: usage, now: { [monday] in monday },
            calendar: Self.calendar)
        await m.refresh()
        return m
    }

    @Test func feedbackCallsASlotWhatEachDayShows() async {
        let m = await walkModel()
        let lines = m.preview([.remove(slot: "traverse")], picked: [0]).map { $0.lines.map(\.text) }
        #expect(lines == [["Remove Easy traverse"], ["Remove Brisk walk"]])
        let slot = m.adviceContext(health: true).slots[0]
        #expect(slot.shown.mapValues(\.name) == [.monday: "Easy traverse", .wednesday: "Brisk walk"])
        #expect(m.adviceContext(health: false).slots.isEmpty)
        let flow = FeedbackFlow(
            health: true, context: m.adviceContext(health:), apply: m.apply, preview: m.preview, usage: usage,
            claude: FeedbackTests.Advisor(
                isAvailable: true, reply: PlanAdvice(edits: [.remove(slot: "traverse")], rejected: 0, unsupported: [])))
        flow.text = "Remove brisk walk from all days"
        flow.includeHealth = true
        await flow.ask()
        #expect(flow.changes.map(\.title) == ["Wednesday"])
        #expect(flow.changes.flatMap(\.lines).map(\.text) == ["Remove Brisk walk"])
        await flow.approve()
        #expect(m.dayPlan(for: .monday)?.rows.map(\.name) == ["Easy traverse"])
        #expect(m.setup.removed.isEmpty && m.dayPlan(for: .wednesday)?.rows.isEmpty == true)
        #expect(m.dayRemoved.map(\.name) == ["Brisk walk"])
        // It follows the exercise, not the weekday: swapping the days' places keeps the traverse at the Gym.
        await m.change(.placeEvery(.wednesday, gym.id))
        await m.change(.placeEvery(.monday, home.id))
        #expect(
            m.dayPlan(for: .wednesday)?.rows.map(\.name) == ["Easy traverse"]
                && m.dayPlan(for: .monday)?.rows.isEmpty == true)
        await m.change(.restoreDay(m.setup.dayEdits[0]))
        #expect(m.dayPlan(for: .monday)?.rows.map(\.name) == ["Brisk walk"])
    }

    @Test func feedbackPreviewShowsEachChangeUnderTheDayItTouches() async throws {
        let crag = Location(id: UUID(), name: "Crag", equipment: ["rope", "hangboard"])
        var s = setup()
        s.profile.locations.append(crag)
        s.places[.monday] = crag.id
        s.places[.wednesday] = gym.id
        let m = await model(s)
        let lines = m.adviceContext(health: false).sessions
        #expect(lines.first == "1 Mon crag: fixed warm-up, not editable")
        #expect(lines.dropFirst().allSatisfy { $0.contains(" strength: hang") })
        let edits: [PlanEdit] = [
            .place(.monday, "Home"), .removeOn(slot: "hang", [.wednesday]), .remove(slot: "ghost"),
        ]
        let all = m.preview(edits, picked: [0, 1, 2])
        #expect(all.map(\.title) == ["Monday · crag warm-up", "Wednesday", "Rest of the plan"])
        #expect(all[1].lines.map(\.text) == ["Remove Max hang"] && all[1].after! < all[1].before!)
        #expect(all[0].lines.map(\.edit) == [0] && all[2].before == nil)
        #expect(m.preview(edits, picked: [])[1].after == all[1].before)
        #expect(
            m.preview([edits[0], .days([.monday, .wednesday, .friday])], picked: []).map(\.title).last == "Friday")
        #expect(m.setup.dayEdits.isEmpty && m.dayPlan(for: .monday) != nil)
        await m.apply([edits[1], .swapOn(slot: "pull", to: "pull", [.wednesday])])
        #expect(m.dayRemoved.map(\.name) == ["Max hang · Wed", "Pull-up → Pull-up · Wed"])
        await m.change(.restoreDay(m.setup.dayEdits[0]))
        let events = await usage.events
        #expect(m.setup.dayEdits.count == 1 && events.contains(.exerciseRestored))
        var changes: [TodayPlan.Change] = []
        let view = PlanView(
            week: m.week, open: { _ in }, close: {}, step: { _ in }, showStage: { _ in }, opened: { _ in },
            change: { changes.append($0) }, dayRemoved: m.dayRemoved, feedback: {}, edit: {})
        #expect(ImageRenderer(content: view.frame(width: 390, height: 1600)).cgImage != nil)
        view.restore(m.setup.dayEdits[0])()
        #expect(changes == [.restoreDay(m.setup.dayEdits[0])])
        var empty = m.setup
        empty.profile.days = []
        let none = await model(empty)
        #expect(none.preview([.minutes(90)], picked: [0]).map(\.title) == ["Rest of the plan"])
        #expect(none.adviceContext(health: false).sessions.isEmpty)
    }

    @Test func eachDayIsBuiltForItsOwnPlace() async throws {
        var s = setup()
        s.places[.wednesday] = gym.id
        let m = await model(s)
        #expect(m.today?.plan.location == "Home" && m.today?.plan.place == home.id)
        await m.open(.wednesday)?.value
        let wednesday = try #require(m.dayPlan)
        #expect(wednesday.location == "Gym" && wednesday.rows.map(\.name) == ["Max hang", "Pull-up"])
        await m.change(.lacks("pull-up-bar", at: gym.id))
        #expect(m.setup.profile.locations[1].equipment == ["hangboard"] && m.dayPlan?.rows.count == 1)
        #expect(m.setup.profile.locations[0].equipment == ["hangboard"])
        var changes: [TodayPlan.Change] = []
        let row = TodayRow(
            row: .init(name: "Pull-up", dose: "", load: "", inRest: false), opened: { _ in },
            change: { changes.append($0) },
            place: gym.id)
        row.lack("pull-up-bar")()
        #expect(changes == [.lacks("pull-up-bar", at: gym.id)])
        let crag = Location(id: UUID(), name: "Crag", equipment: ["rope", "band", "portable-hangboard"])
        var outside = setup()
        outside.profile.locations.append(crag)
        outside.places[.monday] = crag.id
        let c = await model(outside)
        let today = try #require(c.today)
        #expect(
            today.plan.outside && today.plan.over == nil
                && today.plan.rows.map(\.name) == [
                    "Arm circles", "Leg swings", "Band pull-apart", "Band external rotation", "Warm-up hangs",
                ])
        #expect(today.plan.rows.last?.dose.hasPrefix("3 × ") == true && c.week?.days[0].outside == true)
        #expect(c.week?.days[0].place == "Crag" && c.week?.days[2].place == "Home")
        #expect(today.plan.parts.last?.rows.first?.name == "Mileage" && c.week?.days[0].focus == "Mileage")
        #expect(today.plan.parts.last?.rows.first?.detail.contains("routes") == true)
        _ = render(c)
        outside.goals = [Goal(id: UUID(), text: "Boulder harder", role: .primary, programID: Self.program.id)]
        let boulder = await model(outside)
        #expect(boulder.today?.plan.parts.last?.rows.first?.detail.contains("problems") == true)
        var program = Self.program
        program.phases[0].type = .strength
        var hard = outside
        hard.goals = [Goal(id: UUID(), text: "Send", role: .primary, programID: program.id)]
        let limit = TodayModel(
            setup: hard, programs: [program], store: store, logs: logs, usage: usage, now: { [monday] in monday },
            calendar: Self.calendar)
        let session = try #require(limit.plan.weeks.first?.sessions.first)
        #expect(limit.cragFocus(for: session).title == "Crux work")
        hard.goals = [Goal(id: UUID(), text: "knee", role: .rehab, programID: program.id)]
        let rehab = TodayModel(
            setup: hard, programs: [program], store: store, logs: logs, usage: usage, now: { [monday] in monday },
            calendar: Self.calendar)
        let first = try #require(rehab.plan.weeks.first?.sessions.first)
        #expect(rehab.cragFocus(for: first).title == "Mileage")
        #expect(rehab.cragFocus(for: Session(id: UUID(), day: .monday, items: [])).title == "Mileage")
    }

    @Test func stepsWeeksAndJumpsToBlocks() async {
        let m = await model(setup())
        let total = m.week!.total
        #expect(m.step(-1) == nil && m.week?.index == 0)
        await m.step(1)?.value
        #expect(m.week?.index == 1)
        await m.show(stage: m.week!.stages.count - 1)?.value
        #expect(m.week?.index == m.week!.stages.last!.first)
        await m.refresh()
        #expect(m.week?.index == m.week!.stages.last!.first)
        while m.week!.index + 1 < total { m.step(1) }
        #expect(m.step(1) == nil)
        let events = await usage.events
        #expect(events.contains(.planWeekStepped) && events.contains(.planBlockOpened))
        var steps: [Int] = []
        var stages: [Int] = []
        let view = PlanView(
            week: m.week, open: { _ in }, close: {}, step: { steps.append($0) }, showStage: { stages.append($0) },
            opened: { _ in }, change: { _ in }, feedback: {}, edit: {})
        #expect(ImageRenderer(content: view.frame(width: 390, height: 1200)).cgImage != nil)
        view.back()
        view.on()
        view.select(stage: 0)()
        #expect(steps == [-1, 1] && stages == [0] && !view.isOpen())
    }

    @Test func aDayWithNothingPlannedIsARestDayThatCanStillTrain() async {
        let tuesday = monday.addingTimeInterval(86_400)
        let m = await model(setup(), at: tuesday)
        #expect(m.today?.isToday == false && !m.trainedToday)
        #expect(TodayView.next(m.today!).hasPrefix("Next: Wednesday · Finger strength, "))
        var started: [Session.ID] = []
        let view = render(m) { started.append($0.sessionID) }
        view.anyway(m.today!)()
        #expect(started == [m.today!.sessionID])
        await m.trainAnyway()?.value
        #expect(await usage.events.filter { $0 == .trainedOnRestDay }.count == 2)
        var bare = setup()
        bare.profile.locations = []
        _ = render(await model(bare, at: tuesday))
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
        let running = TodayView(model: m, start: { _ in }, research: { _ in }, researchStatus: { _ in "Researching" })
        #expect(running.researchStatus(typed) == "Researching")
        #expect(ImageRenderer(content: running.frame(width: 390, height: 844)).cgImage != nil)
    }

    @Test func aLoggedExerciseKeepsItsNameOncePlanDropsIt() async throws {
        var s = setup()
        s.goals = []
        let m = await model(s)
        let session = Session(id: UUID(), day: .monday, items: [])
        await logs.save(
            SessionLog(
                id: UUID(), sessionID: session.id, date: monday,
                sets: [SetLog(exerciseID: "hang", load: .bodyweight, dose: .time(.seconds(10)))]))
        await m.refresh()
        #expect(m.library["hang"] == nil)
        #expect(m.shown(session)?.rows.map(\.name) == ["Max hang"])
    }

    @Test func aHeldBackExerciseKeepsItsAreaWhenNoRehabExplainsIt() async {
        var s = setup()
        #expect(await model(s).reported(.injury(.fingers)) == .injury(.fingers))
        s.conditions = [Condition(id: UUID(), region: .elbows, side: .both, pain: Pain(3))]
        let m = await model(s)
        #expect(m.reported(.injury(.fingers)) == .injury(.fingers) && m.reported(.injury(.elbows)) == .injury(.elbows))
        #expect(m.reported(.time) == .time)
    }

    @Test func aHeldBackExerciseNamesTheInjuryWhoseRehabCoversIt() async {
        let curl = Exercise(
            id: "curl", name: "Curl", regions: [.elbows, .fingers], demand: .rehab, mode: .reps, variants: [])
        let elbow = Program(id: UUID(), goal: "elbow", exercises: [curl], phases: [], claims: [], sources: [])
        var s = setup()
        let goal = Goal(id: UUID(), text: "elbow", role: .rehab, programID: elbow.id)
        s.goals.append(goal)
        s.conditions = [
            Condition(id: UUID(), region: .legs, side: .both, pain: Pain(3)),
            Condition(id: UUID(), region: .elbows, side: .both, pain: Pain(3), goalID: goal.id),
        ]
        let m = TodayModel(
            setup: s, programs: [Self.program, elbow], store: store, logs: logs, usage: usage,
            now: { [monday] in monday }, calendar: Self.calendar)
        #expect(m.reported(.injury(.fingers)) == .injury(.elbows))
        #expect(m.reported(.injury(.shoulders)) == .injury(.shoulders))
        s.conditions = [Condition(id: UUID(), region: nil, side: .both, pain: Pain(3), goalID: goal.id)]
        let typed = TodayModel(
            setup: s, programs: [Self.program, elbow], store: store, logs: logs, usage: usage,
            now: { [monday] in monday }, calendar: Self.calendar)
        #expect(typed.reported(.injury(.fingers)) == .injury(.fingers))
    }

    @Test func anotherGoalsClimbingDoesntRenameTheLeadProgramsDay() async {
        let boulder = Exercise(
            id: "boulder", name: "Limit bouldering", regions: [.fingers], demand: .strength, mode: .timed,
            variants: [Variant(equipment: ["bouldering-wall"], load: .bodyweight)])
        let side = Program(id: UUID(), goal: "side", exercises: [boulder], phases: [], claims: [], sources: [])
        var s = setup()
        s.goals.append(Goal(id: UUID(), text: "side", role: .secondary, programID: side.id))
        let m = TodayModel(
            setup: s, programs: [Self.program, side], store: store, logs: logs, usage: usage,
            now: { [monday] in monday }, calendar: Self.calendar)
        #expect(m.heading(Self.program.phases[0].items) == "Finger strength")
    }

    @Test func aClimbingProgramsDayWithoutClimbingIsNamedForItsWork() async {
        var program = Self.program
        let boulder = Exercise(
            id: "boulder", name: "Limit bouldering", regions: [.fingers], demand: .strength, mode: .timed,
            variants: [Variant(equipment: ["bouldering-wall"], load: .bodyweight)])
        program.exercises.append(boulder)
        let m = TodayModel(
            setup: setup(), programs: [program], store: store, logs: logs, usage: usage, now: { [monday] in monday },
            calendar: Self.calendar)
        let climb = Prescription(
            exerciseID: "boulder", sets: 1, dose: .time(.seconds(600)), load: .bodyweight, rest: .seconds(0),
            targetRPE: RPE(8))
        #expect(m.heading(program.phases[0].items) == "Strength & mobility")
        #expect(m.heading([climb]) == "Finger strength")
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
        let plan = m.today!.plan
        var changes: [TodayPlan.Change] = []
        let menu = PlaceMenu(plan: plan, day: .monday, places: [home, gym], change: { changes.append($0) })
        #expect(ImageRenderer(content: menu).cgImage != nil)
        #expect(ImageRenderer(content: VStack(content: menu.items)).cgImage != nil)
        menu.once(gym.id)()
        menu.every(gym.id)()
        menu.every(nil)()
        menu.main(gym.id)()
        var orphan = plan
        orphan.session = nil
        PlaceMenu(plan: orphan, day: .monday, places: [], change: { changes.append($0) }).once(gym.id)()
        #expect(
            changes == [
                .placeOnce(plan.session!, gym.id), .placeEvery(.monday, gym.id), .placeEvery(.monday, nil),
                .placeMain(gym.id),
            ])
        view.change(.placeEvery(.monday, gym.id))
        await wait { await usage.events.isEmpty }
        #expect(await usage.events == [.locationChanged])
        await wait { m.today?.plan.location != "Gym" }
        await m.change(.placeOnce(plan.session!, home.id))
        #expect(m.today?.plan.location == "Home" && m.today?.day == .monday)
        #expect(Weekday.sunday.name == "Sunday")
        let row = TodayRow(
            row: .init(name: "Hips", dose: "1 × 8", load: "", inRest: true), opened: { _ in }, change: { _ in })
        #expect(ImageRenderer(content: row.frame(width: 390)).cgImage != nil)
        #expect(!row.tappable)
        var plays: [UsageEvent] = []
        let video = URL(string: "https://example.com/hips")!
        let demo = TodayRow(
            row: .init(name: "Hips", dose: "1 × 8", load: "", inRest: false, video: video, cues: ["Hips only"]),
            opened: { plays.append($0) }, change: { _ in })
        #expect(demo.tappable)
        #expect(ImageRenderer(content: demo.frame(width: 390)).cgImage != nil)
        #expect(ImageRenderer(content: demo.menu()).cgImage != nil)
        demo.play()
        demo.show()
        let sheet = demo.sheet()
        #expect(sheet.howTo == HowTo(name: "Hips", cues: ["Hips only"], video: video))
        #expect(ImageRenderer(content: sheet.frame(width: 390, height: 600)).cgImage != nil)
        sheet.play()
        #expect(plays == [.videoOpened, .cuesOpened, .videoOpened] && demo.player().url == video)
        #expect(sheet.player().url == video)
        let bare = ExerciseSheet(howTo: HowTo(name: "Hips"), opened: { _ in })
        #expect(HowTo(name: "Hips").isEmpty && !HowTo(name: "Hips", cues: ["x"]).isEmpty && bare.howTo.id == "Hips")
        #expect(ImageRenderer(content: bare.frame(width: 390, height: 600)).cgImage != nil)
        demo.player().load()
        #expect(VideoSheet.allows(video) && VideoSheet.allows(URL(string: "about:blank")))
        #expect(!VideoSheet.allows(URL(string: "http://example.com")) && !VideoSheet.allows(nil))
        #expect(!VideoSheet.allows(URL(string: "itms-apps://x")) && !VideoSheet.allows(URL(string: "youtube://x")))
        #expect(ImageRenderer(content: demo.player().frame(width: 390, height: 600)).cgImage != nil)
        m.opened(.videoOpened)
        await wait { await usage.events.count < 2 }
        #expect(await usage.events.last == .videoOpened)
    }

    @Test func viewRendersFutureAndEmptyDays() async {
        let done = await model(setup())
        await logs.save(SessionLog(id: UUID(), sessionID: done.today!.sessionID, date: monday))
        _ = render(await model(setup()))
        _ = render(await model(setup(goals: [Goal(id: UUID(), text: "surf", role: .primary)])))
        _ = render(await model(setup(), at: monday.addingTimeInterval(30 * 86_400)))
        #expect(TodayView.empty([]) == "Your plan has no more sessions.")
        #expect(
            TodayView.empty([Goal(id: UUID(), text: "surf", role: .primary)])
                == "Research your goal to add it to the plan.")
    }

    @Test func painOnAQuietChronicAreaAsksAboutAFlareUp() async throws {
        let care = Goal(id: UUID(), text: "Finger care", role: .maintenance, programID: Self.program.id)
        var s = setup(goals: [care])
        let knee = Condition(id: UUID(), region: .fingers, side: .both, pain: Pain(0), goalID: care.id, chronic: true)
        s.conditions = [knee]
        let m = await model(s)
        #expect(m.flareUps.isEmpty && m.flaring.isEmpty && m.area(of: knee) == "Finger")
        await logs.save(
            SessionLog(
                id: UUID(), sessionID: UUID(), date: monday,
                sets: [SetLog(exerciseID: "hang", load: .edge(mm: 20, kg: 0), dose: .reps(1), pain: Pain(3))]))
        await m.refresh()
        #expect(m.flareUps.map(\.id) == [knee.id])
        let view = render(m)
        view.answer(knee, flaring: true)()
        await m.answer(knee.id, flaring: true)
        #expect(m.flareUps.isEmpty && m.flaring.map(\.id) == [knee.id] && m.setup.limited)
        #expect(await store.stored?.conditions.first?.flaring == true)
        _ = render(m)
        await m.answer(knee.id, flaring: false)
        #expect(m.flaring.isEmpty && !m.setup.limited)
        let events = await usage.events
        #expect(events.contains(.flareUp) && events.contains(.notFlaring))
        let back = Condition(id: UUID(), region: .core, side: .both, pain: Pain(0))
        #expect(m.area(of: back) == "Back")
        let other = Condition(id: UUID(), region: .pull, side: .both, pain: Pain(0))
        #expect(m.area(of: other) == "Pull")
        let typed = Condition(id: UUID(), region: nil, side: .both, pain: Pain(0), goalID: care.id)
        let lost = Condition(id: UUID(), region: nil, side: .both, pain: Pain(0))
        #expect(m.area(of: typed) == "Finger care" && m.area(of: lost) == "Injury")
    }

    @Test func anActiveConditionLimitsThePlan() {
        var pull = Self.pull
        pull.contraindications = [.pull]
        var program = Self.program
        program.exercises = [Self.hang, pull]
        var s = setup()
        s.locationID = gym.id
        let names = { (s: Setup) in
            PlanBuilder.build(s, [program], now: s.start, calendar: Self.calendar).plan.weeks[0].sessions[0].items.map(
                \.exerciseID)
        }
        #expect(names(s) == ["hang", "pull"])
        s.conditions = [Condition(id: UUID(), region: .pull, side: .both, pain: Pain(4))]
        #expect(names(s) == ["hang"])
        s.conditions[0].chronic = true
        #expect(names(s) == ["hang", "pull"])
    }

    @Test func painLoggedOnAnAreaWithNoConditionAsksToCheckIt() async {
        let m = await model(setup())
        await logs.save(
            SessionLog(
                id: UUID(), sessionID: UUID(), date: monday.addingTimeInterval(-60),
                sets: [
                    SetLog(exerciseID: "hang", load: .edge(mm: 20, kg: 0), dose: .reps(1), pain: Pain(5)),
                    SetLog(exerciseID: "pull", load: .addedKg(0), dose: .reps(5), pain: Pain(6)),
                ]))
        await m.refresh()
        #expect(m.newPains == [.fingers, .pull] && TodayModel.area(.fingers) == "Finger")
        var opened: [Region] = []
        let view = TodayView(model: m, start: { _ in }, research: { _ in }, triage: { opened.append($0) })
        #expect(ImageRenderer(content: view.frame(width: 390, height: 844)).cgImage != nil)
        view.check(.fingers, dismissed: false)()
        await wait { opened.isEmpty }
        #expect(opened == [.fingers] && m.newPains == [.pull] && m.setup.painChecked[.fingers] == monday)
        await m.check(pain: .pull, dismissed: true)
        #expect(m.newPains.isEmpty && opened == [.fingers])
        await m.refresh()
        let checked = await store.stored?.painChecked.count
        #expect(m.newPains.isEmpty && checked == 2)
        let events = await usage.events
        #expect(events.contains(.painChecked) && events.contains(.painDismissed))
    }

    @Test func twoTooMuchAnswersOfferASetLessUntilAnswered() async {
        let care = Goal(id: UUID(), text: "Finger rehab", role: .rehab, programID: Self.program.id)
        let m = await model(setup())
        for k in 1...2 {
            await logs.save(
                SessionLog(
                    id: UUID(), sessionID: UUID(), date: monday.addingTimeInterval(Double(-k) * 60), volume: .tooMuch))
        }
        await m.refresh()
        #expect(m.volume == .sets(-1))
        let view = render(m)
        view.volume(apply: true)()
        await wait { m.volume != nil || m.setup.sets == 0 }
        #expect(m.setup.sets == -1 && m.setup.volumeAsked == monday)
        #expect(m.plan.weeks[0].sessions[0].items.allSatisfy { $0.sets == 1 })
        await m.refresh()
        #expect(m.volume == nil)
        await m.answerVolume(apply: false)
        #expect(m.setup.sets == -1)
        let events = await usage.events
        #expect(events.contains(.volumeApplied) && events.contains(.volumeDismissed))
        var rehab = setup(goals: [care])
        rehab.sets = -1
        #expect(
            PlanBuilder.build(rehab, [Self.program], now: rehab.start, calendar: Self.calendar).plan.weeks[0].sessions[
                0
            ].items.allSatisfy { $0.sets == 2 })
        #expect(FeedbackFlow.sets(-2) == "2 sets fewer on each exercise" && FeedbackFlow.sets(0).hasPrefix("Back"))
        #expect(FeedbackFlow.sets(1) == "1 set more on each exercise")
    }

    @Test func periodTapLogsOnceAndCanBeMarkedHeavyOrUndone() async {
        let off = await model(setup())
        await off.periodStarted()
        #expect(!off.tracksCycle && off.period == nil && off.cycleFlags.isEmpty)
        await off.period(heavy: true)
        await off.undoPeriod()
        var tracked = setup()
        tracked.profile.cycle = Cycle(hormonal: false)
        let m = await model(tracked)
        _ = render(m)
        #expect(m.tracksCycle && m.period == nil)
        let view = render(m)
        view.periodStarted()
        await wait { m.period == nil }
        #expect(m.period == Cycle.Period(start: monday))
        await m.periodStarted()
        #expect(m.setup.profile.cycle?.periods.count == 1)
        _ = render(m)
        view.flipHeavy()
        await wait { m.period?.heavy != true }
        #expect(m.cycleFlags == [.heavy])
        _ = render(m)
        view.answerFlags()
        await wait { !m.cycleFlags.isEmpty }
        #expect(m.setup.profile.cycle?.answered == monday)
        view.undoPeriod()
        await wait { m.period != nil }
        #expect(m.setup.profile.cycle?.periods.isEmpty == true)
        await wait { await store.stored?.profile.cycle?.periods.count != 0 }
        let events = await usage.events
        #expect(
            [.periodLogged, .periodHeavy, .periodUndone, .cycleFlagAnswered].allSatisfy(events.contains))
        #expect(TodayView.text([.missed]).hasPrefix("No period logged for 3 months"))
    }

    @Test func aDuePeriodAsksOnARestDayAndCanBeMoved() async throws {
        func ago(_ n: Int) -> Date { Self.calendar.date(byAdding: .day, value: -n, to: monday)! }
        var tracked = setup()
        tracked.profile.days = [.tuesday]
        tracked.profile.cycle = Cycle(hormonal: false, periods: [.init(start: ago(28))])
        let m = await model(tracked)
        #expect(m.today?.isToday == false && m.periodDue && m.period == nil)
        let view = render(m)
        view.periodNotYet()
        await wait { m.periodDue }
        #expect(m.setup.profile.cycle?.waited == monday)
        let dates = try #require(m.periodDates)
        #expect(dates.last == ago(28) && dates.next == Self.calendar.startOfDay(for: monday))
        #expect(TodayView.text(dates).contains("next around") && !TodayView.text((monday, nil)).contains("next"))
        _ = render(m)
        view.periodStarted()
        await wait { m.period == nil }
        // Further back than a fresh period shows: still on screen today, to correct or undo.
        #expect(m.periodRange.contains(ago(12)))
        view.move(to: ago(12))
        await wait { m.period?.start != ago(12) }
        #expect(m.setup.profile.cycle?.periods.map(\.start) == [ago(28), ago(12)])
        _ = render(m)
        view.undoPeriod()
        await wait { m.period != nil }
        #expect(m.setup.profile.cycle?.periods.count == 1)
        let events = await usage.events
        #expect([.periodMoved, .periodNotYet].allSatisfy(events.contains))
        let off = await model(setup())
        await off.movePeriod(to: monday)
        #expect(off.periodDates == nil && off.periodRange == monday...monday)
    }

    @Test func herWeakStretchIsOfferedThenEasedOrGivenTheDeload() async throws {
        func day(_ n: Int) -> Date { Self.calendar.date(byAdding: .day, value: n - 134, to: monday)! }
        var tracked = setup()
        tracked.peak = monday.addingTimeInterval(10 * 7 * 86_400)
        tracked.profile.cycle = Cycle(hormonal: false, periods: [0, 28, 57, 84, 112].map { .init(start: day($0)) })
        for (start, next) in [(0, 28), (28, 57), (57, 84), (84, 112)] {
            await logs.save(SessionLog(id: UUID(), sessionID: UUID(), date: day(start + 4), readiness: .strong))
            await logs.save(SessionLog(id: UUID(), sessionID: UUID(), date: day(start + 15), readiness: .normal))
            await logs.save(SessionLog(id: UUID(), sessionID: UUID(), date: day(next - 3), readiness: .weak))
        }
        let m = await model(tracked)
        let plain = try #require(m.today)
        let deloads = { m.plan.blocks.flatMap { b in b.weeks.map { _ in b.deload } } }
        let grid = deloads()
        #expect(m.weakStretch == .before(0) && m.strongStretch == .after(0) && m.cycleSuggested)
        #expect(!plain.eased && plain.readiness == nil)
        let view = render(m)
        view.choose(.ease)()
        await wait { m.today?.eased != true }
        let eased = try #require(m.today)
        #expect(eased.readiness == .weak && eased.steps.count < plain.steps.count && !m.cycleSuggested)
        #expect(m.setup.profile.cycle?.weak == .before(0))
        _ = render(m)
        await m.ready(.normal)
        #expect(m.today?.eased == false && m.today?.readiness == .normal)
        view.stopCycleChoice()
        await wait { m.setup.profile.cycle?.choice != nil }
        #expect(!m.cycleSuggested)
        tracked.profile.cycle?.asked = .distantPast
        let d = await model(tracked)
        await d.choose(.deload)
        #expect(deloads() == grid && grid[3] && !grid[4])
        let moved = d.plan.blocks.flatMap { b in b.weeks.map { _ in b.deload } }
        #expect(!moved[3] && moved[4])
        #expect(TodayView.text(.deload, .before(0)) == "Deloads move to the week before your period.")
        #expect(TodayView.text(.ease, .after(0)) == "Lighter in days 1–7 of your cycle.")
        await d.choose(nil)
        #expect(d.setup.profile.cycle?.choice == nil)
        // The pattern fades: the kept stretch follows.
        tracked.profile.cycle?.choice = .ease
        tracked.profile.cycle?.weak = .after(5)
        let stale = await model(tracked)
        #expect(stale.setup.profile.cycle?.weak == .before(0))
        let events = await usage.events
        #expect(
            [.cycleEaseApplied, .cycleEaseStopped, .cycleEaseDismissed, .cycleDeloadChosen].allSatisfy(
                events.contains))
    }

    @Test func feelingWeakLightensTodaysSession() async throws {
        let m = await model(setup())
        let before = try #require(m.today)
        #expect(before.readiness == nil)
        let view = render(m)
        view.ready(.weak)
        await wait { m.today?.readiness == nil }
        let weak = try #require(m.today)
        #expect(weak.readiness == .weak && weak.steps.count < before.steps.count)
        await wait { await store.stored?.readiness[weak.sessionID] == nil }
        #expect(await store.stored?.readiness[weak.sessionID] == .weak)
        await m.ready(.strong)
        #expect(m.today?.steps.count == before.steps.count && m.today?.readiness == .strong)
        await m.ready(.normal)
        _ = render(m)
        #expect(Readiness.allCases.map(TodayView.label) == ["Weak", "Normal", "Strong"])
        let events = await usage.events
        #expect(
            events.contains(.readinessWeak) && events.contains(.readinessStrong) && events.contains(.readinessNormal))
        let rest = await model(setup(), at: monday.addingTimeInterval(86_400))
        await rest.ready(.weak)
        #expect(rest.setup.readiness.isEmpty == (rest.today == nil))
    }

    @Test func rehabAsksHowItFeelsThenSuggestsTheNextPhase() async throws {
        let rehab = Goal(id: UUID(), text: "Finger rehab", role: .rehab, programID: Self.program.id)
        var s = setup(goals: [rehab])
        let finger = Condition(
            id: UUID(), region: .fingers, side: .left, pain: Pain(3), phase: .protected, goalID: rehab.id,
            since: monday.addingTimeInterval(-30 * 86_400))
        s.conditions = [finger]
        let m = await model(s)
        #expect(m.followUps.isEmpty && m.rehab.isEmpty)
        for day in [3.0, 2.0, 1.0] {
            await logs.save(
                SessionLog(
                    id: UUID(), sessionID: UUID(), date: monday.addingTimeInterval(-day * 86_400),
                    sets: [SetLog(exerciseID: "hang", load: .edge(mm: 20, kg: 0), dose: .reps(1), pain: Pain(1))]))
        }
        await m.refresh()
        #expect(m.followUps.map(\.id) == [finger.id] && m.rehab.map(\.advice) == [.advance])
        let view = render(m)
        view.followUp(finger, .better)()
        await wait { !m.followUps.isEmpty }
        #expect(m.setup.conditions[0].followUps?.map(\.trend) == [.better])
        let suggestion = try #require(m.rehab.first)
        view.rehab(suggestion, apply: true)()
        await wait { !m.rehab.isEmpty }
        await wait { m.setup.conditions[0].phase == .protected }
        #expect(m.setup.conditions[0].phase == .loading)
        await m.answer(RehabSuggestion(condition: m.setup.conditions[0], advice: .stepBack), apply: true)
        #expect(m.setup.conditions[0].phase == .protected)
        await m.answer(RehabSuggestion(condition: m.setup.conditions[0], advice: .clinician), apply: true)
        await m.answer(RehabSuggestion(condition: m.setup.conditions[0], advice: .advance), apply: false)
        #expect(m.setup.conditions[0].phase == .protected)
        let events = await usage.events
        #expect(
            [.rehabFollowUp, .rehabAdvanced, .rehabSteppedBack, .rehabDismissed].allSatisfy { events.contains($0) })
        #expect(Trend.allCases.map(TodayView.label) == ["Better", "Same", "Worse"])
        for advice in [RehabAdvice.advance, .stepBack, .clinician] {
            #expect(TodayView.text(advice, area: m.area(of: finger)).hasPrefix("Finger"))
        }
    }

    @Test func healedEndsTheLimitsAndKeepsTheLastPhaseAsCare() async {
        let rehab = Goal(id: UUID(), text: "Finger rehab", role: .rehab, programID: Self.program.id)
        var s = setup(goals: [rehab])
        s.conditions = [
            Condition(
                id: UUID(), region: .fingers, side: .left, pain: Pain(1), phase: .returning, goalID: rehab.id,
                since: monday)
        ]
        let m = await model(s)
        await m.answer(RehabSuggestion(condition: m.setup.conditions[0], advice: .advance), apply: true)
        #expect(m.setup.conditions[0].phase == .healed && m.setup.goals[0].role == .maintenance)
        #expect(m.setup.injuredRegions(in: [Self.program]).isEmpty)
    }

    @Test func sayingItsHealedAsksOnceThenEndsTheLimits() async {
        let rehab = Goal(id: UUID(), text: "Rib strain", role: .rehab, programID: Self.program.id)
        var s = setup(goals: [rehab])
        let rib = Condition(
            id: UUID(), region: nil, side: .both, pain: Pain(1), goalID: rehab.id,
            since: monday.addingTimeInterval(-9 * 86_400))
        s.conditions = [rib]
        await logs.save(
            SessionLog(
                id: UUID(), sessionID: UUID(), date: monday.addingTimeInterval(-86_400),
                sets: [SetLog(exerciseID: "hang", load: .bodyweight, dose: .reps(1), pain: Pain(1))]))
        let m = await model(s)
        await m.refresh()
        #expect(m.followUps == [rib])
        let view = render(m)
        view.askHealed(rib)()
        await wait { m.healing == nil }
        #expect(m.healing == rib.id)
        #expect(ImageRenderer(content: VStack { render(m).questionRows }.frame(width: 390)).cgImage != nil)
        view.healed(rib, sure: false)()
        await wait { m.healing != nil }
        #expect(m.healing == nil && m.setup.limited && m.followUps == [rib])
        await m.healed(rib.id, sure: true)
        #expect(!m.setup.limited && m.followUps.isEmpty && m.setup.goals[0].role == .maintenance)
        let events = await usage.events
        #expect([.healAsked, .healCancelled, .healConfirmed].allSatisfy { events.contains($0) })
    }

    @Test func aRebuildKeepsPastDeloadsWhereTheyWere() async {
        let m = await model(atGym(), at: monday.addingTimeInterval(8 * 86_400))
        await m.ready(.weak)
        await m.change(.remove(slot: "pull"))
        #expect(m.setup.lived == [false, false])
    }

    @Test func swapsLeaveOutWhatAnInjuryRulesOut() async {
        var campus = Self.pull
        campus.id = "campus"
        campus.name = "Campus"
        campus.contraindications = [.fingers]
        var program = Self.program
        program.exercises.append(campus)
        program.phases[0].items[1].alternatives = ["campus"]
        program.phases[0].items[1].rotates = false
        var s = atGym()
        s.swaps = ["pull": "pull"]
        let names = { (setup: Setup) async -> [String] in
            let m = TodayModel(
                setup: setup, programs: [program], store: store, logs: logs, usage: usage,
                now: { [monday] in monday }, calendar: Self.calendar)
            await m.refresh()
            return m.today?.plan.rows.flatMap(\.swaps).map(\.name) ?? []
        }
        #expect(await names(s) == ["Campus"])
        s.conditions = [Condition(id: UUID(), region: .fingers, side: .both, pain: Pain(4))]
        #expect(await names(s) == [])
        program.phases[0].type = .rehab
        let m = TodayModel(
            setup: s, programs: [program], store: store, logs: logs, usage: usage, now: { [monday] in monday },
            calendar: Self.calendar)
        await m.refresh()
        #expect(m.adviceContext(health: false).block == nil && m.adviceContext(health: true).block == .rehab)
        s.conditions = []
        s.profile.experience = .new
        campus.regions = [.pull]
        campus.contraindications = []
        program.exercises[2] = campus
        program.phases[0].items[0].alternatives = ["wrist"]
        program.exercises.append(
            Exercise(id: "wrist", name: "Wrist holds", regions: [.elbows], demand: .strength, mode: .timed))
        s.swaps = ["hang": "hang"]
        let plan = PlanBuilder.build(s, [program], now: s.start, calendar: Self.calendar).plan
        #expect(plan.weeks[0].sessions[0].items.first { $0.slot == "hang" }?.exerciseID == "wrist")
    }

    @Test func clinicianAdviceRendersWithJustOK() async {
        let rehab = Goal(id: UUID(), text: "Finger rehab", role: .rehab, programID: Self.program.id)
        var s = setup(goals: [rehab])
        s.conditions = [
            Condition(
                id: UUID(), region: .fingers, side: .left, pain: Pain(3), phase: .acute, goalID: rehab.id,
                since: monday.addingTimeInterval(-30 * 86_400))
        ]
        await logs.save(
            SessionLog(
                id: UUID(), sessionID: UUID(), date: monday.addingTimeInterval(-86_400),
                sets: [SetLog(exerciseID: "hang", load: .edge(mm: 20, kg: 0), dose: .reps(1), pain: Pain(8))]))
        let m = await model(s)
        #expect(m.rehab.map(\.advice) == [.clinician])
        _ = render(m)
    }

    @Test func newClimbersAndTeensWaitForHangboardWork() async {
        var s = setup()
        s.locationID = gym.id
        #expect(
            PlanBuilder.build(s, [Self.program], now: s.start, calendar: Self.calendar).plan.weeks[0].sessions[0].items
                .map(
                    \.exerciseID) == ["hang", "pull"])
        #expect(await model(s).fingerNote == nil)
        s.profile.experience = .new
        #expect(
            PlanBuilder.build(s, [Self.program], now: s.start, calendar: Self.calendar).plan.weeks[0].sessions[0].items
                .map(
                    \.exerciseID) == ["pull"])
        let new = await model(s)
        #expect(new.fingerNote?.hasPrefix("Hangboard") == true)
        s.profile.ageBand = .under18
        #expect(await model(s).fingerNote?.contains("growing") == true)
        s.goals = []
        #expect(await model(s).fingerNote == nil)
        let view = PlanView(
            week: new.week, open: { _ in }, close: {}, step: { _ in }, showStage: { _ in }, opened: { _ in },
            change: { _ in },
            feedback: {}, edit: {}, note: new.fingerNote)
        #expect(ImageRenderer(content: view.frame(width: 390, height: 844)).cgImage != nil)
    }

    @Test func afterTimeOffTheFirstWeeksStartLighter() {
        var s = setup()
        s.locationID = gym.id
        s.profile.detrained = true
        let plan = PlanBuilder.build(s, [Self.program], now: s.start, calendar: Self.calendar).plan
        #expect(plan.weeks[0].sessions[0].items.map(\.sets) == [1, 1])
        #expect(plan.weeks[0].sessions[0].items[0].targetRPE == RPE(7))
        var long = Self.program
        long.phases[0].weeks = 5
        let ramped = PlanBuilder.build(s, [long], now: s.start, calendar: Self.calendar).plan
        #expect(ramped.weeks[2].sessions[0].items[0].sets == 1 && ramped.weeks[4].sessions[0].items[0].sets == 2)
    }

    @Test func aSpikeOnTheWeekOffersASetLess() async {
        let m = await model(atGym())
        for k in 1...4 {
            await logs.save(
                SessionLog(
                    id: UUID(), sessionID: UUID(), date: monday.addingTimeInterval(Double(-k * 7) * 86_400),
                    sets: [SetLog(exerciseID: "hang", load: .edge(mm: 20, kg: 0), dose: .reps(1))]))
        }
        await m.refresh()
        #expect(m.spikes == [.fingers, .pull] && m.volume == .sets(-1))
        #expect(TodayView.why(-1, m).contains("finger"))
        _ = render(m)
        await m.answerVolume(apply: false)
        await m.refresh()
        #expect(m.spikes.isEmpty && m.volume == nil)
    }

    @Test func wantingMoreTwiceOffersASetMore() async {
        var s = setup()
        s.sets = -1
        let m = await model(s)
        for k in 1...2 {
            await logs.save(
                SessionLog(
                    id: UUID(), sessionID: UUID(), date: monday.addingTimeInterval(Double(-k) * 60), volume: .more))
        }
        await m.refresh()
        #expect(m.volume == .sets(0))
        _ = render(m)
    }

    @Test func feedbackSendsPainExercisesOnlyWhenIncluded() async {
        let m = await model(atGym())
        #expect(!m.hasHealth && m.adviceContext(health: false).slots.count == 2)
        let care = await model(
            atGym(goals: [Goal(id: UUID(), text: "Finger care", role: .maintenance, programID: Self.program.id)]))
        #expect(care.hasHealth && care.adviceContext(health: false).slots.isEmpty)
        #expect(care.adviceContext(health: true).slots.map(\.id) == ["hang", "pull"])
    }

    @Test func workThatDidntFitShowsOnThePlanTabWithWhy() async {
        let row = Exercise(
            id: "row", name: "Inverted row", regions: [.pull], demand: .strength, mode: .reps,
            variants: [Variant(equipment: [], load: .bodyweight)])
        let pulls = Program(
            id: UUID(), goal: "Pull strength", exercises: [row],
            phases: [
                ProgramPhase(
                    name: "Base", type: .base, weeks: 2, sessionsPerWeek: 2,
                    items: [
                        Prescription(
                            exerciseID: "row", sets: 3, dose: .reps(8), load: .bodyweight, rest: .seconds(90),
                            targetRPE: RPE(8))
                    ])
            ], claims: [], sources: [])
        var s = setup(goals: [
            Goal(id: UUID(), text: "fingers", role: .primary, programID: Self.program.id),
            Goal(id: UUID(), text: "pulls", role: .secondary, programID: pulls.id),
        ])
        s.profile.minutesPerSession = 5
        s.locationID = gym.id
        let m = TodayModel(
            setup: s, programs: [Self.program, pulls], store: store, logs: logs, usage: usage,
            now: { [monday] in monday },
            calendar: Self.calendar)
        await m.refresh()
        let skipped = m.skippedGoals
        let inverted = Skipped(goal: "pulls", name: "Inverted row", reason: "No room in 5 min sessions")
        #expect(
            skipped == [
                SkippedGoal(goal: "pulls", scheduled: 0, total: 1, summary: "1 needs more time", items: [inverted])
            ])
        #expect(skipped[0].spoken == "pulls, 0 of 1 exercises this week, 1 didn't fit" && skipped[0].coverage == 0)
        let view = PlanView(
            week: m.week, open: { _ in }, close: {}, step: { _ in }, showStage: { _ in }, opened: { _ in },
            change: { _ in }, skipped: skipped, feedback: {}, edit: {})
        #expect(ImageRenderer(content: view.frame(width: 390, height: 1200)).cgImage != nil)
        #expect(TodayModel.reason(.injury(.fingers), minutes: 60) == "Held back for your finger")
        #expect(TodayModel.reason(.days, minutes: 60) == "More sessions than training days")
        #expect(
            TodayModel.summary([.time, .lacks("band", place: "Home"), .time, .days, .injury(.fingers), .place, .place])
                == "2 need more time · 1 needs bands at Home · 1 needs another training day · "
                + "1 held back for your finger · 2 can't be done where planned")
        #expect(await model(atGym()).skippedGoals.isEmpty)
        func title(_ goal: String) -> String {
            SkippedGoal(goal: goal, scheduled: 1, total: 2, summary: "", items: []).title
        }
        #expect(title("Core for climbing, periodised base to peak") == "Core for climbing")
        #expect(title("Mobility for climbers: dynamic before climbing, static after") == "Mobility for climbers")
        #expect(title("Front lever, one-arm hang") == "Front lever, one-arm hang")
        #expect(await model(setup(goals: [])).skippedGoals.isEmpty)
        #expect(TodayModel.reason(.equipment(.monday), minutes: 60) == "Can't be done where its days train")
    }

    @Test func aSkippedExerciseOffersTheOneItemItNeeds() async throws {
        let m = await model(setup())
        let need = Skipped.Need(equipment: "pull-up-bar", place: home.id)
        let pull = Skipped(goal: "fingers", name: "Pull-up", reason: "Home has no pull-up bar", need: need)
        let goal = SkippedGoal(
            goal: "fingers", scheduled: 1, total: 2, summary: "1 needs pull-up bar at Home", items: [pull])
        #expect(m.skippedGoals == [goal])
        #expect(goal.coverage == 0.5)
        var tapped: Skipped?
        var toggles = 0
        let view = PlanView(
            week: m.week, open: { _ in }, close: {}, step: { _ in }, showStage: { _ in }, opened: { _ in },
            change: { _ in }, skipped: m.skippedGoals, have: { tapped = $0 }, toggled: { toggles += 1 },
            feedback: {}, edit: {})
        #expect(ImageRenderer(content: view.frame(width: 390, height: 1200)).cgImage != nil)
        view.toggle("fingers")()
        #expect(toggles == 1)
        for expanded in [true, false] {
            let card = SkippedCard(goal: goal, expanded: expanded, toggle: {}, have: { tapped = $0 })
            #expect(ImageRenderer(content: card.frame(width: 390)).cgImage != nil)
        }
        SkippedCard(goal: goal, expanded: true, toggle: {}, have: { tapped = $0 }).has(pull)()
        #expect(tapped == pull)
        let bare = PlanView(
            week: nil, open: { _ in }, close: {}, step: { _ in }, showStage: { _ in }, opened: { _ in },
            change: { _ in },
            feedback: {}, edit: {})
        bare.have(pull)
        bare.toggled()
        await m.have(Skipped(goal: "fingers", name: "Pull-up", reason: ""))
        await m.have(Skipped(goal: "", name: "", reason: "", need: .init(equipment: "rings", place: UUID())))
        #expect(await usage.events.isEmpty)
        await m.have(pull)
        #expect(m.setup.location?.equipment == ["hangboard", "pull-up-bar"] && m.skippedGoals.isEmpty)
        #expect(await usage.events == [.equipmentAdded])
        m.skippedToggled()
        await wait { await !usage.events.contains(.planSkippedToggled) }
        let both = Exercise(
            id: "pull", name: "Pull-up", regions: [.pull], demand: .strength, mode: .reps,
            variants: [Variant(equipment: ["pull-up-bar", "weights"], load: .addedKg)])
        let item = Prescription(
            exerciseID: "pull", sets: 1, dose: .reps(5), load: .addedKg(0), rest: .seconds(60), targetRPE: RPE(8))
        let two = TodayModel(
            setup: setup(),
            programs: [Program(id: UUID(), goal: "x", exercises: [both], phases: [], claims: [], sources: [])],
            store: store, logs: logs, usage: usage, now: { [monday] in monday }, calendar: Self.calendar)
        #expect(two.need(item, for: .equipment(.monday)) == nil && two.need(item, for: .time) == nil)
    }

    @Test func thePlanTabReadsTheModel() async {
        let m = await model(atGym())
        var opened = false
        let view = PlanView(model: m, feedback: {}, edit: {}, calendar: { opened = true })
        #expect(ImageRenderer(content: view.frame(width: 390, height: 1200)).cgImage != nil)
        view.have(Skipped(goal: "", name: "", reason: ""))
        view.open(.monday)
        view.close()
        view.step(1)
        view.showStage(0)
        view.opened(.videoOpened)
        view.change(.restore(slot: "hang"))
        await wait { await !usage.events.contains(.exerciseRestored) }
        #expect(await usage.events.contains(.planWeekStepped))
        view.calendar?()
        #expect(opened)
    }

    @Test func careAlwaysLandsAtFullDoseAndIsTagged() async throws {
        let care = Goal(id: UUID(), text: "Finger care", role: .maintenance, programID: Self.program.id)
        var s = atGym(goals: [care])
        s.profile.minutesPerSession = 1
        let m = await model(s)
        let rows = try #require(m.today?.plan.rows)
        #expect(rows.map(\.name) == ["Max hang", "Pull-up"] && rows.allSatisfy { $0.kind == .care })
        _ = render(m)
        var item = Self.program.phases[0].items[0]
        item.care = true
        #expect(CragDay.warmUp([item], equipment: [], fingers: false).first == item)
    }

}
