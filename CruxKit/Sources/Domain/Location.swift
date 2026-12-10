import Foundation

/// User preset: a name, the equipment the user said they have there, and its edge sizes.
public struct Location: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    public var name: String
    public var equipment: Set<Equipment>
    /// Edge depths available on this location's hangboard or block.
    public var edgesMM: [Int]

    public init(id: UUID, name: String, equipment: Set<Equipment>, edgesMM: [Int] = []) {
        self.id = id
        self.name = name
        self.equipment = equipment
        self.edgesMM = edgesMM
    }
}
