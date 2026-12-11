import Foundation
import Testing

@testable import Domain

struct BroadGoalTests {
    static func program(_ goal: String) -> Program {
        Program(id: UUID(), goal: goal, exercises: [], phases: [], claims: [], sources: [])
    }

    let seeds = (BroadGoal.allCases.flatMap(\.seeds) + BroadGoal.base).map(Self.program)

    func ids() -> () -> UUID {
        nonisolated(unsafe) var k = 0
        return {
            k += 1
            return UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", k))!
        }
    }

    @Test func eachBroadGoalLeadsWithItsFirstSeed() {
        let goals = BroadGoal.boulderHarder.goals(in: seeds, makeID: ids())
        #expect(goals.map(\.text) == BroadGoal.boulderHarder.seeds)
        #expect(goals.map(\.role) == [.primary, .secondary])
        #expect(goals.allSatisfy { g in seeds.contains { $0.id == g.programID } })
        #expect(Set(BroadGoal.allCases.map { $0.seeds[0] }).count == BroadGoal.allCases.count)
        #expect(BroadGoal.allCases.allSatisfy { !$0.title.isEmpty })
    }

    @Test func missingSeedsAreSkippedAndBaseWorkIsAnAddOn() {
        #expect(BroadGoal.endurance.goals(in: [], makeID: ids()).isEmpty)
        #expect(!BroadGoal.endurance.isAvailable(in: []) && BroadGoal.endurance.isAvailable(in: seeds))
        let base = BroadGoal.baseGoals(in: seeds, makeID: ids())
        #expect(base.count == BroadGoal.base.count && base.allSatisfy { $0.role == .accessory })
        #expect(BroadGoal.baseGoals(in: [], makeID: ids()).isEmpty)
    }

    @Test func aSavedSetupIsRecognisedByItsLead() {
        let goals = BroadGoal.fingers.goals(in: seeds, makeID: ids())
        #expect(BroadGoal.matching(goals) == .fingers)
        #expect(BroadGoal.matching(Array(goals.dropFirst())) == nil)
        #expect(BroadGoal.matching([Goal(id: UUID(), text: "Kayak", role: .primary)]) == nil)
    }
}
