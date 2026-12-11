import Domain
import Testing

@testable import Platform

/// Integration: in-memory SwiftData.
struct SwiftDataUsageCounterTests {
    @Test func countsEachEvent() async throws {
        let container = try Persistence.inMemory()
        let counter = SwiftDataUsageCounter(modelContainer: container)
        await counter.record(.workoutSkip)
        await counter.record(.workoutSkip)
        await counter.record(.workoutBack)
        #expect(await counter.counts() == [.workoutSkip: 2, .workoutBack: 1])
        await counter.deleteAll()
        #expect(await counter.counts().isEmpty)
    }

    @Test func usageCountsHaveTheirOwnStore() {
        let configs = Persistence.configurations(inMemory: false)
        #expect(configs.map(\.name) == ["logs", "setup", "programs", "usage"])
        #expect(configs[3].schema?.entities.map(\.name) == ["StoredUsageCount"])
        #expect(configs.allSatisfy { !$0.isStoredInMemoryOnly })
    }

    @Test func sharesTheContainerWithLogs() async throws {
        let container = try Persistence.inMemory()
        await SwiftDataUsageCounter(modelContainer: container).record(.workoutDone)
        #expect(try await SwiftDataLogStore(modelContainer: container).logs().isEmpty)
        #expect(await SwiftDataUsageCounter(modelContainer: container).counts() == [.workoutDone: 1])
    }
}
