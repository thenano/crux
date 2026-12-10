import Foundation

/// User preset: a name plus the equipment available there.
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

    /// Weight can be added (vest, dumbbell, kettlebell, barbell).
    public var addsWeight: Bool {
        !equipment.isDisjoint(with: [.weightVest, .dumbbells, .kettlebell, .barbell])
    }
}
