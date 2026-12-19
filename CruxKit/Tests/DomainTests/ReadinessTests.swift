import Foundation
import Testing

@testable import Domain

struct ReadinessTests {
    @Test func weakTakesAThirdOffHardWorkOnly() throws {
        let library = [
            "hang": Exercise(id: "hang", name: "Hang", regions: [.fingers], demand: .strength, mode: .timed),
            "rehab": Exercise(id: "rehab", name: "Rehab", regions: [.fingers], demand: .rehab, mode: .timed),
        ]
        func item(_ id: String, sets: Int) -> Prescription {
            Prescription(
                exerciseID: id, sets: sets, dose: .reps(5), load: .bodyweight, rest: .seconds(60), targetRPE: RPE(8))
        }
        let items = [item("hang", sets: 3), item("hang", sets: 1), item("rehab", sets: 3), item("unknown", sets: 3)]
        let weak = Readiness.weak.adjust(items, library: library)
        #expect(weak.map(\.sets) == [2, 1, 3, 3] && weak.map(\.targetRPE.value) == [7, 7, 8, 8])
        #expect(Readiness.strong.adjust(items, library: library) == items)
        #expect(Readiness.normal.adjust(items, library: library) == items)
        let log = SessionLog(id: UUID(), sessionID: UUID(), date: .now, readiness: .weak)
        #expect(try JSONDecoder().decode(SessionLog.self, from: JSONEncoder().encode(log)).readiness == .weak)
    }
}
