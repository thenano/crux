import Domain
import Foundation
import SwiftUI
import Testing

@testable import Features

@MainActor
struct OnboardingTests {
    static func program(_ goal: String, rehab: Bool) -> Program {
        let demand: Demand = rehab ? .rehab : .strength
        let exercises = (0..<3).map { Exercise(id: "\(goal)\($0)", name: "", regions: [], demand: demand, mode: .reps) }
        return Program(id: UUID(), goal: goal, exercises: exercises, phases: [], claims: [], sources: [])
    }

    let fingers = program("Maximal finger strength", rehab: false)
    let power = program("Limit bouldering power", rehab: false)
    let elbow = program("Lateral elbow tendinopathy (tennis elbow)", rehab: true)
    let usage = FakeUsage()
    var ids = (1...20).map { UUID(uuidString: "00000000-0000-0000-0000-0000000000\(String(format: "%02d", $0))")! }

    func onboarding() -> Onboarding {
        let pool = ids
        nonisolated(unsafe) var k = 0
        return Onboarding(programs: [fingers, power, elbow], usage: usage) {
            defer { k += 1 }
            return pool[k]
        }
    }

    @Test func offersBroadAndSideGoalsWhoseSeedsAreBundled() {
        let o = onboarding()
        #expect(o.broadChoices == [.boulderHarder] && o.sideChoices.isEmpty)
        let seeded = Onboarding(programs: Self.seeds, usage: usage)
        #expect(seeded.broadChoices == BroadGoal.allCases)
        #expect(seeded.sideChoices == [.core, .mobility, .legs, .endurance])
    }

    /// Elbow → outside → tennis elbow, which `elbow` serves.
    func addElbow(_ o: Onboarding, _ impact: PainImpact, flags: [RedFlag] = []) {
        o.pick(area: .elbow)
        guard case .ask(_, let answers) = o.question else { return }
        o.answer(answers[1])
        for flag in flags { o.toggle(flag: flag) }
        o.choose(impact: impact)
    }

    static let seeds = Set(BroadGoal.allCases.flatMap(\.seeds) + BroadGoal.base).sorted().map {
        program($0, rehab: false)
    }

    @Test func aBroadGoalBuildsItsSeedsPlusBaseWork() async {
        let o = Onboarding(programs: Self.seeds + [elbow], usage: usage)
        o.pick(.routeHarder)
        #expect(o.canAdvance && o.broad == .routeHarder)
        o.goalText = "x"
        #expect(o.broad == nil)
        o.pick(.routeHarder)
        addElbow(o, .limits)
        o.toggle(place: "Gym")
        o.toggle(.monday)
        let goals = o.finish(now: .now).goals
        #expect(goals.map(\.text) == BroadGoal.routeHarder.seeds + [elbow.goal] + BroadGoal.base)
        #expect(goals.map(\.role) == [.primary, .secondary, .rehab] + BroadGoal.base.map { _ in .accessory })
        await o.pending?.value
        #expect(await usage.events.contains(.onboardingGoal))
    }

    @Test func timeOffIsAskedAndKept() {
        let o = Onboarding(programs: Self.seeds, usage: usage)
        o.pick(.endurance)
        o.page = .you
        _ = ImageRenderer(content: OnboardingView(model: o) { _ in }.frame(width: 390, height: 844)).cgImage
        o.choose(detrained: true)
        let s = o.finish(now: .now)
        #expect(s.profile.detrained == true)
        #expect(Onboarding(editing: s, programs: Self.seeds, usage: usage).detrained)
    }

    @Test func weightIsAnOptionalStepWithinBounds() async {
        let o = Onboarding(programs: Self.seeds, usage: usage)
        o.pick(.endurance)
        o.page = .you
        let view = OnboardingView(model: o) { _ in }
        view.weight(up: true)()
        o.adjustWeight(up: true)
        #expect(o.weightKg == 71)
        _ = ImageRenderer(content: view.frame(width: 390, height: 844)).cgImage
        for _ in 0..<200 { view.weight(up: false)() }
        #expect(o.weightKg == 30)
        for _ in 0..<200 { o.adjustWeight(up: true) }
        #expect(o.weightKg == 200)
        let s = o.finish(now: .now)
        #expect(s.profile.weightKg == 200)
        let edit = Onboarding(editing: s, programs: Self.seeds, usage: usage)
        #expect(edit.weightKg == 200)
        edit.clearWeight()
        #expect(edit.finish(now: .now).profile.weightKg == nil)
        await o.pending?.value
        #expect(await usage.events.contains(.onboardingAnswer))
    }

