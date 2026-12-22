import Testing

@testable import Domain

struct ProgressionTests {
    let strategy = RPEProgression(bodyweightKg: 70)

    func rx(_ load: Load, dose: Dose = .time(.seconds(10)), target: Double = 8) -> Prescription {
        Prescription(exerciseID: "x", sets: 3, dose: dose, load: load, rest: .seconds(180), targetRPE: RPE(target))
    }

    func log(
        _ dose: Dose = .time(.seconds(10)), rpe: Double? = 8, pain: Int? = nil, skipped: Bool = false
    ) -> SetLog {
        SetLog(
            exerciseID: "x", load: .bodyweight, dose: dose, rpe: rpe.map(RPE.init), pain: pain.map(Pain.init),
            skipped: skipped)
    }

    @Test func noLogsHolds() {
        let p = rx(.addedKg(10))
        #expect(strategy.next(after: p, logs: []) == Progression(decision: .hold, prescription: p))
    }

    @Test func onTargetHolds() {
        #expect(strategy.next(after: rx(.addedKg(10)), logs: [log(rpe: 8), log(rpe: 7.5)]).decision == .hold)
    }

    @Test func noRPEHolds() {
        #expect(strategy.next(after: rx(.addedKg(10)), logs: [log(rpe: nil)]).decision == .hold)
    }

    @Test func painOverThresholdFreezes() {
        let p = rx(.addedKg(10))
        let result = strategy.next(after: p, logs: [log(rpe: 6, pain: 4)])
        #expect(result == Progression(decision: .freeze, prescription: p))
        #expect(strategy.next(after: p, logs: [log(rpe: 8, pain: 3)]).decision == .hold)
    }

    @Test func easyIncreasesAddedLoadByPercentOfSystemMass() {
        // (70 + 10) × 2.5% = 2 kg.
        let result = strategy.next(after: rx(.addedKg(10)), logs: [log(rpe: 6.5), log(rpe: 7)])
        #expect(result.decision == .increase && result.prescription.load == .addedKg(12))
    }

    @Test func oneHardSetHolds() {
        // Averages 6.75, over a point below 8, but the last set was past target.
        let logs = [6, 6, 6, 9].map { log(rpe: $0) }
        #expect(strategy.next(after: rx(.addedKg(10)), logs: logs).decision == .hold)
    }

    @Test func unratedSetsDontStopAnIncrease() {
        #expect(strategy.next(after: rx(.addedKg(10)), logs: [log(rpe: nil), log(rpe: 7)]).decision == .increase)
    }

    @Test func hardOrMissedDecreases() {
        // (70 + 10) × 7.5% = 6 kg.
        #expect(strategy.next(after: rx(.addedKg(10)), logs: [log(rpe: 9.5)]).prescription.load == .addedKg(4))
        #expect(strategy.next(after: rx(.addedKg(10)), logs: [log(rpe: 8, skipped: true)]).decision == .decrease)
        #expect(strategy.next(after: rx(.addedKg(10)), logs: [log(.time(.seconds(7)))]).decision == .decrease)
    }

