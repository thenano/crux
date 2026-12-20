/// What the researcher is told. De-identified: no profile beyond what dosing needs.
public struct ResearchRequest: Hashable, Codable, Sendable {
    public var goal: String
    public var experience: Experience
    public var ageBand: AgeBand
    /// Active conditions as region + side + pain only.
    public var conditions: [ConditionSummary]
    public var equipment: Set<Equipment>

    public init(
        goal: String, experience: Experience, ageBand: AgeBand, conditions: [ConditionSummary] = [],
        equipment: Set<Equipment> = []
    ) {
        self.goal = goal
        self.experience = experience
        self.ageBand = ageBand
        self.conditions = conditions
        self.equipment = equipment
    }
}

extension ResearchRequest {
    /// Request with health data only when the user opted in for this provider; healed conditions never sent.
    public static func deidentified(
        goal: String, profile: Profile, conditions: [Condition], equipment: Set<Equipment>, shareHealth: Bool
    ) -> Self {
        Self(
            goal: goal, experience: profile.experience, ageBand: profile.ageBand,
            conditions: shareHealth ? conditions.filter(\.isActive).map(ConditionSummary.init) : [],
            equipment: equipment
        )
    }
}

public struct ConditionSummary: Hashable, Codable, Sendable {
    public var region: Region
    public var side: Side
    public var pain: Pain
    public var phase: RehabPhase

    public var isActive: Bool { phase < .healed }

    public init(_ condition: Condition) {
        region = condition.region
        side = condition.side
        pain = condition.pain
        phase = condition.phase
    }
}

/// Reviewer's view of one source.
public struct SourceAssessment: Hashable, Codable, Sendable {
    public var sourceID: Source.ID
    public var kind: SourceKind
    public var peerReviewed: Bool
    public var sampleSize: Int?
    public var conflictsOfInterest: Bool
    /// False for predatory venues, fabricated or misrepresented sources.
    public var credible: Bool
    public var note: String

    public init(
        sourceID: Source.ID, kind: SourceKind, peerReviewed: Bool, sampleSize: Int? = nil,
        conflictsOfInterest: Bool = false, credible: Bool, note: String = ""
    ) {
        self.sourceID = sourceID
        self.kind = kind
        self.peerReviewed = peerReviewed
        self.sampleSize = sampleSize
        self.conflictsOfInterest = conflictsOfInterest
        self.credible = credible
        self.note = note
    }
}

/// Independent second opinion: source assessments and a grade per claim (by index).
public struct Review: Hashable, Codable, Sendable {
    public var sources: [SourceAssessment]
    public var claimGrades: [EvidenceGrade]

    public init(sources: [SourceAssessment], claimGrades: [EvidenceGrade]) {
        self.sources = sources
        self.claimGrades = claimGrades
    }
}

/// Where a direct research run is, in order.
public enum ResearchStep: Hashable, Sendable {
    /// Claude searches and writes the program: the long part.
    case reading
    case checking(done: Int, of: Int)
    /// A separate Claude pass grades the claims.
    case reviewing
}

/// Produces a Program with claims and sources for a goal (Strategy: remote model, handoff, fake).
public protocol Researcher: Sendable {
    /// Reports each step it reaches through `progress`.
    func research(_ request: ResearchRequest, progress: @escaping @Sendable (ResearchStep) -> Void) async throws
        -> Program
}

extension Researcher {
    public func research(_ request: ResearchRequest) async throws -> Program {
        try await research(request) { _ in }
    }
}

/// Deterministic source check (DOI/URL resolves, metadata matches, not retracted).
public protocol SourceVerifier: Sendable {
    func verify(_ source: Source) async -> Verification
}

/// Separate model pass that judges sources and grades claims.
public protocol SourceReviewer: Sendable {
    func review(_ program: Program) async throws -> Review
}

/// Research through the user's Claude app, one paste at a time (Strategy: Platform does it, tests fake it).
public protocol ResearchHandoff: Sendable {
    func prompt(for request: ResearchRequest) throws -> String
    /// The pasted research reply, decoded, gated and with its sources verified.
    func paste(_ reply: String) async throws -> any PastedResearch
}

/// A pasted Program waiting for its independent review.
public protocol PastedResearch: Sendable {
    func reviewPrompt() throws -> String
    /// Applies the pasted review through the gate; the result still needs the user's approval.
    func finish(review: String, for request: ResearchRequest) throws -> Program
}
