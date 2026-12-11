import Foundation

/// User preset: a name, the equipment the user said they have there, and its edge sizes.
public struct Location: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    public var name: String
    public var equipment: Set<Equipment>
    /// Edge depths available on this location's hangboard or block.
    public var edgesMM: [Int]
    /// Equipment the user said they don't have here; not asked again.
    public var lacks: Set<Equipment>

    public init(id: UUID, name: String, equipment: Set<Equipment>, edgesMM: [Int] = [], lacks: Set<Equipment> = []) {
        self.id = id
        self.name = name
        self.equipment = equipment
        self.edgesMM = edgesMM
        self.lacks = lacks
    }

    /// What sessions here can use: the user's equipment plus household items.
    public var available: Set<Equipment> { equipment.union(Equipment.everyday) }

    /// The one item to ask about next ("Do you have a band here?"): for the first exercise in `order` that can still be
    /// unlocked, its smallest unlock with nothing already refused.
    public func question(for missing: [Exercise.ID: [Set<Equipment>]], order: [Exercise.ID]) -> Equipment? {
        for unlocks in order.compactMap({ missing[$0] }) {
            let open = unlocks.filter { $0.isDisjoint(with: lacks) }
            if let unlock = open.min(by: { $0.count < $1.count }) { return unlock.min() }
        }
        return nil
    }

    public mutating func answer(_ item: Equipment, has: Bool) {
        if has {
            equipment.insert(item)
            lacks.remove(item)
        } else {
            lacks.insert(item)
        }
    }
}
