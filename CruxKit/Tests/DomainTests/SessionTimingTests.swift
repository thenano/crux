import Testing

@testable import Domain

struct SessionTimingTests {
    let timing = SessionTiming()
    let lift = Exercise(id: "lift", name: "Lift", regions: [.fingers], demand: .strength, mode: .timed, sided: true)

    func item(sets: Int = 2, dose: Dose = .reps(10), load: Load = .bodyweight) -> Prescription {
        Prescription(exerciseID: "x", sets: sets, dose: dose, load: load, rest: .seconds(50), targetRPE: RPE(7))
    }

    @Test func workIsTimeOrRepsAtThreeSeconds() {
        #expect(timing.work(.reps(10)) == .seconds(30) && timing.work(.time(.seconds(7))) == .seconds(7))
    }

    @Test func lengthCountsEverySetsWorkAndRest() {
        // 2 × (30 s + 50 s).
        #expect(timing.length(of: item(), exercise: nil) == .seconds(160))
    }

    @Test func sidedAndOneHandedWorkCountsTwice() {
        // 2 × (2 × 30 s + 10 s switch + 50 s).
        #expect(timing.length(of: item(), exercise: lift) == .seconds(240))
        #expect(timing.length(of: item(load: .edgeLift(mm: 20, kg: 20)), exercise: nil) == .seconds(240))
    }
}
