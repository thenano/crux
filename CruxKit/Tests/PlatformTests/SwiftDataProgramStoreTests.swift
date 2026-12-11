import Domain
import Foundation
import SwiftData
import Testing

@testable import Platform

/// Integration: in-memory SwiftData.
struct SwiftDataProgramStoreTests {
    func program(_ goal: String) -> Program {
        Program(id: UUID(), goal: goal, exercises: [], phases: [], claims: [], sources: [])
    }

    @Test func savesReplacesAndDeletes() async throws {
        let store = try SwiftDataProgramStore.inMemory()
        var a = program("surf pop-up")
        try await store.save(a)
        try await store.save(program("knee"))
        a.goal = "surf pop-up power"
        try await store.save(a)
        #expect(Set(try await store.programs().map(\.goal)) == ["surf pop-up power", "knee"])
        try await store.deleteAll()
        #expect(try await store.programs().isEmpty)
    }

    @Test func researchedProgramsNeverSync() {
        let config = Persistence.configurations(inMemory: false).first { $0.name == "programs" }
        #expect(config?.schema?.entities.map(\.name) == ["StoredProgram"])
        #expect(
            config.map { String(describing: $0.cloudKitDatabase) }
                == String(describing: ModelConfiguration.CloudKitDatabase.none)
        )
    }
}