    @Test func periodTrackingIsOptInAndOffDeletesTheLog() async {
        let o = Onboarding(programs: Self.seeds, usage: usage)
        o.pick(.endurance)
        o.page = .you
        o.track(cycle: true)
        #expect(o.cycle == false && render(o))
        o.choose(cycle: true)
        var s = o.finish(now: .now)
        #expect(s.profile.cycle == Cycle(hormonal: true))
        s.profile.cycle?.periods = [.init(start: .now)]
        let editing = Onboarding(editing: s, programs: Self.seeds, usage: usage)
        #expect(editing.cycle == true)
        editing.choose(cycle: false)
        #expect(editing.finish(now: .now).profile.cycle?.periods.count == 1)
        editing.track(cycle: false)
        #expect(editing.cycle == nil && editing.finish(now: .now).profile.cycle == nil)
        await o.pending?.value
        await editing.pending?.value
        #expect(await usage.events.contains(.onboardingCycle))
    }

    @Test func theLastPeriodStartsTheCycleUnlessOneIsLogged() throws {
        let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
        let o = Onboarding(programs: Self.seeds, usage: usage, now: { now })
        o.pick(.endurance)
        o.page = .you
        #expect(!o.asksLastPeriod)
        o.track(cycle: true)
        #expect(o.asksLastPeriod && render(o))
        o.choose(knowsLastPeriod: true)
        #expect(o.lastPeriod == now && render(o))
        let day = now.addingTimeInterval(-12 * 86_400)
        #expect(o.lastPeriodRange.contains(day))
        o.choose(lastPeriod: day)
        let s = o.finish(now: now)
        #expect(s.profile.cycle?.periods == [.init(start: day)])
        #expect(!Onboarding(editing: s, programs: Self.seeds, usage: usage).asksLastPeriod)
        o.choose(cycle: true)
        #expect(!o.asksLastPeriod && o.finish(now: now).profile.cycle?.periods == [])
        o.choose(cycle: false)
        o.choose(knowsLastPeriod: false)
        #expect(o.lastPeriod == nil && o.finish(now: now).profile.cycle?.periods == [])
    }

    @Test func aPainRowOpensThePainPageOnItsArea() throws {
        let o = Onboarding(programs: Self.seeds, usage: usage)
        o.pick(.endurance)
        var saved = o.finish(now: .now)
        saved.painChecked = [.elbows: .distantPast]
        let edit = Onboarding(editing: saved, programs: Self.seeds, usage: usage)
        edit.check(pain: .elbows)
        #expect(edit.page == .conditions && edit.area == .elbow && edit.question != nil)
        edit.check(pain: .pull)
        #expect(edit.area == .elbow)
        #expect(edit.finish(now: .now).painChecked == saved.painChecked)
    }

    @Test func weekendsStartAtTheCragAndEditingKeepsEachDaysPlace() throws {
        let o = Onboarding(programs: Self.seeds, usage: usage)
        o.pick(.endurance)
        o.toggle(place: "Gym")
        o.toggle(.tuesday)
        o.toggle(.saturday)
        let first = o.finish(now: .now)
        let crag = try #require(first.profile.locations.first { $0.isCrag })
        #expect(first.places == [.saturday: crag.id] && first.location?.name == "Gym")
        var saved = first
        let session = UUID()
        saved.sessionPlaces = [session: crag.id]
        let edit = Onboarding(editing: saved, programs: Self.seeds, usage: usage)
        let kept = edit.finish(now: .now)
        #expect(kept.places == first.places && kept.sessionPlaces == [session: crag.id])
        edit.toggle(place: "Crag")
        let gone = edit.finish(now: .now)
        #expect(gone.places.isEmpty && gone.sessionPlaces.isEmpty && !gone.profile.locations.contains(where: \.isCrag))
    }

