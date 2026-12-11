/// Weekly hard-set limit per region, shared by every Program in the plan. Starting values, to be tuned from
/// feedback (Progression, pain); lowered on regions with an active condition.
public struct RegionBudget: Hashable, Sendable {
    public var hardSetsPerWeek: [Region: Int]
    /// For regions not in `hardSetsPerWeek`.
    public var otherRegions: Int
    public var conditionFactor: Double

    public init(hardSetsPerWeek: [Region: Int] = [.fingers: 40], otherRegions: Int = 60, conditionFactor: Double = 0.6)
    {
        self.hardSetsPerWeek = hardSetsPerWeek
        self.otherRegions = otherRegions
        self.conditionFactor = conditionFactor
    }

    public func limit(for region: Region, conditions: Set<Region>) -> Double {
        Double(hardSetsPerWeek[region] ?? otherRegions) * (conditions.contains(region) ? conditionFactor : 1)
    }

    /// Hard sets one session of `item` puts on each region: full for intense work, half for endurance and rehab,
    /// none for mobility.
    public func load(of item: Prescription, exercise: Exercise) -> [Region: Double] {
        let weight: Double =
            switch exercise.demand {
            case .neural, .strength, .power, .hypertrophy: 1
            case .endurance, .rehab: 0.5
            case .mobility: 0
            }
        return Dictionary(uniqueKeysWithValues: exercise.regions.map { ($0, weight * Double(item.sets)) })
    }
}
