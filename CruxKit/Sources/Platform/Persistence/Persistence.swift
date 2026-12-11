import SwiftData

/// One SwiftData schema for everything stored on device. The app opens it on disk (file protection from the
/// entitlement); tests and previews in memory.
public enum Persistence {
    public static let schema = Schema([StoredSessionLog.self, StoredUsageCount.self])

    public static func inMemory() throws -> ModelContainer {
        try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    }
}