    @Test func editingABroadGoalKeepsItAndItsIds() {
        let o = Onboarding(programs: Self.seeds, usage: usage)
        o.pick(.endurance)
        o.toggle(place: "Gym")
        var before = o.finish(now: .now)
        #expect(before.swaps.isEmpty)
        before.swaps = ["pull-up": "inverted-row"]
        before.removed = ["dead-bug"]
        let edit = Onboarding(editing: before, programs: Self.seeds, usage: usage)
        #expect(edit.broad == .endurance && edit.goalID == nil && edit.goalText.isEmpty)
        #expect(
            edit.finish(now: .now).goals == before.goals && edit.finish(now: .now).swaps == before.swaps
                && edit.finish(now: .now).removed == before.removed)
        edit.pick(.routeHarder)
        let changed = edit.finish(now: .now)
        #expect(changed.swaps.isEmpty && changed.removed.isEmpty)
        let after = changed.goals
        let shared = BroadGoal.endurance.seeds[1]
        #expect(after.first { $0.text == shared }?.id == before.goals.first { $0.text == shared }?.id)
        #expect(after.first { $0.text == shared }?.role == .secondary)
        #expect(
            after.filter { $0.role == .accessory }.map(\.id) == before.goals.filter { $0.role == .accessory }.map(\.id))
    }

    @Test func eachPageNeedsAnAnswerBeforeNext() async {
        let o = onboarding()
        #expect(o.page == .goal && !o.canAdvance)
        o.pick(goal: fingers.id)
        #expect(o.canAdvance)
        o.next()
        #expect(o.page == .side && o.canAdvance)
        o.next()
        #expect(o.page == .conditions && o.canAdvance)
        o.pick(area: .knee)
        #expect(!o.canAdvance)
        o.cancelTriage()
        o.next()
        #expect(o.page == .you && o.canAdvance)
        o.next()
        #expect(o.page == .days && !o.canAdvance)
        o.toggle(.monday)
        o.toggle(.thursday)
        o.toggle(.monday)
        #expect(o.days == [.thursday] && o.canAdvance)
        o.next()
        #expect(o.page == .minutes && o.canAdvance)
        o.next()
        #expect(o.page == .peak && o.canAdvance && o.peak == nil)
        o.next()
        #expect(o.page == .places && !o.canAdvance)
        o.toggle(place: "Home board")
        #expect(o.canAdvance)
        o.next()
        #expect(o.page == .equipment && o.canAdvance && o.isLast)
        o.next()
        #expect(o.page == .equipment)
        o.back()
        o.back()
        #expect(o.page == .peak)
        await o.pending?.value
        #expect(await usage.events.filter { $0 == .onboardingNext }.count == 8)
        #expect(await usage.events.contains(.onboardingBack))
    }

    @Test func typedGoalsMatchSeedsOrNeedResearch() {
        let o = onboarding()
        o.goalText = "tennis elbow"
        #expect(o.suggestions == [elbow])
        o.goalText = "surf pop-up"
        #expect(o.suggestions.isEmpty && o.canAdvance)
        o.goalText = "  "
        #expect(!o.canAdvance)
        o.pick(goal: fingers.id)
        #expect(o.goalText == "")
    }

    @Test func finishBuildsTheSetup() async {
        let o = onboarding()
        o.goalText = "surf pop-up"
        addElbow(o, .limits)
        o.experience = .advanced
        o.ageBand = .over40
        o.toggle(.tuesday)
        o.minutes = 45
        o.toggle(place: "Gym")
        o.toggle(place: "Home board")
        o.toggle(place: "Gym")
        o.toggle(place: "Crag")
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let now = Date(timeIntervalSinceReferenceDate: 3 * 86_400 + 100)  // Thursday 2001-01-04
        let setup = o.finish(now: now, calendar: calendar)
        #expect(setup.goals.map(\.text) == ["surf pop-up", elbow.goal])
        #expect(setup.goals.map(\.role) == [.primary, .rehab] && setup.goals.map(\.programID) == [nil, elbow.id])
        #expect(setup.conditions.map(\.region) == [.elbows] && setup.conditions[0].isActive)
        #expect(setup.conditions[0].goalID == setup.goals[1].id)
        #expect(setup.profile.experience == .advanced && setup.profile.ageBand == .over40)
        #expect(setup.profile.days == [.tuesday] && setup.profile.minutesPerSession == 45)
        #expect(setup.profile.locations.map(\.name) == ["Home board", "Crag"])
        #expect(
            setup.location?.name == "Home board" && setup.start == Date(timeIntervalSinceReferenceDate: 0))
        await o.pending?.value
        #expect(await usage.events.contains(.onboardingFinished))
    }

    func saved() -> Setup {
        let home = Location(id: UUID(), name: "Home board", equipment: ["hangboard"])
        let garage = Location(id: UUID(), name: "Garage", equipment: [])
        return Setup(
            profile: Profile(
                ageBand: .over40, experience: .advanced, days: [.monday, .friday], minutesPerSession: 45,
                locations: [home, garage]),
            goals: [
                Goal(id: UUID(), text: fingers.goal, role: .primary, programID: fingers.id),
                Goal(id: UUID(), text: elbow.goal, role: .rehab, programID: elbow.id),
            ],
            locationID: garage.id, start: Date(timeIntervalSinceReferenceDate: -28 * 86_400))
    }

    /// New ids differ from `onboarding()`'s, so a kept id is really kept.
    func editing(_ setup: Setup) -> Onboarding {
        let pool = Array(ids.reversed())
        nonisolated(unsafe) var k = 0
        return Onboarding(editing: setup, programs: [fingers, power, elbow], usage: usage) {
            defer { k += 1 }
            return pool[k]
        }
    }

    @Test func editingStartsFromTheSavedSetup() {
        let o = editing(saved())
        #expect(o.isEditing && o.page == .goal && o.goalID == fingers.id && o.goalText.isEmpty)
        #expect(
            o.ailments.map(\.goal) == [elbow.goal] && o.ailments[0].impact == .limits && o.days == [.monday, .friday]
                && o.minutes == 45)
        #expect(o.experience == .advanced && o.ageBand == .over40 && o.places == ["Home board", "Garage"])
        #expect(o.placeOptions == Location.presets + ["Garage"])
        #expect(!onboarding().isEditing && onboarding().placeOptions == Location.presets)
        var typed = saved()
        typed.goals[0] = Goal(id: UUID(), text: "surf pop-up", role: .primary)
        let t = editing(typed)
        #expect(t.goalID == nil && t.goalText == "surf pop-up")
        #expect(t.finish(now: .now).goals == typed.goals)
        let fresh = Onboarding(editing: typed, programs: [], usage: usage)
        fresh.toggle(place: "Crag")
        #expect(fresh.finish(now: .now).profile.locations.count == 3)
        for page in Onboarding.Page.allCases {
            o.page = page
            let view = OnboardingView(model: o, done: { _ in }, cancel: {})
            #expect(ImageRenderer(content: view.frame(width: 390, height: 844)).cgImage != nil)
        }
    }

    @Test func aPeakDateIsOptionalAndKept() throws {
        let o = onboarding()
        o.pick(goal: fingers.id)
        let view = OnboardingView(model: o, done: { _ in }, cancel: {})
        #expect(view.peakDate().timeIntervalSinceNow < 5)
        o.choose(peaking: true)
        let first = try #require(o.peak)
        #expect(first > .now.addingTimeInterval(11 * 7 * 86_400))
        o.page = .peak
        #expect(ImageRenderer(content: view.frame(width: 390, height: 844)).cgImage != nil)
        let later = first.addingTimeInterval(7 * 86_400)
        o.choose(peak: later)
        o.choose(peaking: true)
        #expect(o.peak == later && view.peakDate() == later)
        o.toggle(place: "Gym")
        let setup = o.finish(now: .now)
        let edit = Onboarding(editing: setup, programs: [fingers], usage: usage)
        #expect(setup.peak == later && edit.peak == later && edit.peakRange.lowerBound > .now)
        o.choose(peaking: false)
        #expect(o.peak == nil && o.finish(now: .now).peak == nil)
    }

    @Test func savingKeepsWhatDidNotChange() async {
        let before = saved()
        let o = editing(before)
        o.toggle(.wednesday)
        o.toggle(place: "Crag")
        let later = Date(timeIntervalSinceReferenceDate: 30 * 86_400)
        let after = o.finish(now: later)
        #expect(after.goals == before.goals && after.start == before.start && after.locationID == before.locationID)
        #expect(Array(after.profile.locations.prefix(2)) == before.profile.locations)
        #expect(after.profile.locations.map(\.name) == ["Home board", "Garage", "Crag"])
        #expect(after.profile.days == [.monday, .wednesday, .friday])
        await o.pending?.value
        #expect(await usage.events.last == .planEdited)
    }

    @Test func editingKeepsWhatThePagesDontAsk() {
        var before = saved()
        before.alerts.sessions = false
        before.sets = -1
        before.dayEdits = [DayEdit(slot: "hang", days: [.monday])]
        before.lived = [false, true]
        let same = editing(before).finish(now: Date(timeIntervalSinceReferenceDate: 0))
        #expect(!same.alerts.sessions && same.sets == -1 && same.dayEdits == before.dayEdits && same.lived.count == 2)
        let o = editing(before)
        o.goalText = "surf pop-up"
        let restarted = o.finish(now: Date(timeIntervalSinceReferenceDate: 0))
        #expect(!restarted.alerts.sessions && restarted.sets == -1)
        #expect(restarted.dayEdits.isEmpty && restarted.lived.isEmpty)
    }

    @Test func hurtingAHealedPartAgainStartsItsRehabOver() async throws {
        let first = onboarding()
        addElbow(first, .limits)
        first.goalText = "x"
        var setup = first.finish(now: .now)
        setup.conditions[0].phase = .healed
        let o = editing(setup)
        addElbow(o, .limits)
        let now = Date.now
        let again = o.finish(now: now)
        #expect(again.conditions[0].phase == .acute && again.conditions[0].phaseSince == now)
        o.pick(area: .elbow)
        o.cancelTriage()
        o.cancelled()
        await o.pending?.value
        #expect(await usage.events.suffix(2) == [.triageCancelled, .editCancelled])
    }

    @Test func anEditKeepsAHealedInjurySoItsCareStaysOnTheLastPhase() {
        let first = onboarding()
        addElbow(first, .limits)
        first.goalText = "x"
        var setup = first.finish(now: .now)
        setup.conditions[0].phase = .healed
        setup.goals = setup.goals.map { goal in
            var goal = goal
            if goal.role == .rehab { goal.role = .maintenance }
            return goal
        }
        let o = editing(setup)
        o.minutes = 90
        #expect(o.finish(now: .now).conditions == setup.conditions)
    }

    @Test func changedGoalsRestartThePlanFromThisMonday() {
        let before = saved()
        let o = editing(before)
        o.pick(goal: power.id)
        o.toggle(place: "Garage")
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let thursday = Date(timeIntervalSinceReferenceDate: 3 * 86_400 + 100)
        let after = o.finish(now: thursday, calendar: calendar)
        #expect(after.goals.map(\.programID) == [power.id, elbow.id] && after.goals[1].id == before.goals[1].id)
        #expect(after.start == Date(timeIntervalSinceReferenceDate: 0))
        #expect(after.locationID == before.profile.locations[0].id)
    }

    @Test func aResearchedGoalWhoseProgramIsMissingIsKept() {
        let researched = Goal(id: UUID(), text: "surf pop-up", role: .primary, programID: UUID())
        var setup = saved()
        setup.goals[0] = researched
        let o = editing(setup)
        #expect(o.goalID == nil && o.goalText == "surf pop-up")
        #expect(o.finish(now: .now).goals == setup.goals)
    }

    @Test func aGoalPickedTwiceIsKeptOnce() {
        var setup = saved()
        setup.goals[0] = Goal(id: UUID(), text: elbow.goal, role: .primary, programID: elbow.id)
        setup.goals.removeLast()
        let o = editing(setup)
        #expect(o.goalID == nil && o.goalText == elbow.goal)
        addElbow(o, .limits)
        #expect(o.finish(now: .now).goals.map(\.id) == [setup.goals[0].id])
    }

    @Test func anEndedPlanRestartsEvenWithTheSameGoals() {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let o = Onboarding(editing: saved(), programs: [fingers, power, elbow], usage: usage, planEnded: true)
        let thursday = Date(timeIntervalSinceReferenceDate: 3 * 86_400 + 100)
        #expect(o.finish(now: thursday, calendar: calendar).start == Date(timeIntervalSinceReferenceDate: 0))
    }

    @Test func pickedSeedGoalKeepsItsProgram() {
        let o = onboarding()
        o.pick(goal: fingers.id)
        o.goalText = "x"
        o.pick(goal: power.id)
        let setup = o.finish(now: .now)
        #expect(setup.goals.map(\.programID) == [power.id] && setup.goals.map(\.text) == [power.goal])
    }

    @Test func rendersEveryPageAndTypedSuggestions() {
        let o = onboarding()
        for page in Onboarding.Page.allCases {
            o.page = page
            #expect(render(o))
        }
        let seeded = Onboarding(programs: Self.seeds, usage: usage)
        seeded.pick(.fingers)
        #expect(render(seeded))
        o.page = .goal
        for text in ["tennis elbow", "surf"] {
            o.goalText = text
            #expect(render(o))
        }
    }

    func render(_ o: Onboarding) -> Bool {
        let view = OnboardingView(model: o, done: { _ in })
        return ImageRenderer(content: view.frame(width: 390, height: 844)).cgImage != nil
    }

    @Test func eachPlaceStartsFromItsDefaultsAndCanBeTicked() async {
        let o = onboarding()
        o.toggle(place: "Home board")
        o.toggle(place: "Garage")
        #expect(o.equipment["Home board"] == Equipment.defaults(for: "Home board") && o.equipment["Garage"] == [])
        o.toggler(at: "Garage")("rings")
        #expect(o.equipment(at: "Moon") == [])
        o.toggle("hangboard", at: "Home board")
        o.toggle(place: "Home board")
        o.toggle(place: "Home board")
        #expect(o.equipment["Home board"] == ["pull-up-bar", "band"])
        o.toggle(.monday)
        let setup = o.finish(now: .now)
        #expect(setup.profile.locations.map(\.equipment) == [["rings"], ["pull-up-bar", "band"]])
        await o.pending?.value
        #expect(await usage.events.contains(.onboardingEquipment))
        let edit = Onboarding(editing: setup, programs: [], usage: usage)
        #expect(edit.equipment["Garage"] == ["rings"])
        edit.toggle("rings", at: "Garage")
        let after = edit.finish(now: .now)
        #expect(
            after.profile.locations[0].equipment.isEmpty
                && after.profile.locations[0].id == setup.profile.locations[0].id)
    }

    @Test func choicesAndThePrimaryButton() {
        let o = Onboarding(programs: [fingers], usage: usage)
        o.choose(.new)
        o.choose(.over55)
        o.choose(minutes: 150)
        o.choose(climbFirst: true)
        #expect(o.experience == .new && o.ageBand == .over55 && o.minutes == 150 && o.climbFirst)
        #expect(
            Onboarding.minuteChoices.map(Profile.label(minutes:)) == [
                "45 min", "1 h", "1 h 30", "2 h", "2 h 30", "3 h",
            ])
        o.back()
        #expect(o.page == .goal)
        var finished: [Setup] = []
        let view = OnboardingView(model: o) { finished.append($0) }
        o.pick(goal: fingers.id)
        view.primary()
        #expect(o.page == .side)
        o.toggle(place: "Gym")
        o.page = .equipment
        view.primary(now: .now)
        #expect(finished.count == 1 && finished[0].goals[0].id != finished[0].profile.locations[0].id)
        #expect(finished[0].order == [.climbing, .strength])
        #expect(Onboarding(editing: finished[0], programs: [fingers], usage: usage).climbFirst)
    }

    @Test func aPainSomewhereElseIsTypedAndResearchedWithoutCappingTheWholePlan() async {
        let o = Onboarding(programs: Self.seeds, usage: usage)
        o.pick(.fingers)
        o.page = .conditions
        o.pick(area: .other)
        _ = ImageRenderer(content: OnboardingView(model: o) { _ in }.frame(width: 390, height: 844)).cgImage
        o.painText = "  "
        o.describePain()
        #expect(o.resolved == nil && o.question == .describe("What is it, in a few words?"))
        o.painText = " stiff jaw "
        o.describePain()
        #expect(o.resolved == "stiff jaw" && o.question == nil && o.painText.isEmpty)
        o.choose(impact: .limits)
        #expect(o.ailments == [Ailment(goal: "stiff jaw", region: nil, side: .both, impact: .limits)])
        o.toggle(place: "Gym")
        let setup = o.finish(now: .now)
        #expect(setup.goals.contains { $0.text == "stiff jaw" && $0.role == .rehab && $0.programID == nil })
        #expect(setup.conditions.map(\.region) == [nil] && setup.conditions[0].isActive)
        #expect(setup.injuredRegions(in: Self.seeds).isEmpty && setup.ailments.map(\.impact) == [.limits])
    }

    @Test func aSideGoalThatReadsAsAPainMovesToPainsWithItsAreaPicked() async {
        let o = Onboarding(programs: Self.seeds, usage: usage)
        o.pick(.fingers)
        o.sideText = "old wrist fracture with a plate"
        o.addSide()
        o.sideText = "sore jaw"
        o.addSide()
        o.page = .side
        let view = OnboardingView(model: o) { _ in }
        _ = ImageRenderer(content: view.frame(width: 390, height: 844)).cgImage
        view.move("old wrist fracture with a plate")()
        #expect(o.page == .conditions && o.area == .wrist && o.typedSides == ["sore jaw"])
        guard case .ask(_, let answers) = o.question else { return #expect(Bool(false)) }
        o.answer(answers[0])
        o.choose(side: .left)
        o.choose(impact: .chronic)
        #expect(o.ailments.first?.region == .wrists && o.ailments.first?.side == .left)
        o.moveToPains("sore jaw")
        #expect(o.area == .other && o.resolved == "sore jaw" && o.typedSides.isEmpty)
        o.moveToPains("handstands")
        #expect(o.area == .other && o.resolved == "handstands")
        await o.pending?.value
        #expect(await usage.events.contains(.sideMovedToPains))
    }

    @Test func aTypedSideGoalIsKeptWithoutPressingReturn() {
        let o = Onboarding(programs: Self.seeds, usage: usage)
        o.pick(.fingers)
        while o.page != .side { o.next() }
        o.sideText = "wrist plate pain"
        o.next()
        #expect(o.typedSides == ["wrist plate pain"] && o.sideText.isEmpty)
        o.sideText = "handstands"
        o.toggle(place: "Gym")
        #expect(o.finish(now: .now).goals.contains { $0.text == "handstands" && $0.role == .secondary })
    }

    @Test func sideGoalsAddSecondaryWorkAndTypedOnesWaitForResearch() async {
        let o = Onboarding(programs: Self.seeds, usage: usage)
        o.pick(.fingers)
        o.toggle(side: .core)
        o.toggle(side: .legs)
        o.toggle(side: .legs)
        o.sideText = " surf pop-ups "
        o.addSide()
        o.sideText = "surf pop-ups"
        o.addSide()
        o.addSide()
        o.sideText = "handstands"
        o.addSide()
        o.removeSide("handstands")
        #expect(o.typedSides == ["surf pop-ups"] && o.sideText.isEmpty)
        o.toggle(place: "Gym")
        let goals = o.finish(now: .now).goals
        let core = SideGoal.core.seed
        #expect(goals.filter { $0.text == core }.map(\.role) == [.secondary])
        #expect(goals.first { $0.text == "surf pop-ups" }.map { $0.role == .secondary && $0.programID == nil } == true)
        #expect(goals.filter { $0.role == .accessory }.count == BroadGoal.base.count - 1)
        let edit = Onboarding(editing: o.finish(now: .now), programs: Self.seeds, usage: usage)
        #expect(edit.sides == [.core] && edit.typedSides == ["surf pop-ups"])
        await o.pending?.value
        #expect(await usage.events.contains(.onboardingSideGoal))
    }

    @Test func triageAsksUntilItResolvesThenTakesFlagsAndImpact() async {
        let o = onboarding()
        o.choose(impact: .limits)
        #expect(o.ailments.isEmpty)
        o.pick(area: .knee)
        #expect(o.area == .knee && o.resolved == nil)
        guard case .ask(_, let answers) = o.question else { return #expect(Bool(false)) }
        o.answer(Triage.Answer(label: "deeper", next: .ask("More?", [])))
        #expect(o.resolved == nil && o.question == .ask("More?", []))
        o.answer(answers[0])
        #expect(o.resolved == "Knee osteoarthritis: range of motion and strength" && o.question == nil)
        o.toggle(flag: .swelling)
        o.toggle(flag: .numbness)
        o.toggle(flag: .numbness)
        o.choose(impact: .chronic)
        #expect(o.area == nil && o.flags.isEmpty)
        #expect(
            o.ailments == [Ailment(goal: o.ailments[0].goal, region: .legs, impact: .chronic, redFlags: [.swelling])])
        addElbow(o, .improve)
        addElbow(o, .chronic)
        #expect(o.ailments.map(\.impact) == [.chronic, .chronic])
        o.remove(ailment: elbow.goal)
        #expect(o.ailments.count == 1)
        await o.pending?.value
        let events = await usage.events
        #expect(events.contains(.onboardingTriage) && events.contains(.onboardingCondition))
    }

    @Test func chronicPainAddsCareAndAQuietCondition() {
        let o = onboarding()
        o.pick(goal: fingers.id)
        addElbow(o, .chronic)
        o.toggle(place: "Gym")
        let now = Date(timeIntervalSinceReferenceDate: 1000)
        var setup = o.finish(now: now)
        #expect(setup.goals.map(\.role) == [.primary, .maintenance])
        #expect(setup.conditions.count == 1 && setup.conditions[0].isDormant && setup.conditions[0].since == now)
        setup.answer(setup.conditions[0].id, flaring: true, now: now)
        let kept = editing(setup).finish(now: .now)
        #expect(kept.conditions == setup.conditions && kept.goals.map(\.id) == setup.goals.map(\.id))
        let calmer = editing(setup)
        calmer.remove(ailment: elbow.goal)
        addElbow(calmer, .limits)
        let limits = calmer.finish(now: .now)
        #expect(limits.conditions[0].id == setup.conditions[0].id && !limits.conditions[0].chronic)
        #expect(!limits.conditions[0].flaring && limits.goals[1].role == .rehab)
        let improve = editing(setup)
        addElbow(improve, .improve)
        let care = improve.finish(now: .now)
        #expect(care.conditions.isEmpty && care.goals.map(\.role) == [.primary, .maintenance])
        #expect(editing(care).ailments.map(\.impact) == [.improve])
    }

    @Test func rendersTriageStepsAndPains() {
        let o = onboarding()
        o.page = .conditions
        o.pick(area: .shoulder)
        #expect(render(o))
        guard case .ask(_, let answers) = o.question else { return #expect(Bool(false)) }
        o.answer(answers[0])
        #expect(render(o))
        o.toggle(flag: .popHeard)
        o.choose(impact: .limits)
        addElbow(o, .improve)
        #expect(render(o))
        #expect(OnboardingView.detail(o.ailments[1]) == "Fine, I just want it better")
        OnboardingView(model: o, done: { _ in }).remove(elbow.goal)()
        #expect(o.ailments.count == 1)
        o.page = .side
        o.sideText = "surf"
        o.addSide()
        #expect(render(o))
        OnboardingView(model: o, done: { _ in }).drop(side: "surf")()
        #expect(o.typedSides.isEmpty)
        let seeded = Onboarding(programs: Self.seeds, usage: usage)
        seeded.page = .side
        seeded.toggle(side: .core)
        #expect(render(seeded))
    }

    @Test func sidedAreasKeepTheirSideAndTheBackDoesNot() {
        let o = onboarding()
        o.pick(goal: fingers.id)
        o.pick(area: .elbow)
        guard case .ask(_, let answers) = o.question else { return #expect(Bool(false)) }
        o.answer(answers[1])
        o.choose(side: .left)
        #expect(render(o))
        o.choose(impact: .chronic)
        #expect(o.side == .left && o.ailments[0].side == .left)
        #expect(OnboardingView.detail(o.ailments[0]) == "Left · Long-term, I train around it")
        o.pick(area: .back)
        #expect(o.side == .both && !BodyArea.back.sided && BodyArea.knee.sided)
        o.choose(side: .right)
        guard case .ask(_, let back) = o.question else { return #expect(Bool(false)) }
        o.answer(back[0])
        o.choose(impact: .limits)
        #expect(o.ailments[1].side == .both)
        o.toggle(place: "Gym")
        let setup = o.finish(now: .now)
        #expect(setup.conditions.map(\.side) == [.left, .both] && setup.ailments.map(\.side) == [.left, .both])
        let edit = editing(setup)
        edit.remove(ailment: elbow.goal)
        edit.pick(area: .elbow)
        edit.answer(answers[1])
        edit.choose(side: .right)
        edit.choose(impact: .chronic)
        let moved = edit.finish(now: .now)
        let elbowCondition = moved.conditions.first { $0.region == .elbows }
        #expect(elbowCondition?.id == setup.conditions[0].id && elbowCondition?.side == .right)
        #expect(moved.conditions.allSatisfy { c in moved.goals.contains { $0.id == c.goalID } })
    }

    @Test func lightDaysHaveTheirOwnLengthAndFollowTheTrainingDays() throws {
        let o = onboarding()
        o.pick(goal: fingers.id)
        let view = OnboardingView(model: o, done: { _ in }, cancel: {})
        o.toggle(.tuesday)
        o.toggle(.wednesday)
        o.toggle(light: .wednesday)
        o.choose(lightMinutes: 45)
        for page in [Onboarding.Page.days, .minutes] {
            o.page = page
            #expect(ImageRenderer(content: view.frame(width: 390, height: 844)).cgImage != nil)
        }
        o.toggle(place: "Gym")
        let setup = o.finish(now: .now)
        #expect(setup.profile.light == [.wednesday] && setup.profile.minutes(on: .wednesday) == 45)
        #expect(setup.profile.minutes(on: .tuesday) == 60)
        let edit = Onboarding(editing: setup, programs: [fingers], usage: usage)
        #expect(edit.lightDays == [.wednesday] && edit.lightMinutes == 45)
        o.toggle(light: .wednesday)
        o.toggle(light: .tuesday)
        o.toggle(.tuesday)
        #expect(o.lightDays.isEmpty)
        var plain = setup.profile
        plain.lightMinutes = nil
        #expect(plain.minutes(on: .wednesday) == Profile.defaultLightMinutes)
    }

    @Test func eachTrainingDayKeepsItsUsualStart() throws {
        let o = onboarding()
        o.pick(goal: fingers.id)
        o.toggle(.tuesday)
        o.toggle(.saturday)
        let view = OnboardingView(model: o, done: { _ in }, cancel: {})
        o.page = .days
        #expect(ImageRenderer(content: view.frame(width: 390, height: 844)).cgImage != nil)
        let binding = view.startBinding(.saturday)
        #expect(view.calendar.minutes(of: binding.wrappedValue) == Profile.defaultStart)
        binding.wrappedValue = view.calendar.date(minutes: 9 * 60 + 30, on: .now)
        o.choose(start: 7 * 60, on: .monday)
        o.toggle(place: "Gym")
        let setup = o.finish(now: .now)
        #expect(setup.profile.starts == [.saturday: 9 * 60 + 30])
        #expect(setup.profile.start(on: .saturday) == 570 && setup.profile.start(on: .tuesday) == Profile.defaultStart)
        #expect(Onboarding(editing: setup, programs: [fingers], usage: usage).start(on: .saturday) == 570)
        var old = setup.profile
        old.starts = nil
        #expect(old.start(on: .saturday) == Profile.defaultStart)
    }

}
