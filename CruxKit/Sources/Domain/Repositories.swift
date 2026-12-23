import Foundation

/// Where finished sessions are kept (Repository pattern). Newest first.
public protocol SessionLogRepository: Sendable {
    func save(_ log: SessionLog) async throws
    func logs() async throws -> [SessionLog]
    /// The stored text of sessions `logs` can't read, so an export leaves none out.
    func unread() async throws -> [String]
    func deleteAll() async throws
}

/// Programs researched on this device (seeds are bundled, not stored).
public protocol ProgramRepository: Sendable {
    func programs() async throws -> [Program]
    /// The stored text of Programs `programs` can't read.
    func unread() async throws -> [String]
    func save(_ program: Program) async throws
    func deleteAll() async throws
}
