import Foundation
import Testing

@testable import Domain

struct FingerGateTests {
    func exercise(_ demand: Demand, _ regions: Set<Region> = [.fingers], equipment: Set<Equipment>) -> Exercise {
        Exercise(
            id: "x", name: "x", regions: regions, demand: demand, mode: .timed,
            variants: [Variant(equipment: equipment, load: .bodyweight)])
    }

    @Test func onlyHardIsolatedFingerWorkIsHeld() {
        let spec = Specification<Exercise>.isolatesFingers
        #expect(spec.isSatisfied(by: exercise(.strength, equipment: ["hangboard"])))
        #expect(spec.isSatisfied(by: exercise(.power, equipment: ["campus-board"])))
        #expect(!spec.isSatisfied(by: exercise(.rehab, equipment: ["hangboard"])))
        #expect(!spec.isSatisfied(by: exercise(.endurance, equipment: ["hangboard"])))
        #expect(!spec.isSatisfied(by: exercise(.power, equipment: ["bouldering-wall"])))
        #expect(!spec.isSatisfied(by: exercise(.strength, [.pull], equipment: ["hangboard"])))
    }

    @Test func newClimbersAndUnder18sAreGated() {
        var p = Profile(
            ageBand: .adult, experience: .intermediate, grades: [], days: [], minutesPerSession: 60, locations: [])
        #expect(p.fingerGate == nil)
        p.experience = .new
        #expect(p.fingerGate == .newClimber)
        p.ageBand = .under18
        #expect(p.fingerGate == .growing)
    }
}
