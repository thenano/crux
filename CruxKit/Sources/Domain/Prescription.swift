/// Per-set work: a rep target or a hold/interval time.
public enum Dose: Hashable, Codable, Sendable {
    /// Untimed: the target is shown, one tap when done.
    case reps(Int)
    case time(Duration)
    /// Timed reps (repeaters 7:3): `reps` holds of `on`, `off` between them.
    case intervals(reps: Int, on: Duration, off: Duration)

    /// Timed length of one set on one side; nil for untimed reps.
    public var length: Duration? {
        switch self {
        case .reps: nil
        case .time(let t): t
        case .intervals(let reps, let on, let off): on * reps + off * (reps - 1)
        }
    }

    /// Where in an interval set `elapsed` falls; nil for other doses. Past the end it stays on the last hold.
    public func interval(after elapsed: Duration) -> Interval? {
        guard case .intervals(let reps, let on, let off) = self else { return nil }
        let cycle = on + off
        let rep = min(reps, Int(elapsed / cycle) + 1)
        let into = min(elapsed - cycle * (rep - 1), on)
        if rep < reps, elapsed - cycle * (rep - 1) >= on {
            return Interval(rep: rep, on: false, left: cycle * rep - elapsed, length: off)
        }
        return Interval(rep: rep, on: true, left: on - into, length: on)
    }

    /// What was done when a timed set stops after `elapsed`: the time held, or the reps started.
    public func done(after elapsed: Duration) -> Dose {
        switch self {
        case .reps: self
        case .time: .time(elapsed)
        case .intervals(let reps, let on, let off):
            .intervals(reps: min(reps, Int(elapsed / (on + off)) + 1), on: on, off: off)
        }
    }
}

/// One hold or one pause inside an interval set.
public struct Interval: Equatable, Sendable {
    /// 1-based.
    public let rep: Int
    public let on: Bool
    public let left: Duration
    public let length: Duration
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

/// What the Program set out for a set, before progression changed it.
public struct Planned: Hashable, Codable, Sendable {
    public var dose: Dose
    public var load: Load

    public init(dose: Dose, load: Load) {
        self.dose = dose
        self.load = load
    }
}

extension Load {
    /// One correction step: 2.5 kg for weights and lifts (never below 0), 1 kg added or assisted; nil for
    /// bodyweight and bands, which progress by dose.
    public func stepped(up: Bool) -> Load? {
        let sign = up ? 1.0 : -1.0
        return switch self {
        case .weight(let kg): .weight(max(0, kg + 2.5 * sign))
        case .edgeLift(let mm, let kg): .edgeLift(mm: mm, kg: max(0, kg + 2.5 * sign))
        case .addedKg(let kg): .addedKg(kg + sign)
        case .edge(let mm, let kg): .edge(mm: mm, kg: kg + sign)
        case .bodyweight, .band: nil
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
    /// Interchangeable exercises for this slot (same pattern, same dose); `Variety` picks one per block.
    public var alternatives: [Exercise.ID]
    /// False for a pattern's main lift and for prehab basics: picked once per plan so load can progress.
    public var rotates: Bool
    /// The slot this fills: its first option, kept by `Variety` after a pick so a swap or removal sticks.
    public var slot: Exercise.ID {
        get { picked ?? exerciseID }
        set { picked = newValue }
    }
    var picked: Exercise.ID? = nil
    /// From a rehab or care goal: it always lands, at full dose, crag days included. Set by the plan, never stored.
    public var care = false
    /// The Program's dose and load before progression. Set by `Loading`, never stored.
    public var planned: Planned? = nil

    public init(
        exerciseID: Exercise.ID, sets: Int, dose: Dose, load: Load, rest: Duration, targetRPE: RPE,
        alternatives: [Exercise.ID] = [], rotates: Bool = true
    ) {
        self.exerciseID = exerciseID
        self.sets = sets
        self.dose = dose
        self.load = load
        self.rest = rest
        self.targetRPE = targetRPE
        self.alternatives = alternatives
        self.rotates = rotates
    }

    enum CodingKeys: String, CodingKey {
        case exerciseID, sets, dose, load, rest, targetRPE, alternatives, rotates
    }

    /// Seeds and stores written before slots decode as a rotating slot with no alternatives.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        exerciseID = try c.decode(Exercise.ID.self, forKey: .exerciseID)
        sets = try c.decode(Int.self, forKey: .sets)
        dose = try c.decode(Dose.self, forKey: .dose)
        load = try c.decode(Load.self, forKey: .load)
        rest = try c.decode(Duration.self, forKey: .rest)
        targetRPE = try c.decode(RPE.self, forKey: .targetRPE)
        alternatives = try c.decodeIfPresent([Exercise.ID].self, forKey: .alternatives) ?? []
        rotates = try c.decodeIfPresent(Bool.self, forKey: .rotates) ?? true
    }
}
