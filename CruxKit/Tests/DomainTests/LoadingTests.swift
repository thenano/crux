import Foundation
import Testing

@testable import Domain

struct LoadingTests {
    let gym = Location(id: Fixture.id, name: "Gym", equipment: ["hangboard", "weight-belt", "dumbbells"])
    let press = Exercise(
        id: "press", name: "Press", regions: [.push], demand: .strength, mode: .reps,
        variants: [Variant(equipment: ["dumbbells"], load: .weight)])
    let hang = Exercise(
        id: "hang", name: "Hang", regions: [.fingers], demand: .neural, mode: .timed,
        variants: [
            Variant(equipment: ["hangboard", "weight-belt"], load: .weightedEdge),
            Variant(equipment: ["hangboard"], load: .edge),
        ])

    func rx(_ id: String = "press", _ load: Load = .weight(16), dose: Dose = .reps(10)) -> Prescription {
        Prescription(exerciseID: id, sets: 3, dose: dose, load: load, rest: .seconds(90), targetRPE: RPE(8))
    }

    func set(
        _ load: Load, rpe: Double? = 6, dose: Dose = .reps(10), planned: Planned? = nil, skipped: Bool = false,
        id: String = "press"
    ) -> SetLog {
        SetLog(
            exerciseID: id, load: load, dose: dose, rpe: rpe.map(RPE.init), skipped: skipped, target: dose,
            planned: planned ?? Planned(dose: .reps(10), load: .weight(16)))
    }

    func loading(_ sets: [SetLog], mayIncrease: Bool = true, id: String = "press") -> Loading {
        Loading(bodyweightKg: 70, last: [id: Loading.Last(sets: sets, mayIncrease: mayIncrease)])
    }

    func load(_ loading: Loading, _ item: Prescription? = nil, exercise: Exercise? = nil, at: Location? = nil)
        -> Prescription
    {
        let exercise = exercise ?? press
        let place = at ?? gym
        return loading.load(
            item ?? rx(), exercise: exercise, variant: exercise.variant(with: place.available)!, location: place)
    }

    @Test func theFirstTimeIsTheProgramsLoadAndItIsRecordedAsPlanned() {
        let first = load(Loading())
        #expect(first.load == .weight(16) && first.planned == Planned(dose: .reps(10), load: .weight(16)))
    }

    @Test func easySetsRaiseTheLoggedLoadAndKeepRaisingIt() {
        #expect(load(loading([set(.weight(20))])).load == .weight(21))
        #expect(load(loading([set(.weight(21))])).load == .weight(22))
    }

    @Test func doseProgressionKeepsClimbing() {
        let pushUp = Exercise(id: "push", name: "Push-up", regions: [.push], demand: .strength, mode: .reps)
        let item = rx("push", .bodyweight, dose: .reps(8))
        let planned = Planned(dose: .reps(8), load: .bodyweight)
        let first = load(
            loading([set(.bodyweight, dose: .reps(8), planned: planned, id: "push")], id: "push"), item,
            exercise: pushUp)
        #expect(first.dose == .reps(9))
        let second = load(
            loading([set(.bodyweight, dose: .reps(9), planned: planned, id: "push")], id: "push"), item,
            exercise: pushUp)
        #expect(second.dose == .reps(10))
    }

    @Test func skippedSetsCountAsMissed() {
        let sets = [set(.weight(20)), set(.weight(20), rpe: nil, skipped: true)]
        #expect(load(loading(sets)).load == .weight(18))
        #expect(load(loading([set(.weight(20), rpe: nil, skipped: true)])).load == .weight(18))
    }

    @Test func theLastDoneSetsLoadCountsAfterACorrection() {
        #expect(load(loading([set(.weight(16), rpe: 8), set(.weight(20), rpe: 8)])).load == .weight(20))
    }

    @Test func easedSessionsHoldButCanStillLower() {
        #expect(load(loading([set(.weight(20))], mayIncrease: false)).load == .weight(20))
        #expect(load(loading([set(.weight(20), rpe: 10)], mayIncrease: false)).load == .weight(18))
    }

