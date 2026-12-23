import Foundation

/// Rehab phase, ordered from injury to recovery.
public enum RehabPhase: Int, CaseIterable, Codable, Sendable, Comparable {
    case acute, protected, loading, returning, healed

    public var next: Self { Self(rawValue: rawValue + 1) ?? .healed }
    public var previous: Self { Self(rawValue: rawValue - 1) ?? .acute }

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// What heals: progression rules differ for tendons and finger pulleys.
public enum Tissue: String, Codable, Sendable {
    case tendon, pulley
}

/// Signs that need a professional before any loading.
public enum RedFlag: String, CaseIterable, Codable, Sendable {
    case popHeard, numbness, swelling, deformity, nightPain, cannotBear
    /// Wrist: a missed scaphoid fracture (AAFP 2004) or a tendon rupture over a plate (EPL/FPL).
    case thumbTenderAfterFall, thumbWontMove
    /// Neck: signs of cord compression, an urgent referral (BJGP 2018).
    case clumsyHands

    /// Asked about every area.
    public static let shared: [RedFlag] = [.popHeard, .numbness, .swelling, .deformity, .nightPain, .cannotBear]
}

/// Something that limits training: the safety filter and rehab act on it while it's active. A chronic
/// condition (OA, back pain) is served by a care goal and limits nothing until it flares up.
public struct Condition: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    /// Nil for a pain typed somewhere not listed: only its Program says what trains it.
    public var region: Region?
    public var side: Side
    public var pain: Pain
    public var redFlags: Set<RedFlag>
    public var phase: RehabPhase
    /// The goal whose Program treats it.
    public var goalID: Goal.ID?
    public var chronic: Bool
    public var flaring: Bool
    /// Last time the user answered about it; pain logged before then has been asked about.
    public var since: Date
    /// Unset: tendon.
    public var tissue: Tissue?
    /// When the current rehab phase began; unset counts from `since`.
    public var phaseSince: Date?
    /// Next-session answers in this phase.
    public var followUps: [FollowUp]?
    /// Last time a phase suggestion was answered; only later sessions suggest again.
    public var advised: Date?

    public init(
        id: UUID, region: Region?, side: Side, pain: Pain, redFlags: Set<RedFlag> = [],
        phase: RehabPhase = .acute, goalID: Goal.ID? = nil, chronic: Bool = false,
        flaring: Bool = false, since: Date = .distantPast
    ) {
        self.id = id
        self.region = region
        self.side = side
        self.pain = pain
        self.redFlags = redFlags
        self.phase = phase
        self.goalID = goalID
        self.chronic = chronic
        self.flaring = flaring
        self.since = since
    }

    public var needsProfessional: Bool { !redFlags.isEmpty }
    public var phaseStart: Date { phaseSince ?? since }
    public var isActive: Bool { phase < .healed && (!chronic || flaring) }
    /// Chronic and quiet: pain on its region asks whether it's flaring up.
    public var isDormant: Bool { chronic && !flaring }
}
