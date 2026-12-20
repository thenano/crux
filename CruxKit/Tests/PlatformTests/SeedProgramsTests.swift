import Domain
import Foundation
import Testing

@testable import Platform

struct SeedProgramsTests {
    static let program = try! Handoff.draft(fromPasted: AIFixture.programJSON, id: UUID())

    @Test func decodesSortedByGoal() throws {
        var b = Self.program
        b.goal = "B"
        var a = Self.program
        a.goal = "A"
        let decoded = try SeedPrograms.decode([JSONEncoder().encode(b), JSONEncoder().encode(a)])
        #expect(decoded.map(\.goal) == ["A", "B"])
    }

    @Test func invalidSeedIsRejected() throws {
        var program = Self.program
        program.phases[0].weeks = 0
        #expect(throws: GateError.self) { try SeedPrograms.decode([JSONEncoder().encode(program)]) }
    }

    /// Integration: the shipped bundle.
    @Test func bundledSeedsLoadAndPassTheGate() throws {
        let programs = try SeedPrograms.load()
        #expect(!programs.isEmpty && Set(programs.map(\.id)).count == programs.count)
        #expect(programs.allSatisfy { p in p.exercises.contains { p.grade(of: $0.id) > .unsupported } })
    }

    /// A wrist pain can cap them: wrist and forearm work loads the wrist as well as the elbow.
    @Test func wristWorkLoadsTheWrist() throws {
        let exercises = try SeedPrograms.load().flatMap(\.exercises)
        let wrist = exercises.filter { $0.id.contains("wrist-curl") || $0.id.contains("forearm-") }
        #expect(!wrist.isEmpty && wrist.allSatisfy { $0.regions.contains(.wrists) })
        #expect(exercises.filter { $0.regions.contains(.wrists) }.allSatisfy { $0.regions.contains(.elbows) })
    }

    /// A deload phase is a deload, except a taper, which is for sends; rehab seeds keep to rehab and deloads.
    @Test func everySeedPhaseSaysWhatItTrains() throws {
        let phases = try SeedPrograms.load().flatMap(\.phases)
        #expect(phases.filter { $0.type == .deload }.allSatisfy { $0.deload })
        #expect(phases.filter { $0.deload }.allSatisfy { [.deload, .performance].contains($0.type) })
        #expect(Set(phases.map(\.type)) == Set(PhaseType.allCases))
    }
}
