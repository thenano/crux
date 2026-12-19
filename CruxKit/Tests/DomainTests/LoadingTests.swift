import Foundation
import Testing

@testable import Domain

struct LoadingTests {
    let board = Location(id: Fixture.id, name: "Gym", equipment: ["hangboard"])
    let weighted = Variant(equipment: ["hangboard"], load: .weightedEdge)

    func hang(_ dose: Dose = .time(.seconds(10)), kg: Double = 0, rpe: Double = 8) -> Prescription {
        Prescription(
            exerciseID: "hang", sets: 3, dose: dose, load: .edge(mm: 20, kg: kg), rest: .seconds(180),
            targetRPE: RPE(rpe))
    }

    func set(_ load: Load, rpe: Double?, done: Dose = .time(.seconds(10)), target: Dose? = .time(.seconds(10)))
        -> SetLog
    {
        SetLog(exerciseID: "hang", load: load, dose: done, rpe: rpe.map(RPE.init), target: target)
    }

    @Test func shareFollowsTargetRPEWithinBounds() {
        #expect(Loading.share(RPE(10)) == 1)
        #expect(abs(Loading.share(RPE(8)) - 0.9) < 0.0001)
        #expect(Loading.share(RPE(2)) == 0.7)
    }

    @Test func firstHangScalesTheMaxTestOnSystemMass() {
        let loading = Loading(bodyweightKg: 70, hangMaxKg: 20)
        #expect(loading.load(hang(), variant: weighted, location: board).load == .edge(mm: 20, kg: 11))
        let light = Loading(bodyweightKg: 70, hangMaxKg: -10)
        #expect(light.load(hang(), variant: weighted, location: board).load == .edge(mm: 20, kg: 0))
    }

