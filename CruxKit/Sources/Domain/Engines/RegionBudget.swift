import Foundation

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
        Dictionary(
            uniqueKeysWithValues: exercise.regions.map { ($0, Self.weight(exercise.demand) * Double(item.sets)) })
    }

    public static func weight(_ demand: Demand) -> Double {
        switch demand {
        case .neural, .strength, .power, .hypertrophy: 1
        case .endurance, .rehab: 0.5
        case .mobility: 0
        }
    }

    /// Regions where `week` plans over `spike` times the weekly hard sets logged in the 4 weeks before `start` (2+ weeks
    /// of history needed). Spikes, not totals, are what the evidence warns about; the 30% is our assumption from Nielsen
    /// 2014 (novice runners, not significant). See design/load-research.md.
    public static let spike = 1.3

    public func spikes(
        _ week: Week, logs: [SessionLog], library: [Exercise.ID: Exercise], start: Date
    ) -> [Region] {
        let window = logs.filter { $0.date < start && $0.date >= start.addingTimeInterval(-28 * 86_400) }
        guard let first = window.map(\.date).min(), start.timeIntervalSince(first) >= 14 * 86_400 else { return [] }
        let weeks = min(4, (start.timeIntervalSince(first) / (7 * 86_400)).rounded(.up))
        var logged: [Region: Double] = [:]
        for set in window.flatMap(\.sets) where !set.skipped {
            guard let exercise = library[set.exerciseID] else { continue }
            for region in exercise.regions { logged[region, default: 0] += Self.weight(exercise.demand) }
        }
        var planned: [Region: Double] = [:]
        for item in week.sessions.flatMap(\.items) {
            guard let exercise = library[item.exerciseID] else { continue }
            planned.merge(load(of: item, exercise: exercise), uniquingKeysWith: +)
        }
        return planned.filter { region, sets in sets > 0 && sets > Self.spike * (logged[region] ?? 0) / weeks }.keys
            .sorted()
    }
}
