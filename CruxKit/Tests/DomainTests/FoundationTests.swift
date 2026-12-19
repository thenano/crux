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
    @Test func stepsByKindNeverBelowZeroForWeights() {
        #expect(Load.weight(1).stepped(up: false) == .weight(0) && Load.weight(10).stepped(up: true) == .weight(12.5))
        #expect(Load.edgeLift(mm: 20, kg: 20).stepped(up: false) == .edgeLift(mm: 20, kg: 17.5))
        #expect(Load.addedKg(0).stepped(up: false) == .addedKg(-1))
        #expect(Load.edge(mm: 20, kg: 0).stepped(up: true) == .edge(mm: 20, kg: 1))
        #expect(Load.bodyweight.stepped(up: true) == nil && Load.band.stepped(up: false) == nil)
    }
}
