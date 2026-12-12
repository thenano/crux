import Foundation
import Testing

@testable import Domain

struct SessionBuilderTests {
    static let hang = Exercise(
        id: "hang", name: "Max hang", regions: [.fingers], demand: .neural, mode: .timed,
        variants: [
            Variant(equipment: ["hangboard"], load: .edge), Variant(equipment: ["lifting-edge"], load: .edgeLift),
        ])
    static let press = Exercise(
        id: "press", name: "Shoulder press", regions: [.push], demand: .strength, mode: .reps,
        variants: [Variant(equipment: ["dumbbells"], load: .weight), Variant(equipment: ["band"], load: .band)])
    static let library = [hang.id: hang, press.id: press]

    func rx(_ id: String, _ load: Load, dose: Dose = .reps(5)) -> Prescription {
        Prescription(exerciseID: id, sets: 1, dose: dose, load: load, rest: .seconds(60), targetRPE: RPE(8))
    }

    func location(_ equipment: Set<Equipment>, edges: [Int] = []) -> Location {
        Location(id: Fixture.id, name: "Home", equipment: equipment, edgesMM: edges)
    }

    static let limit = Exercise(
        id: "limit", name: "Limit boulders", regions: [.fingers, .pull], demand: .power, mode: .timed,
        variants: [Variant(equipment: ["bouldering-wall"], load: .bodyweight)])
    static let mobility = Exercise(
        id: "hips", name: "Hip flow", regions: [.hips], demand: .mobility, mode: .timed,
        variants: [Variant(equipment: [], load: .bodyweight)])

    @Test func strengthRunsWholeBeforeClimbingAndNeverMixes() throws {
        let library = Self.library.merging([Self.limit.id: Self.limit, Self.mobility.id: Self.mobility]) { a, _ in a }
        let items = [
            rx("limit", .bodyweight, dose: .time(.seconds(240))), rx("hang", .edge(mm: 20, kg: 0)),
            rx("hips", .bodyweight, dose: .time(.seconds(30))),
        ]
        let at = location(["hangboard", "bouldering-wall"])
        let built = try SessionBuilder(library: library, location: at).build(items)
        #expect(built.steps.map(\.exerciseID) == ["hang", "hips", "limit"])
        #expect(built.steps.last?.fills == nil)
        let climbFirst = try SessionBuilder(library: library, location: at, order: [.climbing, .strength]).build(items)
        #expect(climbFirst.steps.map(\.exerciseID) == ["limit", "hang", "hips"])
    }

    @Test func usesTheFirstVariantTheLocationHas() throws {
        let built = try SessionBuilder(library: Self.library, location: location(["hangboard", "dumbbells"]))
            .build([rx("press", .weight(10))])
        #expect(built.steps.map(\.load) == [.weight(10)] && built.missing.isEmpty)
    }

    @Test func snapsEdgesToTheNearestEasierOneAvailable() throws {
        let builder = SessionBuilder(library: Self.library, location: location(["hangboard"], edges: [14, 18, 22]))
        let load = { (mm: Int) in try builder.build([rx("hang", .edge(mm: mm, kg: 5))]).steps[0].load }
        #expect(try load(20) == .edge(mm: 22, kg: 5))
        #expect(try load(18) == .edge(mm: 18, kg: 5))
        #expect(try load(30) == .edge(mm: 22, kg: 5))
        let anyEdge = SessionBuilder(library: Self.library, location: location(["hangboard"]))
        #expect(try anyEdge.build([rx("hang", .edge(mm: 20, kg: 5))]).steps[0].load == .edge(mm: 20, kg: 5))
    }

    @Test func liftingEdgeTurnsHangsIntoOneHandedLifts() throws {
        let built = try SessionBuilder(library: Self.library, location: location(["lifting-edge"]), liftKg: 32)
            .build([rx("hang", .edge(mm: 20, kg: 5), dose: .time(.seconds(10)))])
        #expect(built.steps.map(\.side) == [.left, .right])
        #expect(built.steps[0].load == .edgeLift(mm: 20, kg: 32))
    }

    @Test func otherVariantsTakeTheirOwnLoad() throws {
        let built = try SessionBuilder(library: Self.library, location: location(["band"]))
            .build([rx("press", .weight(10))])
        #expect(built.steps[0].load == .band)
        let bodyweight = Exercise(id: "squat", name: "Squat", regions: [.legs], demand: .strength, mode: .reps)
        let squat = try SessionBuilder(library: ["squat": bodyweight], location: location([]))
            .build([rx("squat", .weight(40))])
        #expect(squat.steps[0].load == .bodyweight)
        #expect(SessionBuilder.adapt(.band, to: .addedKg, edges: [], liftKg: nil) == .addedKg(0))
        #expect(SessionBuilder.adapt(.band, to: .weight, edges: [], liftKg: nil) == .weight(0))
        #expect(
            SessionBuilder.adapt(.edge(mm: 15, kg: 4), to: .edgeLift, edges: [], liftKg: nil)
                == .edgeLift(mm: 15, kg: 0))
        #expect(SessionBuilder.adapt(.bodyweight, to: .edge, edges: [], liftKg: nil) == .edge(mm: 20, kg: 0))
        #expect(SessionBuilder.adapt(.addedKg(3), to: .weightedEdge, edges: [], liftKg: nil) == .edge(mm: 20, kg: 3))
    }

    @Test func missingEquipmentIsReportedNotRun() throws {
        let built = try SessionBuilder(library: Self.library, location: location([]))
            .build([rx("press", .weight(10)), rx("hang", .edge(mm: 20, kg: 0))])
        #expect(built.steps.isEmpty)
        #expect(built.missing == ["press": [["dumbbells"], ["band"]], "hang": [["hangboard"], ["lifting-edge"]]])
    }

    @Test func unknownExerciseThrows() {
        #expect(throws: InterleaverError.unknownExercise("nope")) {
            try SessionBuilder(library: [:], location: location([])).build([rx("nope", .bodyweight)])
        }
    }
}
