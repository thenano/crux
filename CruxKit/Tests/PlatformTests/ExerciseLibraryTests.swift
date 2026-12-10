import Domain
import Foundation
import Testing

@testable import Platform

struct ExerciseLibraryTests {
    @Test func bundledDecodes() throws {
        let library = try ExerciseLibrary.bundled()
        #expect(library.count >= 50)
        #expect(library["max-hang"]?.demand == .neural)
    }

    @Test func entriesAreComplete() throws {
        for exercise in try ExerciseLibrary.bundled().values {
            #expect(!exercise.regions.isEmpty, "\(exercise.id) loads no region")
            #expect(!exercise.cues.isEmpty, "\(exercise.id) has no cues")
        }
    }

    @Test func rehabIsNotContraindicatedByItsOwnRegion() throws {
        for exercise in try ExerciseLibrary.bundled().values where exercise.demand == .rehab {
            #expect(exercise.contraindications.isDisjoint(with: exercise.regions), "\(exercise.id)")
        }
    }

    @Test func everyRegionHasMobilityOrRehab() throws {
        let covered = try ExerciseLibrary.bundled().values
            .filter { $0.demand == .mobility || $0.demand == .rehab }
            .reduce(into: Set<Region>()) { $0.formUnion($1.regions) }
        #expect(covered.isSuperset(of: [.fingers, .elbows, .shoulders, .core, .hips]))
    }

    @Test func duplicateIDsKeepFirst() throws {
        let json =
            #"[{"id":"a","name":"One","regions":["core"],"demand":"mobility","mode":"timed"},"#
            + #"{"id":"a","name":"Two","regions":["core"],"demand":"mobility","mode":"timed"}]"#
        #expect(try ExerciseLibrary.decode(Data(json.utf8))["a"]?.name == "One")
    }
}
