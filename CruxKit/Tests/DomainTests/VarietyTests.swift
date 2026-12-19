import Foundation
import Testing

@testable import Domain

struct VarietyTests {
    static func exercise(_ id: String, needs: Set<Equipment> = []) -> Exercise {
        Exercise(
            id: id, name: id, regions: [.push], demand: .strength, mode: .reps,
            variants: [Variant(equipment: needs, load: .bodyweight)])
    }

    static func item(_ id: String, or alternatives: [Exercise.ID]) -> Prescription {
        Prescription(
            exerciseID: id, sets: 3, dose: .reps(8), load: .bodyweight, rest: .seconds(90),
            targetRPE: RPE(8), alternatives: alternatives)
    }

    let press = [
        exercise("dumbbell-press", needs: ["dumbbells"]), exercise("arnold-press", needs: ["dumbbells"]),
        exercise("pike-push-up"), exercise("landmine-press", needs: ["barbell"]),
    ]

    func program(blocks: Int) -> Program {
        let slot = Self.item("dumbbell-press", or: ["arnold-press", "pike-push-up", "landmine-press"])
        return Program(
            id: UUID(uuidString: "00000000-0000-0000-0000-0000000000AA")!, goal: "Shoulders", exercises: press,
            phases: (0..<blocks).map {
                ProgramPhase(name: "B\($0)", type: .base, weeks: 2, sessionsPerWeek: 2, items: [slot])
            },
            claims: [], sources: [])
    }

    func picks(_ p: Program) -> [Exercise.ID] { p.phases.map { $0.items[0].exerciseID } }

    @Test func eachBlockPicksOneOptionAndChangesFromTheLast() {
        let varied = Variety(seed: 1).apply(to: program(blocks: 4), available: ["dumbbells", "barbell"])
        let chosen = picks(varied)
        #expect(zip(chosen, chosen.dropFirst()).allSatisfy { $0 != $1 })
        #expect(
            varied.phases.allSatisfy { $0.items[0].slot == "dumbbell-press" && $0.items[0].alternatives.count == 3 })
        #expect(varied.phases.allSatisfy { !$0.items[0].alternatives.contains($0.items[0].exerciseID) })
        #expect(Self.item("pike-push-up", or: []).slot == "pike-push-up")
        #expect(Set(chosen).isSubset(of: Set(press.map(\.id))))
    }

    @Test func mainLiftsHoldForThePlan() {
        var p = program(blocks: 4)
        for i in p.phases.indices { p.phases[i].items[0].rotates = false }
        let chosen = picks(Variety(seed: 1).apply(to: p, available: ["dumbbells", "barbell"]))
        #expect(Set(chosen).count == 1)
        let across = Set(
            (0..<20).map { picks(Variety(seed: UInt64($0)).apply(to: p, available: ["dumbbells", "barbell"]))[0] })
        #expect(across.count > 1)
    }

    @Test func aSwapWinsWhereTheEquipmentAllowsAndLeavesOtherPicksAlone() {
        let p = program(blocks: 4)
        let gear: Set<Equipment> = ["dumbbells", "barbell"]
        #expect(
            picks(Variety(seed: 2).apply(to: p, available: gear, swaps: ["dumbbell-press": "pike-push-up"]))
                == Array(repeating: "pike-push-up", count: 4))
        #expect(
            picks(Variety(seed: 2).apply(to: p, available: [], swaps: ["dumbbell-press": "arnold-press"]))
                == Array(repeating: "pike-push-up", count: 4))
        let swapped = Variety(seed: 2).apply(to: p, available: gear, swaps: ["dumbbell-press": "arnold-press"])
        #expect(swapped.phases[0].items[0].alternatives == ["pike-push-up", "landmine-press", "dumbbell-press"])
        #expect(
            picks(Variety(seed: 2).apply(to: p, available: gear, swaps: ["other": "x"]))
                == picks(Variety(seed: 2).apply(to: p, available: gear)))
    }

    @Test func sameSeedSamePlanOtherSeedsVary() {
        let p = program(blocks: 6)
        let a = picks(Variety(seed: 7).apply(to: p, available: ["dumbbells", "barbell"]))
        #expect(a == picks(Variety(seed: 7).apply(to: p, available: ["dumbbells", "barbell"])))
        let others = Set(
            (0..<20).map { picks(Variety(seed: UInt64($0)).apply(to: p, available: ["dumbbells", "barbell"])) })
        #expect(others.count > 1)
    }

    @Test func losingEquipmentForOneSlotLeavesTheOthersAlone() {
        let pull = [Self.exercise("pull-up", needs: ["pull-up-bar"]), Self.exercise("ring-row", needs: ["rings"])]
        let p = Program(
            id: UUID(), goal: "x", exercises: press + pull,
            phases: (0..<4).map {
                ProgramPhase(
                    name: "B\($0)", type: .base, weeks: 2, sessionsPerWeek: 2,
                    items: [
                        Self.item("pull-up", or: ["ring-row"]),
                        Self.item("dumbbell-press", or: ["arnold-press", "pike-push-up", "landmine-press"]),
                    ])
            }, claims: [], sources: [])
        let all: Set<Equipment> = ["dumbbells", "barbell", "pull-up-bar", "rings"]
        for seed in UInt64(0)..<20 {
            let full = Variety(seed: seed).apply(to: p, available: all)
            let less = Variety(seed: seed).apply(to: p, available: all.subtracting(["rings"]))
            #expect(full.phases.map { $0.items[1].exerciseID } == less.phases.map { $0.items[1].exerciseID })
        }
    }

    @Test func prefersWhatTheEquipmentAllows() {
        let chosen = picks(Variety(seed: 3).apply(to: program(blocks: 3), available: ["dumbbells"]))
        #expect(!chosen.contains("landmine-press"))
        let none = picks(Variety(seed: 3).apply(to: program(blocks: 3), available: []))
        #expect(none == ["pike-push-up", "pike-push-up", "pike-push-up"])
    }

    @Test func withNothingThatFitsTheSlotIsLeftAsWritten() {
        let only = Program(
            id: UUID(), goal: "x", exercises: [Self.exercise("ring-dip", needs: ["rings"])],
            phases: [
                ProgramPhase(
                    name: "A", type: .base, weeks: 1, sessionsPerWeek: 1, items: [Self.item("ring-dip", or: [])])
            ],
            claims: [], sources: [])
        #expect(picks(Variety(seed: 1).apply(to: only, available: [])) == ["ring-dip"])
    }

    @Test func seedsComeFromThePlanAndGoal() {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        let goal = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        #expect(Variety(start: start, goal: goal).seed == Variety(start: start, goal: goal).seed)
        #expect(
            Variety(start: start, goal: goal).seed
                != Variety(start: start.addingTimeInterval(7 * 86_400), goal: goal).seed)
    }

    @Test func oldSeedsWithoutAlternativesStillDecode() throws {
        let encoded = try JSONEncoder().encode(Self.item("a", or: []))
        let decoded = try JSONDecoder().decode(Prescription.self, from: encoded)
        #expect(decoded.alternatives.isEmpty && decoded.rotates)
        var dict = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
        dict.removeValue(forKey: "alternatives")
        dict.removeValue(forKey: "rotates")
        let old = try JSONDecoder().decode(Prescription.self, from: JSONSerialization.data(withJSONObject: dict))
        #expect(old.alternatives.isEmpty && old.rotates && old.exerciseID == "a")
    }
}
