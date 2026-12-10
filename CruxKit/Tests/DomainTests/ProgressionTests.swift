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
        let p = rx(.kg(10))
        #expect(strategy.next(after: p, logs: []) == Progression(decision: .hold, prescription: p))
    }

    @Test func onTargetHolds() {
        #expect(strategy.next(after: rx(.kg(10)), logs: [log(rpe: 8), log(rpe: 7.5)]).decision == .hold)
    }

    @Test func noRPEHolds() {
        #expect(strategy.next(after: rx(.kg(10)), logs: [log(rpe: nil)]).decision == .hold)
    }

    @Test func painOverThresholdFreezes() {
        let p = rx(.kg(10))
        let result = strategy.next(after: p, logs: [log(rpe: 6, pain: 4)])
        #expect(result == Progression(decision: .freeze, prescription: p))
        #expect(strategy.next(after: p, logs: [log(rpe: 8, pain: 3)]).decision == .hold)
    }

    @Test func easyIncreasesAddedLoadByPercentOfSystemMass() {
        // (70 + 10) × 2.5% = 2 kg.
        let result = strategy.next(after: rx(.kg(10)), logs: [log(rpe: 6.5), log(rpe: 7)])
        #expect(result.decision == .increase && result.prescription.load == .kg(12))
    }

    @Test func hardOrMissedDecreases() {
        // (70 + 10) × 7.5% = 6 kg.
        #expect(strategy.next(after: rx(.kg(10)), logs: [log(rpe: 9.5)]).prescription.load == .kg(4))
        #expect(strategy.next(after: rx(.kg(10)), logs: [log(rpe: 8, skipped: true)]).decision == .decrease)
        #expect(strategy.next(after: rx(.kg(10)), logs: [log(.time(.seconds(7)))]).decision == .decrease)
    }

    @Test func assistedLoadMovesTowardLessAssistance() {
        let result = RPEProgression().next(after: rx(.kg(-20)), logs: [log(rpe: 5)])
        #expect(result.prescription.load == .kg(-19.5))
    }

    @Test func edgeShrinksByOneAndGrowsByPercent() {
        #expect(strategy.next(after: rx(.edgeMM(20)), logs: [log(rpe: 6)]).prescription.load == .edgeMM(19))
        #expect(strategy.next(after: rx(.edgeMM(1)), logs: [log(rpe: 6)]).prescription.load == .edgeMM(1))
        #expect(strategy.next(after: rx(.edgeMM(20)), logs: [log(rpe: 10)]).prescription.load == .edgeMM(22))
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
