import Foundation

/// What a set mainly trains. `neural` work goes first in a session and pairs only with mobility or antagonists.
public enum Demand: String, CaseIterable, Codable, Sendable {
    case neural, strength, power, endurance, hypertrophy, mobility, rehab

    /// Full hard sets for load-spike warnings, and what a weak day or the finger gate lightens.
    public var isIntense: Bool { [.neural, .strength, .power, .hypertrophy].contains(self) }
    /// Dosed for the tissue, not the day: readiness and load rules leave it alone.
    public var isTissueDosed: Bool { [.rehab, .mobility].contains(self) }
}

/// Timed steps run an interval timer; reps steps show a target and wait for one tap.
public enum StepMode: String, Codable, Sendable {
    case timed, reps
}

/// How a variant is loaded; picks the progression rule.
public enum LoadKind: String, Codable, Sendable {
    /// edgeLift: lift a weight from an edge (lifting block), one hand at a time.
    case bodyweight, addedKg, weight, edge, weightedEdge, band, edgeLift
}

/// One way to do an exercise with given equipment (squat: barbell | dumbbells | band | bodyweight).
public struct Variant: Hashable, Codable, Sendable {
    /// All required.
    public var equipment: Set<Equipment>
    public var load: LoadKind

    public init(equipment: Set<Equipment> = [], load: LoadKind) {
        self.equipment = equipment
        self.load = load
    }

    public static let bodyweight = Self(load: .bodyweight)
}

/// Exercise from a researched Program.
/// A session runs its strength part (fingers, lifts, mobility) and its climbing part one after the other, never mixed.
public enum SessionPart: String, CaseIterable, Codable, Sendable {
    case strength, climbing
}

public struct Exercise: Identifiable, Hashable, Codable, Sendable {
    public var id: String
    public var name: String
    public var regions: Set<Region>
    public var demand: Demand
    public var mode: StepMode
    /// Most preferred first.
    public var variants: [Variant]
    /// Regions whose active condition excludes this exercise.
    public var contraindications: Set<Region>
    public var sided: Bool
    public var cues: [String]
    public var media: URL?

    public init(
        id: String, name: String, regions: Set<Region>, demand: Demand, mode: StepMode,
        variants: [Variant] = [.bodyweight], contraindications: Set<Region> = [], sided: Bool = false,
        cues: [String] = [], media: URL? = nil
    ) {
        self.id = id
        self.name = name
        self.regions = regions
        self.demand = demand
        self.mode = mode
        self.variants = variants
        self.contraindications = contraindications
        self.sided = sided
        self.cues = cues
        self.media = media
    }

    /// Climbing when every way to do it needs a wall, board or rock; fingerboards and lifts are strength.
    public var part: SessionPart {
        variants.allSatisfy { !$0.equipment.isDisjoint(with: Equipment.climbing) } && !variants.isEmpty
            ? .climbing : .strength
    }

    /// Most preferred variant doable with `equipment`.
    public func variant(with equipment: Set<Equipment>) -> Variant? {
        variants.first { $0.equipment.isSubset(of: equipment) }
    }

    /// Equipment that would unlock a variant, to ask the user about ("Do you have access to a band?").
    public func missing(from equipment: Set<Equipment>) -> [Set<Equipment>] {
        variant(with: equipment) == nil ? variants.map { $0.equipment.subtracting(equipment) } : []
    }
}
