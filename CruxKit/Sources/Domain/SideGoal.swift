import Foundation

/// Side goals onboarding offers next to the main one; each maps to a bundled seed and runs as secondary. Anything
/// else is typed and researched.
public enum SideGoal: String, CaseIterable, Sendable {
    case core, mobility, legs, wrists, endurance

    public var title: String {
        switch self {
        case .core: "Stronger core, six-pack"
        case .mobility: "More mobile"
        case .legs: "Stronger legs"
        case .wrists: "Wrists and forearms"
        case .endurance: "Aerobic fitness"
        }
    }

    public var seed: String {
        switch self {
        case .core: BroadGoal.base[2]
        case .mobility: BroadGoal.base[4]
        case .legs: BroadGoal.base[3]
        case .wrists: "Wrist and forearm strength for slopers and pinches"
        case .endurance: "Aerobic capacity and route endurance for climbing"
        }
    }

    public func isAvailable(in programs: [Program]) -> Bool { programs.contains { $0.goal == seed } }
}

extension RedFlag {
    public var title: String {
        switch self {
        case .popHeard: "Heard a pop"
        case .numbness: "Numbness or tingling"
        case .swelling: "Big swelling"
        case .deformity: "Looks out of shape"
        case .nightPain: "Wakes me at night"
        case .cannotBear: "Can't grip or bear weight"
        case .thumbTenderAfterFall: "Fell on my hand, base of the thumb is tender"
        case .thumbWontMove: "Thumb suddenly can't bend or lift"
        case .clumsyHands: "Weak or clumsy hands, or unsteady walking"
        }
    }
}
