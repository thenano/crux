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

    /// Done per hand, so each set needs a left and a right timer.
    public var isOneHanded: Bool {
        if case .edgeLift = self { true } else { false }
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
