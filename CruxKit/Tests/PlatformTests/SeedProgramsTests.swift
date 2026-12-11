import Domain
import Foundation
import Testing

@testable import Platform

struct SeedProgramsTests {
    @Test func bundledSeedsLoadAndPassTheGate() throws {
        let programs = try SeedPrograms.load()
        #expect(programs.count == 13)
        #expect(Set(programs.map(\.id)).count == 13)
        #expect(programs.allSatisfy { p in p.exercises.contains { p.grade(of: $0.id) > .unsupported } })
        #expect(programs.map(\.goal).contains("A2 pulley strain rehab and return to climbing"))
    }

    @Test func invalidSeedIsRejected() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        var program = try #require(try SeedPrograms.load().first)
        program.phases[0].weeks = 0
        try JSONEncoder().encode(program).write(to: dir.appending(path: "bad.json"))
        try Data("ignored".utf8).write(to: dir.appending(path: "notes.txt"))
        #expect(throws: GateError.self) { try SeedPrograms.load(from: dir) }
    }
}