    @Test func edgeLiftProgressesLiftedKg() {
        // Like external weight: 40 × 2.5% = 1 kg up, 40 × 7.5% = 3 kg down; edge unchanged.
        let up = strategy.next(after: rx(.edgeLift(mm: 20, kg: 40)), logs: [log(rpe: 6)])
        #expect(up.prescription.load == .edgeLift(mm: 20, kg: 41))
        let down = strategy.next(after: rx(.edgeLift(mm: 20, kg: 40)), logs: [log(rpe: 10)])
        #expect(down.prescription.load == .edgeLift(mm: 20, kg: 37))
        #expect(
            strategy.next(after: rx(.edgeLift(mm: 20, kg: 0)), logs: [log(rpe: 10)]).prescription.load
                == .edgeLift(mm: 20, kg: 0))
    }

    @Test func externalWeightIgnoresBodyweight() {
        // 40 × 2.5% = 1 kg up; 40 × 7.5% = 3 kg down; never below zero.
        #expect(strategy.next(after: rx(.weight(40)), logs: [log(rpe: 6)]).prescription.load == .weight(41))
        #expect(strategy.next(after: rx(.weight(40)), logs: [log(rpe: 10)]).prescription.load == .weight(37))
        #expect(strategy.next(after: rx(.weight(0)), logs: [log(rpe: 10)]).prescription.load == .weight(0))
    }

    @Test func assistedLoadMovesTowardLessAssistance() {
        let result = RPEProgression().next(after: rx(.addedKg(-20)), logs: [log(rpe: 5)])
        #expect(result.prescription.load == .addedKg(-19.5))
    }

    @Test func edgeWithWeightsChangesAddedKg() {
        let p = rx(.edge(mm: 20, kg: 10))
        #expect(strategy.next(after: p, logs: [log(rpe: 6)]).prescription.load == .edge(mm: 20, kg: 12))
        #expect(strategy.next(after: p, logs: [log(rpe: 10)]).prescription.load == .edge(mm: 20, kg: 4))
    }

    static let hang = Exercise(id: "hang", name: "Hang", regions: [.fingers], demand: .neural, mode: .timed)

    @Test func edgeWithoutWeightsMovesToNextAvailableEdge() {
        let board = Location(id: Fixture.id, name: "Board", equipment: ["hangboard"], edgesMM: [10, 15, 20, 25])
        let s = RPEProgression(bodyweightKg: 70, exercise: Self.hang, variant: Variant(load: .edge), location: board)
        let p = rx(.edge(mm: 20, kg: 0))
        #expect(s.next(after: p, logs: [log(rpe: 6)]).prescription.load == .edge(mm: 15, kg: 0))
        #expect(s.next(after: p, logs: [log(rpe: 10)]).prescription.load == .edge(mm: 25, kg: 0))
    }

    @Test func edgeWithNoSmallerEdgeProgressesTime() {
        let s = RPEProgression(edgesMM: [20], addsWeight: false)
        let result = s.next(
            after: rx(.edge(mm: 20, kg: 0), dose: .time(.seconds(40))), logs: [log(.time(.seconds(40)), rpe: 6)])
        #expect(result.prescription == rx(.edge(mm: 20, kg: 0), dose: .time(.seconds(41))))
    }

    @Test func weightedEdgeVariantAddsKg() {
        let board = Location(id: Fixture.id, name: "Board", equipment: ["hangboard"], edgesMM: [15, 20])
        let s = RPEProgression(
            bodyweightKg: 70, exercise: Self.hang, variant: Variant(load: .weightedEdge), location: board)
        #expect(
            s.next(after: rx(.edge(mm: 20, kg: 10)), logs: [log(rpe: 6)]).prescription.load == .edge(mm: 20, kg: 12))
    }

    @Test func bandProgressesDose() {
        #expect(
            strategy.next(after: rx(.band, dose: .reps(10)), logs: [log(.reps(10), rpe: 6)]).prescription.dose
                == .reps(11))
    }

    @Test func bodyweightProgressesReps() {
        let p = rx(.bodyweight, dose: .reps(8))
        #expect(strategy.next(after: p, logs: [log(.reps(8), rpe: 6)]).prescription.dose == .reps(9))
        #expect(strategy.next(after: p, logs: [log(.reps(6))]).prescription.dose == .reps(7))
        let one = rx(.bodyweight, dose: .reps(1))
        #expect(strategy.next(after: one, logs: [log(.reps(1), rpe: 10)]).prescription.dose == .reps(1))
    }

    @Test func bodyweightProgressesTime() {
        let p = rx(.bodyweight, dose: .time(.seconds(40)))
        #expect(
            strategy.next(after: p, logs: [log(.time(.seconds(40)), rpe: 6)]).prescription.dose == .time(.seconds(41)))
        #expect(
            strategy.next(after: p, logs: [log(.time(.seconds(40)), rpe: 10)]).prescription.dose == .time(.seconds(37)))
        let short = rx(.bodyweight, dose: .time(.seconds(1)))
        #expect(
            strategy.next(after: short, logs: [log(.time(.seconds(1)), rpe: 10)]).prescription.dose
                == .time(.seconds(1)))
    }

    @Test func mismatchedDoseKindIsNotShort() {
        #expect(!RPEProgression.short(.reps(1), of: .time(.seconds(10))))
    }
}
