import Foundation
import Testing

@testable import Domain

struct CragDayTests {
    func rx(_ id: String, care: Bool = false) -> Prescription {
        var item = Prescription(
            exerciseID: id, sets: 4, dose: .reps(5), load: .bodyweight, rest: .seconds(60), targetRPE: RPE(8))
        item.care = care
        return item
    }

    @Test func aFixedWarmUpFromTheCragsKitPlusCareWork() {
        let items = [rx("limit"), rx("plank"), rx("knee", care: true)]
        let ids = { (kit: Set<Equipment>, fingers: Bool) in
            CragDay.warmUp(items, equipment: kit, fingers: fingers).map(\.exerciseID)
        }
        #expect(
            ids(["band", "portable-hangboard"], true) == [
                "knee", "crag-arm-circles", "crag-leg-swings", "crag-band-pull-apart", "crag-band-external-rotation",
                "crag-warm-up-hangs",
            ])
        #expect(ids(["rope"], true) == ["knee", "crag-arm-circles", "crag-leg-swings"])
        #expect(ids(["lifting-edge"], false) == ["knee", "crag-arm-circles", "crag-leg-swings"])
        #expect(ids(["lifting-edge"], true).last == "crag-warm-up-hangs")
        #expect(CragDay.template.allSatisfy { CragDay.library[$0.exerciseID] != nil && $0.targetRPE <= RPE(6) })
        // Warm-up, not rehab: no exercise is marked as care work.
        #expect(CragDay.exercises.allSatisfy { $0.demand != .rehab })
    }
}
