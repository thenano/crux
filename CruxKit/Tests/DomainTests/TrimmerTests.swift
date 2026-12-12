import Foundation
import Testing

@testable import Domain

struct TrimmerTests {
    func rx(_ id: String, _ sets: Int) -> Prescription {
        Prescription(
            exerciseID: id, sets: sets, dose: .reps(5), load: .bodyweight, rest: .seconds(60), targetRPE: RPE(8))
    }

    @Test func dropsSetsFromTheBiggestLaterExerciseFirst() {
        let items = [rx("a", 4), rx("b", 4), rx("c", 2)]
        let total = { (items: [Prescription]) in items.map(\.sets).reduce(0, +) }
        #expect(Trimmer.trim(items) { total($0) <= 8 }.map(\.sets) == [3, 3, 2])
        #expect(Trimmer.trim(items) { _ in false }.map(\.sets) == [1, 1, 1])
        #expect(Trimmer.trim([]) { _ in false }.isEmpty)
        #expect(Trimmer.trim(items) { _ in true } == items)
    }
}
