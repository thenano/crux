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

    enum CodingKeys: String, CodingKey {
        case id, name, regions, demand, mode, equipment, contraindications, sided, cues, media
    }

    /// Optional keys default so library entries stay short.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try c.decode(String.self, forKey: .id),
            name: try c.decode(String.self, forKey: .name),
            regions: try c.decode(Set<Region>.self, forKey: .regions),
            demand: try c.decode(Demand.self, forKey: .demand),
            mode: try c.decode(StepMode.self, forKey: .mode),
            equipment: try c.decodeIfPresent(Set<Equipment>.self, forKey: .equipment) ?? [],
            contraindications: try c.decodeIfPresent(Set<Region>.self, forKey: .contraindications) ?? [],
            sided: try c.decodeIfPresent(Bool.self, forKey: .sided) ?? false,
            cues: try c.decodeIfPresent([String].self, forKey: .cues) ?? [],
            media: try c.decodeIfPresent(URL.self, forKey: .media)
        )
    }
}
