import Domain
import Foundation
import SwiftData

/// One finished session. The log is stored as JSON so the schema stays one flat record; every attribute has a
/// default and none is unique, as CloudKit sync requires.
@Model
final class StoredSessionLog {
    var id = UUID()
    var date = Date.distantPast
    var payload = Data()

    init(id: UUID, date: Date, payload: Data) {
        self.id = id
        self.date = date
        self.payload = payload
    }
}

@ModelActor
public actor SwiftDataLogStore: SessionLogRepository {
    public static func inMemory() throws -> SwiftDataLogStore {
        SwiftDataLogStore(modelContainer: try Persistence.inMemory())
    }

    /// Saving a session already stored replaces it (post-session edits).
    public func save(_ log: SessionLog) throws {
        let id = log.id
        let payload = try JSONEncoder().encode(log)
        let match = FetchDescriptor<StoredSessionLog>(predicate: #Predicate { $0.id == id })
        if let stored = try modelContext.fetch(match).first {
            stored.date = log.date
            stored.payload = payload
        } else {
            modelContext.insert(StoredSessionLog(id: id, date: log.date, payload: payload))
        }
        try modelContext.save()
    }

    /// One that no longer decodes is left out, not the lot: the rest of the history stays.
    public func logs() throws -> [SessionLog] {
        let newestFirst = FetchDescriptor<StoredSessionLog>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        return try modelContext.fetch(newestFirst).compactMap {
            try? JSONDecoder().decode(SessionLog.self, from: $0.payload)
        }
    }

    public func unread() throws -> [String] {
        try modelContext.fetch(FetchDescriptor<StoredSessionLog>()).map(\.payload).unread(as: SessionLog.self)
    }

    public func deleteAll() throws {
        try modelContext.delete(model: StoredSessionLog.self)
        try modelContext.save()
    }
}
