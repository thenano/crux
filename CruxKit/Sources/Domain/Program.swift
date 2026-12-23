import Foundation

/// What a phase trains (Anderson & Anderson: base, strength/power, power endurance, performance), plus rehab and
/// recovery. Crag days and plan feedback read it; names are for people only.
public enum PhaseType: String, CaseIterable, Codable, Sendable {
    case base, strength, power, powerEndurance, performance, deload, rehab

    public var title: String {
        switch self {
        case .powerEndurance: "power endurance"
        default: rawValue
        }
    }
}

/// A stage of a Program, e.g. a rehab phase or a strength block.
public struct ProgramPhase: Hashable, Codable, Sendable {
    public var name: String
    public var type: PhaseType
    public var weeks: Int
    public var sessionsPerWeek: Int
    public var items: [Prescription]
    /// When to move on ("pain ≤ 2/10 at full load").
    public var exitCriteria: String?
    /// A recovery week. Mid-Program ones give way to the Planner's shared grid; a final deload or taper stays.
    public var deload: Bool
    /// The rehab phase this one is for, when research said so.
    public var healing: RehabPhase?

    public init(
        name: String, type: PhaseType, weeks: Int, sessionsPerWeek: Int, items: [Prescription],
        exitCriteria: String? = nil, deload: Bool = false, healing: RehabPhase? = nil
    ) {
        self.name = name
        self.type = type
        self.weeks = weeks
        self.sessionsPerWeek = sessionsPerWeek
        self.items = items
        self.exitCriteria = exitCriteria
        self.deload = deload
        self.healing = healing
    }
}

/// Researched answer to a goal or condition: exercises, dosing by phase, and the evidence behind them.
public struct Program: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    public var goal: String
    public var exercises: [Exercise]
    public var phases: [ProgramPhase]
    public var claims: [Claim]
    public var sources: [Source]

    public init(
        id: UUID, goal: String, exercises: [Exercise], phases: [ProgramPhase], claims: [Claim], sources: [Source]
    ) {
        self.id = id
        self.goal = goal
        self.exercises = exercises
        self.phases = phases
        self.claims = claims
        self.sources = sources
    }

    /// Changes every prescription in every phase.
    public mutating func editItems(_ edit: (inout Prescription) -> Void) {
        for p in phases.indices {
            for i in phases[p].items.indices { edit(&phases[p].items[i]) }
        }
    }

    /// Treats an injury or pain rather than building performance: at least three rehab exercises.
    public var treatsCondition: Bool {
        exercises.filter { $0.demand == .rehab }.count >= 3
    }

    /// Best grade among claims backing the exercise that cite at least one verified source.
    public func grade(of exerciseID: Exercise.ID) -> EvidenceGrade {
        let verified = Set(sources.filter(\.counts).map(\.id))
        return
            claims
            .filter { $0.exerciseIDs.contains(exerciseID) && !verified.isDisjoint(with: $0.sourceIDs) }
            .map { min($0.grade, Self.cap(sharedBy: Set($0.exerciseIDs).count)) }
            .max() ?? .unsupported
    }

    /// A claim about several exercises is weaker evidence for each one ("exercise helps" ≠ "this exercise helps").
    static func cap(sharedBy count: Int) -> EvidenceGrade {
        switch count {
        case ...1: .high
        case 2: .moderate
        default: .low
        }
    }
}
