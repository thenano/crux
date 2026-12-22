import Foundation

/// Hard sets per region, for load-spike warnings. No weekly cap: the user doses by answering "too much" or "too little"
/// after sessions, and session length bounds a day.
public struct RegionLoad: Hashable, Sendable {
    public init() {}

    /// Hard sets one session of `item` puts on each region: full for intense work, half for endurance and rehab,
    /// none for mobility.
    public func load(of item: Prescription, exercise: Exercise) -> [Region: Double] {
        Dictionary(
            uniqueKeysWithValues: exercise.regions.map { ($0, Self.weight(exercise.demand) * Double(item.sets)) })
    }

    public static func weight(_ demand: Demand) -> Double {
        demand.isIntense ? 1 : demand == .mobility ? 0 : 0.5
    }

    /// Regions where `week` plans over `spike` times the weekly hard sets logged in the 4 weeks before `start` (2+ weeks
    /// of history needed). Spikes, not totals, are what the evidence warns about; the 30% is our assumption from Nielsen
    /// 2014 (novice runners, not significant). See design/load-research.md.
    public static let spike = 1.3
    /// Logs compared against: the 4 weeks before, needing at least 2 of them.
    static let historyDays = 28
    static let minHistoryDays = 14

    public func spikes(
        _ week: Week, logs: [SessionLog], library: [Exercise.ID: Exercise], start: Date, calendar: Calendar
    ) -> [Region] {
        let from = calendar.adding(days: -Self.historyDays, to: start)
        let window = logs.filter { $0.date < start && $0.date >= from }
        guard let first = window.map(\.date).min() else { return [] }
        let days = calendar.days(from: first, to: start)
        guard days >= Self.minHistoryDays else { return [] }
        let weeks = (Double(days) / 7).rounded(.up)
        var logged: [Region: Double] = [:]
        for set in window.flatMap(\.sets) where !set.skipped && set.side != .right {  // a right side is its left's set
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
