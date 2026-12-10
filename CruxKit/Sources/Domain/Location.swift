import Foundation

/// User preset: a name plus the equipment available there.
public struct Location: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    public var name: String
    public var equipment: Set<Equipment>

    public init(id: UUID, name: String, equipment: Set<Equipment>) {
        self.id = id
        self.name = name
        self.equipment = equipment
    }
}
