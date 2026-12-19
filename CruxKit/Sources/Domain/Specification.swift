/// Composable predicate (Specification pattern). Used for exercise filters.
public struct Specification<Candidate>: Sendable {
    private let test: @Sendable (Candidate) -> Bool

    public init(_ test: @escaping @Sendable (Candidate) -> Bool) {
        self.test = test
    }

    public func isSatisfied(by candidate: Candidate) -> Bool {
        test(candidate)
    }

    public static func && (lhs: Self, rhs: Self) -> Self {
        Self { lhs.isSatisfied(by: $0) && rhs.isSatisfied(by: $0) }
    }

    public static func || (lhs: Self, rhs: Self) -> Self {
        Self { lhs.isSatisfied(by: $0) || rhs.isSatisfied(by: $0) }
    }

    public static prefix func ! (spec: Self) -> Self {
        Self { !spec.isSatisfied(by: $0) }
    }
}

extension Specification where Candidate == Exercise {
    /// Hard finger work in isolation: hangboard, lifting edge or campus board, outside rehab and endurance. Held back
    /// for new climbers (tendons adapt over months to years: Fröhlich 2021; practitioner: 6–12 months of climbing
    /// first, Lattice) and under-18s (growth-plate injuries are 45% of adolescent climbing injuries: Schöffl 2025).
    public static var isolatesFingers: Self {
        let tools: Set<Equipment> = ["hangboard", "portable-hangboard", "lifting-edge", "campus-board", "campus-rung"]
        return Self { exercise in
            exercise.regions.contains(.fingers) && [.strength, .power, .neural, .hypertrophy].contains(exercise.demand)
                && exercise.variants.contains { !$0.equipment.isDisjoint(with: tools) }
        }
    }

    /// Some variant is doable with this equipment.
    public static func available(with equipment: Set<Equipment>) -> Self {
        Self { $0.variant(with: equipment) != nil }
    }

    public static func loads(_ region: Region) -> Self {
        Self { $0.regions.contains(region) }
    }

    public static func demand(_ demand: Demand) -> Self {
        Self { $0.demand == demand }
    }

    /// Loads no injured region, unless it is rehab or mobility work. Doesn't rely on the model's contraindications.
    public static func spares(_ injured: Set<Region>) -> Self {
        Self { $0.regions.isDisjoint(with: injured) || $0.demand == .rehab || $0.demand == .mobility }
    }

    /// Not contraindicated by any of these injured regions.
    public static func safe(with injured: Set<Region>) -> Self {
        Self { $0.contraindications.isDisjoint(with: injured) }
    }
}

extension Sequence {
    public func filter(_ spec: Specification<Element>) -> [Element] {
        filter(spec.isSatisfied(by:))
    }
}
