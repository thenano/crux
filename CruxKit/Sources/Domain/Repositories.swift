import Foundation

/// Where finished sessions are kept (Repository pattern). Newest first.
public protocol SessionLogRepository: Sendable {
    func save(_ log: SessionLog) async throws
    func logs() async throws -> [SessionLog]
    func deleteAll() async throws
}