    @Test func aNewBlockSetsTheLoadFromTheOneRepMax() {
        let block = rx(dose: .reps(4))
        let heavier = load(
            loading([set(.weight(20))]),
            Prescription(
                exerciseID: "press", sets: 3, dose: .reps(4), load: .weight(24), rest: .seconds(90), targetRPE: RPE(8)))
        #expect(heavier.load == .weight(24) && heavier.dose == .reps(4))
        #expect(load(loading([set(.weight(20))]), block).load == .weight(24))
        let old = SetLog(exerciseID: "press", load: .weight(20), dose: .reps(10), rpe: RPE(6), target: .reps(10))
        #expect(load(loading([old]), block).load == .weight(24))
        #expect(load(loading([old])).load == .weight(21))
    }

    @Test func carryUsesTheOneRepMaxForRepsElseTheOffset() {
        let carry = { (item: Load, dose: Dose, was: Load, wasDose: Dose, did: Load) in
            Loading.carry(
                Prescription(exerciseID: "x", sets: 1, dose: dose, load: item, rest: .zero, targetRPE: RPE(8)),
                from: Planned(dose: wasDose, load: was),
                done: SetLog(exerciseID: "x", load: did, dose: wasDose, rpe: RPE(8)), logged: did)
        }
        let ten = Dose.reps(10)
        let hold = Dose.time(.seconds(10))
        #expect(carry(.weight(24), .reps(4), .weight(16), ten, .weight(20)) == .weight(20 * 1.4 / 1.2))
        #expect(
            carry(.edgeLift(mm: 20, kg: 30), hold, .edgeLift(mm: 20, kg: 20), hold, .edgeLift(mm: 20, kg: 25))
                == .edgeLift(mm: 20, kg: 37.5))
        #expect(carry(.weight(10), hold, .weight(0), hold, .weight(4)) == .weight(14))
        #expect(carry(.addedKg(5), ten, .addedKg(0), .reps(5), .addedKg(3)) == .addedKg(8))
        #expect(
            carry(.edge(mm: 15, kg: 0), hold, .edge(mm: 20, kg: 0), hold, .edge(mm: 20, kg: -5))
                == .edge(mm: 15, kg: -5))
        #expect(carry(.band, ten, .band, .reps(5), .band) == .band)
        #expect(Loading.rounded(.edgeLift(mm: 20, kg: 23.4), to: 2.5) == .edgeLift(mm: 20, kg: 22.5))
        #expect(
            Loading.rounded(.addedKg(2.4), to: 1) == .addedKg(2)
                && Loading.rounded(.edge(mm: 20, kg: 1.6), to: 1) == .edge(mm: 20, kg: 2))
        #expect(Loading.rounded(.band, to: 1) == .band)
        let unrated = Loading.carry(
            Prescription(exerciseID: "x", sets: 1, dose: .reps(10), load: .weight(9), rest: .zero, targetRPE: RPE(8)),
            from: Planned(dose: .reps(10), load: .weight(8)),
            done: SetLog(exerciseID: "x", load: .weight(8), dose: .reps(10)),
            logged: .weight(8))
        #expect(unrated == .weight(8))
    }

    @Test func noAddedKgWhereThereAreNoWeights() {
        let board = Location(id: Fixture.id, name: "Home", equipment: ["hangboard"])
        let planned = Planned(dose: .time(.seconds(10)), load: .edge(mm: 20, kg: 0))
        let sets = [set(.edge(mm: 20, kg: 10), rpe: 8, dose: .time(.seconds(10)), planned: planned, id: "hang")]
        let item = rx("hang", .edge(mm: 20, kg: 0), dose: .time(.seconds(10)))
        #expect(load(loading(sets, id: "hang"), item, exercise: hang, at: board).load == .edge(mm: 20, kg: 0))
        #expect(load(loading(sets, id: "hang"), item, exercise: hang).load == .edge(mm: 20, kg: 10))
        #expect(Loading.held(.edge(mm: 20, kg: -5), by: hang.variants[1]) == .edge(mm: 20, kg: -5))
    }

    @Test func rehabAndMobilityKeepTheProgramsDose() {
        let rehab = Exercise(
            id: "press", name: "Rehab press", regions: [.push], demand: .rehab, mode: .reps,
            variants: [Variant(equipment: ["dumbbells"], load: .weight)])
        #expect(load(loading([set(.weight(20))]), exercise: rehab).load == .weight(16))
    }

    @Test func aSessionWithoutWeightsKeepsTheEarlierAddedKg() {
        let item = rx("hang", .edge(mm: 20, kg: 10), dose: .time(.seconds(10)))
        let done = { (day: Double, kg: Double, variant: LoadKind?) in
            var set = SetLog(
                exerciseID: "hang", load: .edge(mm: 20, kg: kg), dose: item.dose, rpe: RPE(8),
                target: item.dose, planned: Planned(dose: item.dose, load: item.load))
            set.variant = variant
            return SessionLog(
                id: UUID(), sessionID: UUID(), date: Date(timeIntervalSinceReferenceDate: day), sets: [set])
        }
        let bare = Location(id: UUID(), name: "Home", equipment: ["hangboard"])
        let last = Loading.last(in: [done(3, 0, .edge), done(2, 14, .weightedEdge), done(1, 12, .weightedEdge)]) { _ in
            true
        }
        #expect(last["hang"]?.others.count == 1)
        #expect(load(Loading(last: last), item, exercise: hang).load == .edge(mm: 20, kg: 14))
        #expect(load(Loading(last: last), item, exercise: hang, at: bare).load == .edge(mm: 20, kg: 0))
        let kinds: [(Load, Set<LoadKind>)] = [
            (.bodyweight, [.bodyweight]), (.addedKg(1), [.addedKg]), (.weight(1), [.weight]),
            (.edge(mm: 20, kg: 0), [.edge, .weightedEdge]), (.band, [.band]), (.edgeLift(mm: 20, kg: 1), [.edgeLift]),
        ]
        for (load, kind) in kinds { #expect(Loading.Last(sets: [set(load)], mayIncrease: true).kinds == kind) }
        #expect(Loading.Last(sets: [], mayIncrease: true).kinds.isEmpty)
    }

    @Test func anotherKindOfLoadStartsFromTheProgram() {
        #expect(load(loading([set(.band)])).load == .weight(16))
        #expect(Loading.same(.band, .band) && !Loading.same(.band, .bodyweight))
    }

    @Test func lastKeepsTheNewestSessionsSetsSkippedIncluded() {
        let old = SessionLog(id: UUID(), sessionID: UUID(), date: .distantPast, sets: [set(.weight(5))])
        let skipped = set(.weight(20), rpe: nil, skipped: true)
        let new = SessionLog(
            id: UUID(), sessionID: UUID(), date: .now, sets: [set(.weight(20)), skipped], readiness: .weak)
        let last = Loading.last(in: [new, old]) { $0.readiness != .weak }
        #expect(last["press"] == Loading.Last(sets: [set(.weight(20)), skipped], mayIncrease: false))
    }

    @Test func weakDeloadRampInAndEarlierPlanSessionsMayNotRaise() {
        let calendar = Calendar(identifier: .gregorian)
        let start = Date(timeIntervalSinceReferenceDate: 0)
        let week = Week(sessions: [])
        let plan = Plan(
            start: start,
            blocks: [
                Block(name: "Base", type: .base, weeks: [week, week, week, week]),
                Block(name: "Deload", type: .deload, deload: true, weeks: [week]),
            ])
        let log = { (days: Int, readiness: Readiness?) in
            SessionLog(
                id: UUID(), sessionID: UUID(), date: calendar.adding(days: days, to: start), sets: [],
                readiness: readiness)
        }
        let may = { (log: SessionLog, detrained: Bool) in
            Loading.mayIncrease(after: log, in: plan, detrained: detrained, calendar: calendar)
        }
        #expect(may(log(21, nil), false) && may(log(21, nil), true))
        #expect(!may(log(21, .weak), false))
        #expect(!may(log(28, nil), false))
        #expect(!may(log(0, .normal), true) && may(log(0, .normal), false))
        #expect(!may(log(-3, nil), false))
        #expect(may(log(63, nil), false))
    }
}
