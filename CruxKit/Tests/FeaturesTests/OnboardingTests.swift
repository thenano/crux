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

    @Test func splitsSeedsIntoGoalsAndConditions() {
        let o = onboarding()
        #expect(o.goalChoices == [fingers, power] && o.conditionChoices == [elbow])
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
        #expect(o.page == .places && !o.canAdvance)
        o.toggle(place: "Home board")
        #expect(o.canAdvance)
        o.next()
        #expect(o.page == .places)
        o.back()
        #expect(o.page == .minutes)
        await o.pending?.value
        #expect(await usage.events.filter { $0 == .onboardingNext }.count == 5)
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

    @Test func choicesAndThePrimaryButton() {
        let o = Onboarding(programs: [fingers], usage: usage)
        o.choose(.new)
        o.choose(.over55)
        o.choose(minutes: 30)
        #expect(o.experience == .new && o.ageBand == .over55 && o.minutes == 30)
        o.back()
        #expect(o.page == .goal)
        var finished: [Setup] = []
        let view = OnboardingView(model: o) { finished.append($0) }
        o.pick(goal: fingers.id)
        view.primary()
        #expect(o.page == .conditions)
        o.page = .places
        o.toggle(place: "Gym")
        view.primary(now: .now)
        #expect(finished.count == 1 && finished[0].goals[0].id != finished[0].profile.locations[0].id)
    }
}
