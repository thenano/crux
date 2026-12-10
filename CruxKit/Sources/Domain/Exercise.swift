import Foundation

/// What a set mainly trains. `neural` work goes first in a session and pairs only with mobility or antagonists.
public enum Demand: String, CaseIterable, Codable, Sendable {
    case neural, strength, power, endurance, hypertrophy, mobility, rehab
}

/// Timed steps run an interval timer; reps steps show a target and wait for one tap.
public enum StepMode: String, Codable, Sendable {
    case timed, reps
}

/// Library entry. Decoded from bundled JSON.
public struct Exercise: Identifiable, Hashable, Codable, Sendable {
    public let id: String
    public var name: String
    public var regions: Set<Region>
    public var demand: Demand
    public var mode: StepMode
    /// All required.
    public var equipment: Set<Equipment>
    /// Regions whose active condition excludes this exercise.
    public var contraindications: Set<Region>
    public var sided: Bool
    public var cues: [String]
    public var media: URL?

    public init(
        id: String, name: String, regions: Set<Region>, demand: Demand, mode: StepMode,
        equipment: Set<Equipment> = [], contraindications: Set<Region> = [], sided: Bool = false,
        cues: [String] = [], media: URL? = nil
    ) {
        self.id = id
        self.name = name
        self.regions = regions
        self.demand = demand
        self.mode = mode
        self.equipment = equipment
        self.contraindications = contraindications
        self.sided = sided
        self.cues = cues
        self.media = media
    }
}
