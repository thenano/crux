import Foundation

/// Where finished sessions are kept (Repository pattern). Newest first.
public protocol SessionLogRepository: Sendable {
    func save(_ log: SessionLog) async throws
    func logs() async throws -> [SessionLog]
    func deleteAll() async throws
}

/// Programs researched on this device (seeds are bundled, not stored).
public protocol ProgramRepository: Sendable {
    func programs() async throws -> [Program]
    func save(_ program: Program) async throws
    func deleteAll() async throws
}
