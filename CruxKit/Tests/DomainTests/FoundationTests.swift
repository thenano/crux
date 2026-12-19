import Domain
import Testing

struct FoundationTests {
    @Test func wordsSplitLowerAndStem() {
        #expect("Max Hangs, 20mm".words() == ["max", "hangs", "20mm"])
        #expect("Max Hangs on bars".words(stemmed: true) == ["max", "hang", "on", "bar"])
        #expect("O’Brien's".words() == ["obriens"])
    }

    @Test func outermostJSONObjectIgnoresChatter() {
        #expect("Sure:\n```json\n{\"a\": {}}\n```".outermostJSONObject == "{\"a\": {}}")
        #expect("no json".outermostJSONObject == nil)
        #expect("} {".outermostJSONObject == nil)
    }

    @Test func jaccardIsSharedOverCombined() {
        #expect(Set([1, 2]).jaccard([2, 3]) == 1.0 / 3.0)
        #expect(Set<Int>().jaccard([]) == 0)
    }

    @Test func toggleAddsOrRemoves() {
        var set: Set = [1]
        set.toggle(2)
        set.toggle(1)
        #expect(set == [2])
    }

    @Test func uniquedKeepsFirstSeenOrder() {
        #expect([3, 1, 3, 2, 1].uniqued() == [3, 1, 2])
    }
}

struct LoadStepTests {
    @Test func stepsByTheGivenKgNeverBelowZeroForWeights() {
        #expect(Load.weight(1).stepped(up: false, by: 2.5) == .weight(0))
        #expect(Load.weight(10).stepped(up: true, by: 1) == .weight(11))
        #expect(Load.edgeLift(mm: 20, kg: 20).stepped(up: false, by: 2.5) == .edgeLift(mm: 20, kg: 17.5))
        #expect(Load.addedKg(0).stepped(up: false, by: 1) == .addedKg(-1))
        #expect(Load.edge(mm: 20, kg: 0).stepped(up: true, by: 1) == .edge(mm: 20, kg: 1))
        #expect(Load.bodyweight.stepped(up: true, by: 1) == nil && !Load.band.adjustable && Load.weight(0).adjustable)
    }

    @Test func liftedKgAndLifting() {
        #expect(Load.weight(8).liftedKg == 8 && Load.edgeLift(mm: 20, kg: 5).liftedKg == 5)
        #expect(Load.addedKg(5).liftedKg == nil)
        #expect(
            Load.weight(8).lifting(-2) == .weight(0)
                && Load.edgeLift(mm: 20, kg: 5).lifting(7) == .edgeLift(mm: 20, kg: 7))
        #expect(Load.band.lifting(7) == .band)
        #expect(Load.rounded(23.4, to: 2.5) == 22.5)
    }

    @Test func stepsFollowTheKit() {
        #expect(Variant(equipment: ["dumbbell"], load: .weight).stepKg == 1)
        #expect(Variant(equipment: ["bench", "barbell"], load: .weight).stepKg == 2.5)
        #expect(Variant(equipment: ["kettlebell"], load: .weight).stepKg == 4)
        #expect(Variant(equipment: ["kettlebell", "box"], load: .weight).stepKg == 1)
    }

    @Test func increasesFollowTheRegion() {
        let e = { (regions: Set<Region>) in
            Exercise(id: "x", name: "X", regions: regions, demand: .strength, mode: .reps).increase
        }
        #expect(
            e([.legs]) == 0.10 && e([.hips, .core]) == 0.10 && e([.push]) == 0.05 && e([.fingers, .pull]) == 0.025)
    }
}
