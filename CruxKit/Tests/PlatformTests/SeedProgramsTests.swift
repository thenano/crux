import Domain
import Foundation
import Testing

@testable import Platform

struct SeedProgramsTests {
    static let program = try! Handoff.program(fromPasted: AIFixture.programJSON, id: UUID())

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
}
