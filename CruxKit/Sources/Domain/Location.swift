import Foundation

/// User preset: a name, the equipment ticked for it, and its edge sizes.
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

    /// What sessions here can use: the user's equipment plus household items.
    public var available: Set<Equipment> { Equipment.implied(by: equipment).union(Equipment.everyday) }

    /// Outdoor rock: its days are open-ended climbing after a short warm-up.
    public var isCrag: Bool { name == Self.crag }

    public static let gym = "Gym"
    public static let homeBoard = "Home board"
    public static let travelKit = "Travel kit"
    public static let crag = "Crag"
    /// The places onboarding offers.
    public static let presets = [gym, homeBoard, travelKit, crag]

}
