/// Holds the user's AI provider key. Never logged or persisted elsewhere.
public protocol KeyStore: Sendable {
    func save(_ key: String) throws
    func load() throws -> String?
    func delete() throws
}
