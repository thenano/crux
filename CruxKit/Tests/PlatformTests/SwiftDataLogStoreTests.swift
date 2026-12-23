import Domain
import Foundation
import SwiftData
import Testing

@testable import Platform

/// Integration: in-memory SwiftData.
struct SwiftDataLogStoreTests {
    enum Fixture { static let id = UUID() }

    func log(_ n: Int, day: Double) -> SessionLog {
        SessionLog(
            id: UUID(uuidString: "00000000-0000-0000-0000-00000000000\(n)")!, sessionID: Fixture.id,
            date: Date(timeIntervalSinceReferenceDate: day * 86_400),
            sets: [SetLog(exerciseID: "hang", side: .left, load: .edgeLift(mm: 20, kg: 30), dose: .time(.seconds(10)))],
            rpe: RPE(8), enjoyment: 4, volume: .right)
    }

    @Test func savesAndListsNewestFirst() async throws {
        let store = try SwiftDataLogStore.inMemory()
        try await store.save(log(1, day: 1))
        try await store.save(log(2, day: 3))
        #expect(try await store.logs() == [log(2, day: 3), log(1, day: 1)])
    }

    @Test func savingTheSameSessionAgainReplacesIt() async throws {
        let store = try SwiftDataLogStore.inMemory()
        try await store.save(log(1, day: 1))
        var edited = log(1, day: 1)
        edited.note = "felt strong"
        try await store.save(edited)
        #expect(try await store.logs() == [edited])
    }

    @Test func oneUnreadableSessionDoesNotHideTheRest() async throws {
        let container = try ModelContainer(
            for: Persistence.schema, configurations: Persistence.configurations(inMemory: true))
        let store = SwiftDataLogStore(modelContainer: container)
        try await store.save(log(1, day: 1))
        let context = ModelContext(container)
        context.insert(StoredSessionLog(id: UUID(), date: .now, payload: Data("{".utf8)))
        try context.save()
        #expect(try await store.logs() == [log(1, day: 1)])
        #expect(try await store.unread() == ["{"])
    }

    @Test func deleteAllEmptiesTheStore() async throws {
        let store = try SwiftDataLogStore.inMemory()
        try await store.save(log(1, day: 1))
        try await store.deleteAll()
        #expect(try await store.logs().isEmpty)
    }
}
