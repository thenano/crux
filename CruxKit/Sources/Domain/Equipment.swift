/// Open equipment vocabulary. Ids come from research output, normalized ("Resistance band" → "resistance-band").
/// Users are asked about an item when a Program needs it.
public struct Equipment: Hashable, Comparable, Codable, Sendable, ExpressibleByStringLiteral {
    public let id: String

    public init(_ name: String) {
        let normal = name.lowercased()
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .joined(separator: "-")
        id = Self.aliases[normal] ?? normal
    }

    public init(stringLiteral value: String) {
        self.init(value)
    }

    public init(from decoder: any Decoder) throws {
        self.init(try decoder.singleValueContainer().decode(String.self))
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(id)
    }

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.id < rhs.id }
}

extension Equipment {
    /// Names research uses for the same thing, folded to one id.
    static let aliases: [String: String] = [
        "resistance-band": "band", "bands": "band", "resistance-bands": "band", "dumbbells": "dumbbell",
        "weight": "weights", "kettlebells": "kettlebell", "pullup-bar": "pull-up-bar",
    ]

    /// Household items every place has; never asked about.
    public static let everyday: Set<Equipment> = [
        "water-bottle", "water-jug", "table-edge", "sturdy-table", "table", "floor", "door-frame", "doorway", "wall",
        "towel", "rolled-towel", "book", "backpack", "chair",
    ]

    /// What owning `equipment` also gives: a bouldering or spray wall is a climbing wall (ARC, limit bouldering), just
    /// not a roped one.
    public static func implied(by equipment: Set<Equipment>) -> Set<Equipment> {
        equipment.isDisjoint(with: ["bouldering-wall", "spray-wall"]) ? equipment : equipment.union(["climbing-wall"])
    }

    /// Walls, boards and rock: an exercise that only runs on these is climbing.
    public static let climbing: Set<Equipment> = [
        "climbing-wall", "bouldering-wall", "system-board", "spray-wall", "board", "treadwall", "rope-wall",
        "auto-belay", "rope", "crag", "climbing-wall-holds",
    ]

    /// What onboarding and the plan ask about, in this order.
    public static let checklist: [Equipment] = [
        "climbing-wall", "bouldering-wall", "system-board", "campus-board", "hangboard", "portable-hangboard",
        "lifting-edge", "pull-up-bar", "rings", "band", "dumbbell", "kettlebell", "barbell", "weights", "weight-belt",
        "cable-machine", "bench", "rope", "auto-belay",
    ]

    static let labels: [Equipment: String] = [
        "band": "Bands", "pull-up-bar": "Pull-up bar", "rope": "Rope + belayer", "lifting-edge": "Lifting block",
        "weights": "Weight plates",
    ]

    /// What a place could have: a bag or a crag can't hold a board or a wall.
    public static func checklist(for place: String) -> [Equipment] {
        switch place {
        case Location.travelKit: ["portable-hangboard", "lifting-edge", "band", "rings"]
        case Location.crag: ["rope", "portable-hangboard", "lifting-edge", "band", "rings"]
        default: checklist
        }
    }

    /// A starting checklist for a place the user picked; they adjust it.
    public static func defaults(for place: String) -> Set<Equipment> {
        switch place {
        case Location.gym: Set(checklist).subtracting(["portable-hangboard"])
        case Location.homeBoard: ["hangboard", "pull-up-bar", "band"]
        case Location.travelKit: ["portable-hangboard", "band"]
        case Location.crag: ["rope"]
        default: []
        }
    }

    /// "pull-up-bar" → "Pull-up bar".
    public static func label(_ item: Equipment) -> String {
        labels[item] ?? item.id.prefix(1).uppercased() + item.id.dropFirst().replacingOccurrences(of: "-", with: " ")
    }
}
