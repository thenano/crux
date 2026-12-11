import SwiftData

/// Everything stored on device. Four stores: session logs, the setup and researched Programs (may sync to the user's CloudKit private DB from M7), and
/// usage counts, which never sync: they leave only through the user's own share. The app opens them on disk (file
/// protection from the entitlement); tests and previews in memory.
public enum Persistence {
    public static let schema = Schema([
        StoredSessionLog.self, StoredUsageCount.self, StoredSetup.self, StoredProgram.self,
    ])

    public static func configurations(inMemory: Bool) -> [ModelConfiguration] {
        [
            ModelConfiguration(
                "logs", schema: Schema([StoredSessionLog.self]), isStoredInMemoryOnly: inMemory,
                cloudKitDatabase: .none),
            ModelConfiguration(
                "setup", schema: Schema([StoredSetup.self]), isStoredInMemoryOnly: inMemory,
                cloudKitDatabase: .none),
            ModelConfiguration(
                "programs", schema: Schema([StoredProgram.self]), isStoredInMemoryOnly: inMemory,
                cloudKitDatabase: .none),
            ModelConfiguration(
                "usage", schema: Schema([StoredUsageCount.self]), isStoredInMemoryOnly: inMemory,
                cloudKitDatabase: .none),
        ]
    }

    public static func inMemory() throws -> ModelContainer {
        try ModelContainer(for: schema, configurations: configurations(inMemory: true))
    }
}
