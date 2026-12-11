/// Per-set work: a rep target or a hold/interval time.
public enum Dose: Hashable, Codable, Sendable {
    case reps(Int)
    case time(Duration)
}

public enum Load: Hashable, Codable, Sendable {
    case bodyweight
    /// Bodyweight exercise with added (positive) or assisted (negative) kg.
    case addedKg(Double)
    /// External weight only (press, row, squat).
    case weight(Double)
    /// Hang on an edge of `mm` with added (positive) or assisted (negative) kg.
    case edge(mm: Int, kg: Double)
    /// Band resistance; progresses by dose.
    case band
    /// Lift `kg` total from an edge of `mm`, one hand at a time.
    case edgeLift(mm: Int, kg: Double)

    public static let defaultEdgeMM = 20

    /// A load of `kind`: missing kg is 0; a missing or non-positive edge is `defaultEdgeMM`.
    public init(kind: LoadKind, kg: Double? = nil, edgeMM: Int? = nil) {
        let kg = kg ?? 0
        let mm = edgeMM.flatMap { $0 > 0 ? $0 : nil } ?? Self.defaultEdgeMM
        self =
            switch kind {
            case .bodyweight: .bodyweight
            case .addedKg: .addedKg(kg)
            case .weight: .weight(kg)
            case .edge, .weightedEdge: .edge(mm: mm, kg: kg)
            case .band: .band
            case .edgeLift: .edgeLift(mm: mm, kg: kg)
            }
    }

    /// Done per hand, so each set needs a left and a right timer.
    public var isOneHanded: Bool {
        if case .edgeLift = self { true } else { false }
    }

    /// Edge depth for hangs and lifts.
    public var edgeMM: Int? {
        switch self {
        case .edge(let mm, _), .edgeLift(let mm, _): mm
        default: nil
        }
    }

    /// Kg added to bodyweight (weighted calisthenics, hangs); zero otherwise.
    public var addedKg: Double {
        switch self {
        case .addedKg(let kg), .edge(_, let kg): kg
        default: 0
        }
    }
}

/// One exercise in a session.
public struct Prescription: Hashable, Codable, Sendable {
    public var exerciseID: Exercise.ID
    public var sets: Int
    public var dose: Dose
    public var load: Load
    public var rest: Duration
    public var targetRPE: RPE

    public init(exerciseID: Exercise.ID, sets: Int, dose: Dose, load: Load, rest: Duration, targetRPE: RPE) {
        self.exerciseID = exerciseID
        self.sets = sets
        self.dose = dose
        self.load = load
        self.rest = rest
        self.targetRPE = targetRPE
    }
}
