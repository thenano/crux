import Domain
import Foundation
import SwiftData

/// The one Setup, as JSON. Defaults on every attribute, nothing unique, for CloudKit.
@Model
final class StoredSetup {
    var payload = Data()

    init(payload: Data) {
        self.payload = payload
    }
}

@ModelActor
public actor SwiftDataSetupStore: SetupRepository {
    public static func inMemory() throws -> SwiftDataSetupStore {
        SwiftDataSetupStore(modelContainer: try Persistence.inMemory())
    }

    public func setup() throws -> Setup? {
        try modelContext.fetch(FetchDescriptor<StoredSetup>()).first.map {
            try JSONDecoder().decode(Setup.self, from: $0.payload)
        }
    }

    public func save(_ setup: Setup) throws {
        let payload = try JSONEncoder().encode(setup)
        if let stored = try modelContext.fetch(FetchDescriptor<StoredSetup>()).first {
            stored.payload = payload
        } else {
            modelContext.insert(StoredSetup(payload: payload))
        }
        try modelContext.save()
    }

    public func deleteAll() throws {
        try modelContext.delete(model: StoredSetup.self)
        try modelContext.save()
    }
}
