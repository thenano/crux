import Foundation
import Testing

@testable import Domain

struct ProgramMatchTests {
    static func program(_ goal: String) -> Program {
        Program(id: UUID(), goal: goal, exercises: [], phases: [], claims: [], sources: [])
    }

    let seeds = [
        "Lateral elbow tendinopathy (tennis elbow)", "Medial elbow tendinopathy (golfer's elbow)",
        "Maximal finger strength for bouldering and sport climbing (hangboard)",
        "A2 pulley strain rehab and return to climbing",
        "Power endurance for sport climbing",
    ].map(Self.program)

    func goals(_ text: String) -> [String] {
        ProgramMatch(seeds).matches(text).map(\.goal)
    }

    @Test func bestOverlapFirst() {
        #expect(goals("tennis elbow").first == "Lateral elbow tendinopathy (tennis elbow)")
        #expect(goals("Golfers elbow pain").first == "Medial elbow tendinopathy (golfer's elbow)")
        #expect(goals("stronger fingers on the hangboard").first?.hasPrefix("Maximal finger") == true)
        #expect(goals("pulley injury").first == "A2 pulley strain rehab and return to climbing")
    }

    @Test func climbingAndFillerWordsDoNotMatch() {
        #expect(goals("climbing for fun").isEmpty)
        #expect(goals("surf pop-up").isEmpty)
        #expect(goals("").isEmpty)
    }

    @Test func sharedWordsListEveryCandidate() {
        #expect(
            Set(goals("elbow")) == [
                "Lateral elbow tendinopathy (tennis elbow)", "Medial elbow tendinopathy (golfer's elbow)",
            ])
    }
}

struct ConditionProgramTests {
    static func program(_ demands: [Demand]) -> Program {
        let exercises = demands.enumerated().map {
            Exercise(id: "e\($0.offset)", name: "", regions: [], demand: $0.element, mode: .reps)
        }
        return Program(id: UUID(), goal: "", exercises: exercises, phases: [], claims: [], sources: [])
    }

    @Test func threeRehabExercisesMakeAConditionProgram() {
        #expect(Self.program([.rehab, .rehab, .rehab, .strength, .strength, .strength]).treatsCondition)
        #expect(!Self.program([.rehab, .neural, .strength, .hypertrophy]).treatsCondition)
    }
}
