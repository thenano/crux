import Foundation

/// Rehab phase, ordered from injury to recovery.
public enum RehabPhase: Int, CaseIterable, Codable, Sendable, Comparable {
    case acute, protected, loading, returning, healed

    public var next: Self { Self(rawValue: rawValue + 1) ?? .healed }

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// Signs that need a professional before any loading.
public enum RedFlag: String, CaseIterable, Codable, Sendable {
    case popHeard, numbness, swelling, deformity, nightPain, cannotBear
}

/// Injury or pain the safety filter and rehab engine act on.
public struct Condition: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    public var region: Region
    public var side: Side
    public var pain: Pain
    public var redFlags: Set<RedFlag>
    public var phase: RehabPhase
    public var mechanism: String?

    public init(
        id: UUID, region: Region, side: Side, pain: Pain, redFlags: Set<RedFlag> = [],
        phase: RehabPhase = .acute, mechanism: String? = nil
    ) {
        self.id = id
        self.region = region
        self.side = side
        self.pain = pain
        self.redFlags = redFlags
        self.phase = phase
        self.mechanism = mechanism
    }

    public var needsProfessional: Bool { !redFlags.isEmpty }
    public var isActive: Bool { phase < .healed }
}
