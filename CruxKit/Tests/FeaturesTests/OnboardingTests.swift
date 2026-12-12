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

    @Test func offersBroadGoalsWhoseSeedsAreBundledAndConditionsApart() {
        let o = onboarding()
        #expect(o.broadChoices == [.boulderHarder] && o.conditionChoices == [elbow])
        let seeded = Onboarding(programs: Self.seeds, usage: usage)
        #expect(seeded.broadChoices == BroadGoal.allCases)
        #expect(seeded.conditionChoices.allSatisfy { !BroadGoal.base.contains($0.goal) })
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
        o.toggle(condition: elbow.id)
        o.toggle(place: "Gym")
        o.toggle(.monday)
        let goals = o.finish(now: .now).goals
        #expect(goals.map(\.text) == BroadGoal.routeHarder.seeds + [elbow.goal] + BroadGoal.base)
        #expect(goals.map(\.role) == [.primary, .secondary, .rehab] + BroadGoal.base.map { _ in .accessory })
        await o.pending?.value
        #expect(await usage.events.contains(.onboardingGoal))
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
        #expect(o.page == .conditions && o.canAdvance)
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
        #expect(await usage.events.filter { $0 == .onboardingNext }.count == 7)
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
        o.toggle(condition: elbow.id)
        o.toggle(condition: power.id)
        o.toggle(condition: power.id)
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
        #expect(setup.profile.experience == .advanced && setup.profile.ageBand == .over40)
        #expect(setup.profile.days == [.tuesday] && setup.profile.minutesPerSession == 45)
        #expect(setup.profile.locations.map(\.name) == ["Home board", "Crag"])
        #expect(
            setup.location?.name == "Home board" && setup.start == Date(timeIntervalSinceReferenceDate: 0)
                && setup.profile.grades.isEmpty)
        await o.pending?.value
        #expect(await usage.events.contains(.onboardingFinished))
    }

    func saved() -> Setup {
        let home = Location(id: UUID(), name: "Home board", equipment: ["hangboard"])
        let garage = Location(id: UUID(), name: "Garage", equipment: [])
        return Setup(
            profile: Profile(
                ageBand: .over40, experience: .advanced, grades: [], days: [.monday, .friday], minutesPerSession: 45,
                locations: [home, garage]),
            goals: [
                Goal(id: UUID(), text: fingers.goal, role: .primary, programID: fingers.id),
                Goal(id: UUID(), text: elbow.goal, role: .rehab, programID: elbow.id),
            ],
            locationID: garage.id, start: Date(timeIntervalSinceReferenceDate: -28 * 86_400))
    }

    func editing(_ setup: Setup) -> Onboarding {
        let pool = ids
        nonisolated(unsafe) var k = 0
        return Onboarding(editing: setup, programs: [fingers, power, elbow], usage: usage) {
            defer { k += 1 }
            return pool[k]
        }
    }

    @Test func editingStartsFromTheSavedSetup() {
        let o = editing(saved())
        #expect(o.isEditing && o.page == .goal && o.goalID == fingers.id && o.goalText.isEmpty)
        #expect(o.conditions == [elbow.id] && o.days == [.monday, .friday] && o.minutes == 45)
        #expect(o.experience == .advanced && o.ageBand == .over40 && o.places == ["Home board", "Garage"])
        #expect(o.placeOptions == Onboarding.placeChoices + ["Garage"])
        #expect(!onboarding().isEditing && onboarding().placeOptions == Onboarding.placeChoices)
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
        #expect(setup.peak == later && Onboarding(editing: setup, programs: [fingers], usage: usage).peak == later)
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
        o.toggle(condition: elbow.id)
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
            Onboarding.minuteChoices.map(Onboarding.label(minutes:)) == [
                "45 min", "1 h", "1 h 30", "2 h", "2 h 30", "3 h",
            ])
        o.back()
        #expect(o.page == .goal)
        var finished: [Setup] = []
        let view = OnboardingView(model: o) { finished.append($0) }
        o.pick(goal: fingers.id)
        view.primary()
        #expect(o.page == .conditions)
        o.toggle(place: "Gym")
        o.page = .equipment
        view.primary(now: .now)
        #expect(finished.count == 1 && finished[0].goals[0].id != finished[0].profile.locations[0].id)
        #expect(finished[0].order == [.climbing, .strength])
        #expect(Onboarding(editing: finished[0], programs: [fingers], usage: usage).climbFirst)
    }
}
