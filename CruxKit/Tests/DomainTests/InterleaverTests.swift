import Testing

@testable import Domain

struct InterleaverTests {
    static let hang = Fixture.maxHang  // neural, fingers, sided
    static let pushUp = Fixture.pushUp  // strength, push + core
    static let hips = Exercise(id: "hips", name: "Hip opener", regions: [.hips], demand: .mobility, mode: .timed)
    static let dip = Exercise(id: "dip", name: "Dip", regions: [.push], demand: .strength, mode: .reps)
    static let row = Exercise(id: "row", name: "Row", regions: [.pull], demand: .strength, mode: .reps)
    static let split = Exercise(
        id: "split", name: "Split squat", regions: [.legs], demand: .strength, mode: .reps, sided: true
    )
    static let library = Dictionary(uniqueKeysWithValues: [hang, pushUp, hips, dip, row, split].map { ($0.id, $0) })

    let interleaver = Interleaver()

    func rx(_ e: Exercise, sets: Int, dose: Dose = .reps(10), rest: Duration = .seconds(120)) -> Prescription {
        Prescription(exerciseID: e.id, sets: sets, dose: dose, load: .bodyweight, rest: rest, targetRPE: RPE(8))
    }

    func trace(_ steps: [Step]) -> [String] {
        steps.map { "\($0.exerciseID)\($0.set)\($0.side == .both ? "" : $0.side.rawValue.prefix(1))" }
    }

    @Test func throwsOnUnknownExercise() {
        let item = Prescription(
            exerciseID: "nope", sets: 1, dose: .reps(1), load: .bodyweight, rest: .zero, targetRPE: RPE(5)
        )
        #expect(throws: InterleaverError.unknownExercise("nope")) {
            try interleaver.steps(for: [item], library: Self.library)
        }
    }

    @Test func neuralGoesFirstAndTakesOnlyMobilityOrAntagonists() throws {
        let items = [
            rx(Self.row, sets: 1), rx(Self.pushUp, sets: 1), rx(Self.hips, sets: 2, dose: .time(.seconds(30))),
            rx(Self.dip, sets: 2), rx(Self.hang, sets: 2, dose: .time(.seconds(10)), rest: .seconds(180)),
        ]
        let steps = try interleaver.steps(for: items, library: Self.library)
        // Hang windows (180s) take hips (45s) and dip (45s, antagonist); push-up (push + core) is not allowed.
        #expect(
            trace(steps) == [
                "max-hang1l", "max-hang1r", "hips1", "dip1", "max-hang2l", "max-hang2r", "hips2", "dip2", "row1",
                "push-up1",
            ]
        )
        #expect(steps[1].recovery == .seconds(180) && steps[0].recovery == .seconds(10))
        #expect(steps[2].fills == "max-hang" && steps[2].recovery == nil)
    }

    @Test func fillerMustFitRemainingRest() throws {
        // Row window 60s: push-up costs 45s, a second 45s filler doesn't fit.
        let items = [rx(Self.row, sets: 1, rest: .seconds(60)), rx(Self.pushUp, sets: 1), rx(Self.split, sets: 1)]
        let steps = try interleaver.steps(for: items, library: Self.library)
        #expect(trace(steps) == ["row1", "push-up1", "split1l", "split1r"])
        #expect(steps[2].fills == nil && steps[3].recovery == .seconds(120))
    }

    @Test func edgeLiftIsOneHandAtATime() throws {
        var item = rx(Self.row, sets: 1, dose: .time(.seconds(10)))
        item.load = .edgeLift(mm: 20, kg: 30)
        #expect(trace(try interleaver.steps(for: [item], library: Self.library)) == ["row1l", "row1r"])
        #expect(Load.edgeLift(mm: 20, kg: 30).isOneHanded && !Load.edge(mm: 20, kg: 0).isOneHanded)
    }

    @Test func sidedFillerCostsBothSidesAndTheSwitch() throws {
        // Split squat: (30s + 15s) × 2 + 10s switch = 100s fits 100s exactly.
        let items = [rx(Self.row, sets: 1, rest: .seconds(100)), rx(Self.split, sets: 1)]
        let steps = try interleaver.steps(for: items, library: Self.library)
        #expect(trace(steps) == ["row1", "split1l", "split1r"])
        #expect(steps.dropFirst().allSatisfy { $0.fills == "row" })
        #expect(steps[1].recovery == .seconds(10) && steps[2].recovery == nil)
        let tight = [rx(Self.row, sets: 1, rest: .seconds(99)), rx(Self.split, sets: 1)]
        #expect(try interleaver.steps(for: tight, library: Self.library).allSatisfy { $0.fills == nil })
    }

    @Test func leftoverFillerSetsBecomeTheirOwnMain() throws {
        let items = [rx(Self.row, sets: 1), rx(Self.pushUp, sets: 3)]
        let steps = try interleaver.steps(for: items, library: Self.library)
        #expect(trace(steps) == ["row1", "push-up1", "push-up2", "push-up3"])
        #expect(steps[2].recovery == .seconds(120) && steps[2].fills == nil)
    }

    @Test func overlappingRegionsNeverPair() throws {
        let items = [rx(Self.pushUp, sets: 2), rx(Self.dip, sets: 1)]
        let steps = try interleaver.steps(for: items, library: Self.library)
        #expect(trace(steps) == ["push-up1", "push-up2", "dip1"])
    }

    @Test func antagonistsOfUnmappedRegionsAreEmpty() {
        #expect(Interleaver.antagonists(of: [.core, .fingers]) == [.push])
        #expect(Interleaver.antagonists(of: [.legs]).isEmpty)
    }
}
