import Domain
import Foundation
import Observation

/// Everything the app stores, as one JSON file the user shares themselves.
public struct Export: Codable, Sendable {
    public var setup: Setup?
    public var sessions: [SessionLog]
    public var programs: [Program]
    public var usage: [String: Int]
}

/// Settings: export and delete-all over every store (setup, session logs, researched Programs, usage counts).
@MainActor @Observable
public final class DataSettings {
    public private(set) var confirmingDelete = false
    /// A delete didn't finish; some data may remain.
    public private(set) var failed = false
    let setups: any SetupRepository
    let logs: any SessionLogRepository
    let programs: any ProgramRepository
    let usage: any UsageCounter
    let erased: () -> Void

    public init(
        setups: any SetupRepository, logs: any SessionLogRepository, programs: any ProgramRepository,
        usage: any UsageCounter, erased: @escaping () -> Void
    ) {
        self.setups = setups
        self.logs = logs
        self.programs = programs
        self.usage = usage
        self.erased = erased
    }

    public func export() async throws -> Data {
        let counts = await usage.counts()
        let export = Export(
            setup: try await setups.setup(), sessions: try await logs.logs(), programs: try await programs.programs(),
            usage: Dictionary(uniqueKeysWithValues: counts.map { ($0.key.rawValue, $0.value) }))
        await usage.record(.dataExported)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(export)
    }

    public func askToDelete() { confirmingDelete = true }
    public func cancelDelete() { confirmingDelete = false }

    public func deleteAll() async {
        do {
            try await logs.deleteAll()
            try await setups.deleteAll()
            try await programs.deleteAll()
            await usage.deleteAll()
            confirmingDelete = false
            erased()
        } catch {
            failed = true
        }
    }
}
