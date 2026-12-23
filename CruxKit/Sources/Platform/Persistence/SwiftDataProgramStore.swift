import Domain
import Foundation
import SwiftData

/// One researched Program, as JSON. Defaults on every attribute, nothing unique, for CloudKit.
@Model
final class StoredProgram {
    var id = UUID()
    var payload = Data()

    init(id: UUID, payload: Data) {
        self.id = id
        self.payload = payload
    }
}

@ModelActor
public actor SwiftDataProgramStore: ProgramRepository {
    public static func inMemory() throws -> SwiftDataProgramStore {
        SwiftDataProgramStore(modelContainer: try Persistence.inMemory())
    }

    /// One that no longer decodes (saved in an older shape) is left out, not the lot: its goal asks for research again.
    public func programs() throws -> [Program] {
        try modelContext.fetch(FetchDescriptor<StoredProgram>()).compactMap {
            try? JSONDecoder().decode(Program.self, from: $0.payload)
        }
    }

    public func unread() throws -> [String] {
        try modelContext.fetch(FetchDescriptor<StoredProgram>()).map(\.payload).unread(as: Program.self)
    }

    /// Saving a Program already stored replaces it.
    public func save(_ program: Program) throws {
        let id = program.id
        let payload = try JSONEncoder().encode(program)
        let match = FetchDescriptor<StoredProgram>(predicate: #Predicate { $0.id == id })
        if let stored = try modelContext.fetch(match).first {
            stored.payload = payload
        } else {
            modelContext.insert(StoredProgram(id: id, payload: payload))
        }
        try modelContext.save()
    }

    public func deleteAll() throws {
        try modelContext.delete(model: StoredProgram.self)
        try modelContext.save()
    }
}
