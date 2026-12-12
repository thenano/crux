import Foundation
import Testing

@testable import Domain

struct CragDayTests {
    func exercise(_ id: String, _ regions: Set<Region>, _ demand: Demand, wall: Bool = false) -> Exercise {
        Exercise(
            id: id, name: id, regions: regions, demand: demand, mode: .reps,
            variants: [Variant(equipment: wall ? ["bouldering-wall"] : [], load: .bodyweight)])
    }

    func rx(_ id: String, sets: Int) -> Prescription {
        Prescription(
            exerciseID: id, sets: sets, dose: .reps(5), load: .bodyweight, rest: .seconds(60), targetRPE: RPE(8))
    }

    @Test func keepsMobilityPrehabAndOneLightFingersDrill() {
        let library = [
            "hang": exercise("hang", [.fingers], .neural), "lift": exercise("lift", [.fingers], .strength),
            "pull": exercise("pull", [.pull], .strength), "hips": exercise("hips", [.hips], .mobility),
            "cuff": exercise("cuff", [.shoulders], .rehab), "limit": exercise("limit", [.fingers], .power, wall: true),
        ]
        let items = ["limit", "hang", "pull", "lift", "hips", "cuff", "gone"].map { rx($0, sets: 4) }
        let warm = CragDay.warmUp(items, library: library)
        #expect(warm.map(\.exerciseID) == ["hang", "hips", "cuff"] && warm.allSatisfy { $0.sets == 2 })
        #expect(CragDay.warmUp([rx("hips", sets: 1)], library: library)[0].sets == 1)
    }
}
