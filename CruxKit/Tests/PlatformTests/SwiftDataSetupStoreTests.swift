import Domain
import Foundation
import Testing

@testable import Platform

/// Integration: in-memory SwiftData.
struct SwiftDataSetupStoreTests {
    let setup = Setup(
        profile: Profile(
            ageBand: .adult, experience: .new, grades: [], days: [.tuesday], minutesPerSession: 45,
            locations: [Location(id: UUID(), name: "Home", equipment: ["hangboard"], lacks: ["rings"])]),
        goals: [Goal(id: UUID(), text: "tennis elbow", role: .rehab, programID: UUID())], locationID: nil,
        start: Date(timeIntervalSinceReferenceDate: 0))

    @Test func keepsOneSetupAndReplacesIt() async throws {
        let store = try SwiftDataSetupStore.inMemory()
        #expect(try await store.setup() == nil)
        try await store.save(setup)
        var changed = setup
        changed.use(setup.profile.locations[0].id)
        try await store.save(changed)
        #expect(try await store.setup() == changed)
        try await store.deleteAll()
        #expect(try await store.setup() == nil)
    }
}
