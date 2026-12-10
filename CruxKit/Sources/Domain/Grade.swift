public enum Discipline: String, Codable, Sendable {
    case boulder, sport
}

/// Climbing grade on Font (boulder) or French (sport), ordered within its discipline.
public struct Grade: Hashable, Codable, Sendable {
    public let discipline: Discipline
    public let label: String

    public static let font = [
        "4", "5", "5+", "6A", "6A+", "6B", "6B+", "6C", "6C+", "7A", "7A+", "7B", "7B+",
        "7C", "7C+", "8A", "8A+", "8B", "8B+", "8C", "8C+", "9A",
    ]
    public static let french = [
        "5a", "5b", "5c", "6a", "6a+", "6b", "6b+", "6c", "6c+", "7a", "7a+", "7b", "7b+",
        "7c", "7c+", "8a", "8a+", "8b", "8b+", "8c", "8c+", "9a", "9a+", "9b", "9b+", "9c",
    ]

    /// Nil if the label isn't on the discipline's scale.
    public init?(_ label: String, _ discipline: Discipline) {
        guard Self.scale(discipline).contains(label) else { return nil }
        self.discipline = discipline
        self.label = label
    }

    public var rank: Int { Self.scale(discipline).firstIndex(of: label)! }

    private static func scale(_ discipline: Discipline) -> [String] {
        discipline == .boulder ? font : french
    }
}
