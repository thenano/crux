import Foundation

/// What onboarding asks: a goal people actually say. Each maps to bundled seed Programs by their goal text: the first
/// leads the plan, the rest follow as secondary. Every plan also carries the base strength and mobility seeds as
/// add-ons (design/strength-research.md).
public enum BroadGoal: String, CaseIterable, Sendable {
    case boulderHarder, routeHarder, fingers, endurance, allRound

    public var title: String {
        switch self {
        case .boulderHarder: "Boulder harder"
        case .routeHarder: "Climb harder routes"
        case .fingers: "Stronger fingers"
        case .endurance: "Last longer on routes"
        case .allRound: "Get fitter for climbing"
        }
    }

    public var seeds: [String] {
        switch self {
        case .boulderHarder:
            ["Limit bouldering power", "Maximal finger strength for bouldering and sport climbing (hangboard)"]
        case .routeHarder: ["Periodised plan to reach a harder sport grade", "Power endurance for sport climbing"]
        case .fingers:
            [
                "Maximal finger strength for bouldering and sport climbing (hangboard)",
                "Tendon-focused finger training with isometrics",
            ]
        case .endurance: ["Aerobic capacity and route endurance for climbing", "Power endurance for sport climbing"]
        case .allRound:
            ["Tendon-focused finger training with isometrics", "Aerobic capacity and route endurance for climbing"]
        }
    }

    public static let base = [
        "Antagonist and shoulder resilience for climbers, periodised base to peak with a maintenance phase",
        "Upper-body pulling strength for climbers (non-finger), periodised base to power with a maintenance phase",
        "Core strength for climbing, periodised base to strength with a maintenance phase",
        "Lower body strength and hip adductors for climbers, periodised base to power with a maintenance phase",
        "Mobility and flexibility for climbers: dynamic before climbing, static and loaded mobility after or on rest days",
    ]

    /// Offered only when its lead seed is bundled.
    public func isAvailable(in programs: [Program]) -> Bool {
        programs.contains { $0.goal == seeds[0] }
    }

    public func goals(in programs: [Program], makeID: () -> UUID) -> [Goal] {
        Self.goals(seeds, in: programs, makeID: makeID) { $0 == 0 ? .primary : .secondary }
    }

    public static func baseGoals(in programs: [Program], makeID: () -> UUID) -> [Goal] {
        goals(base, in: programs, makeID: makeID) { _ in .accessory }
    }

    /// The broad goal a saved setup was built from, read off its primary goal.
    public static func matching(_ goals: [Goal]) -> BroadGoal? {
        allCases.first { b in goals.contains { $0.role == .primary && $0.programID != nil && $0.text == b.seeds[0] } }
    }

    static func goals(_ texts: [String], in programs: [Program], makeID: () -> UUID, role: (Int) -> GoalRole)
        -> [Goal]
    {
        texts.compactMap { text in programs.first { $0.goal == text } }.enumerated().map { k, p in
            Goal(id: makeID(), text: p.goal, role: role(k), programID: p.id)
        }
    }
}