    @Test func withoutTheTestOrWeightsTheProgramLoadStays() {
        let plain = Variant(equipment: ["hangboard"], load: .edge)
        #expect(
            Loading(hangMaxKg: 20).load(hang(kg: 2), variant: weighted, location: board).load == .edge(mm: 20, kg: 2))
        #expect(
            Loading(bodyweightKg: 70, hangMaxKg: 20).load(hang(kg: 2), variant: plain, location: board).load
                == .edge(mm: 20, kg: 2))
        #expect(
            Loading(bodyweightKg: 70, hangMaxKg: 20).load(
                hang(.time(.seconds(30)), kg: 2), variant: weighted, location: board
            )
            .load == .edge(mm: 20, kg: 2))
    }

    @Test func liftsScaleTheLiftTest() {
        let lift = Variant(equipment: ["lifting-edge"], load: .edgeLift)
        let edge = Location(id: Fixture.id, name: "Home", equipment: ["lifting-edge"])
        #expect(
            Loading(liftMaxKg: 40).load(hang(.reps(5)), variant: lift, location: edge).load == .edgeLift(mm: 20, kg: 36)
        )
        #expect(Loading().load(hang(.reps(5)), variant: lift, location: edge).load == .edgeLift(mm: 20, kg: 0))
    }

    @Test func onlyShortHoldsAndFewRepsScaleFromTheTest() {
        #expect(Loading.tested(.time(.seconds(15))) && Loading.tested(.reps(5)))
        #expect(!Loading.tested(.time(.seconds(16))) && !Loading.tested(.reps(6)))
        #expect(!Loading.tested(.intervals(reps: 6, on: .seconds(7), off: .seconds(3))))
    }

    @Test func easySetsRaiseTheLastLoad() {
        let last = Loading.Last(sets: [set(.edge(mm: 20, kg: 11), rpe: 6)], mayIncrease: true)
        let loading = Loading(bodyweightKg: 70, last: ["hang": last])
        #expect(loading.load(hang(), variant: weighted, location: board).load == .edge(mm: 20, kg: 13))
    }

    @Test func easedSessionsHoldButCanStillLower() {
        let easy = Loading(
            bodyweightKg: 70,
            last: ["hang": Loading.Last(sets: [set(.edge(mm: 20, kg: 11), rpe: 6)], mayIncrease: false)])
        #expect(easy.load(hang(), variant: weighted, location: board).load == .edge(mm: 20, kg: 11))
        let hard = Loading(
            bodyweightKg: 70,
            last: ["hang": Loading.Last(sets: [set(.edge(mm: 20, kg: 11), rpe: 10)], mayIncrease: false)])
        #expect(hard.load(hang(), variant: weighted, location: board).load == .edge(mm: 20, kg: 5))
    }

    @Test func doseProgressionCarriesOnlyWhileTheDoseIsUnchanged() {
        let plain = Variant(equipment: ["hangboard"], load: .edge)
        let last = Loading.Last(sets: [set(.edge(mm: 20, kg: 0), rpe: 6)], mayIncrease: true)
        let loading = Loading(last: ["hang": last])
        #expect(loading.load(hang(), variant: plain, location: board).dose == .time(.seconds(11)))
        #expect(loading.load(hang(.time(.seconds(7))), variant: plain, location: board).dose == .time(.seconds(7)))
        let old = Loading(last: [
            "hang": Loading.Last(sets: [set(.edge(mm: 20, kg: 0), rpe: 6, target: nil)], mayIncrease: true)
        ])
        #expect(old.load(hang(), variant: plain, location: board).dose == .time(.seconds(11)))
    }

    @Test func anotherKindOfLoadStartsAgain() {
        let last = Loading.Last(sets: [set(.edgeLift(mm: 20, kg: 30), rpe: 6)], mayIncrease: true)
        let loading = Loading(bodyweightKg: 70, hangMaxKg: 20, last: ["hang": last])
        #expect(loading.load(hang(), variant: weighted, location: board).load == .edge(mm: 20, kg: 11))
        #expect(Loading.same(.band, .band) && !Loading.same(.band, .bodyweight))
    }

    @Test func lastKeepsTheNewestSessionsDoneSets() {
        let old = SessionLog(
            id: UUID(), sessionID: UUID(), date: .distantPast, sets: [set(.edge(mm: 20, kg: 5), rpe: 7)])
        var skipped = set(.edge(mm: 20, kg: 9), rpe: nil)
        skipped.skipped = true
        let new = SessionLog(
            id: UUID(), sessionID: UUID(), date: .now, sets: [set(.edge(mm: 20, kg: 8), rpe: 7), skipped],
            readiness: .weak)
        let last = Loading.last(in: [new, old]) { $0.readiness != .weak }
        #expect(last["hang"] == Loading.Last(sets: [set(.edge(mm: 20, kg: 8), rpe: 7)], mayIncrease: false))
    }

    @Test func weakDeloadAndRampInSessionsMayNotRaise() {
        let calendar = Calendar(identifier: .gregorian)
        let start = Date(timeIntervalSinceReferenceDate: 0)
        let week = Week(sessions: [])
        let plan = Plan(
            start: start,
            blocks: [
                Block(name: "Base", type: .base, weeks: [week, week, week, week]),
                Block(name: "Deload", type: .deload, deload: true, weeks: [week]),
            ])
        let log = { (weeks: Int, readiness: Readiness?) in
            SessionLog(
                id: UUID(), sessionID: UUID(), date: calendar.adding(days: weeks * 7, to: start), sets: [],
                readiness: readiness)
        }
        let may = { (log: SessionLog, detrained: Bool) in
            Loading.mayIncrease(after: log, in: plan, detrained: detrained, calendar: calendar)
        }
        #expect(may(log(3, nil), false) && may(log(3, nil), true))
        #expect(!may(log(3, .weak), false))
        #expect(!may(log(4, nil), false))
        #expect(!may(log(0, .normal), true) && may(log(0, .normal), false))
        #expect(may(log(9, nil), false))
    }
}
