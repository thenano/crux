/// Builds a session's runnable steps for one location: picks each exercise's most preferred variant the location
/// has, adapts the prescribed load to it, then orders sets with the Interleaver. Exercises the location can't do
/// come back in `missing`, with the equipment that would unlock them, to ask the user.
public struct SessionBuilder: Sendable {
    public struct Built: Equatable, Sendable {
        public let steps: [Step]
        public let missing: [Exercise.ID: [Set<Equipment>]]
    }

    public let library: [Exercise.ID: Exercise]
    public let location: Location
    /// Starting kg for edge lifts, from the user's max test.
    public let liftKg: Double?
    let interleaver: Interleaver

    public init(
        library: [Exercise.ID: Exercise], location: Location, liftKg: Double? = nil,
        interleaver: Interleaver = Interleaver()
    ) {
        self.library = library
        self.location = location
        self.liftKg = liftKg
        self.interleaver = interleaver
    }

    public func build(_ items: [Prescription]) throws -> Built {
        var ready: [Prescription] = []
        var missing: [Exercise.ID: [Set<Equipment>]] = [:]
        for var item in items {
            guard let exercise = library[item.exerciseID] else {
                throw InterleaverError.unknownExercise(item.exerciseID)
            }
            guard let variant = exercise.variant(with: location.equipment) else {
                missing[exercise.id] = exercise.missing(from: location.equipment)
                continue
            }
            item.load = Self.adapt(item.load, to: variant.load, edges: location.edgesMM, liftKg: liftKg)
            ready.append(item)
        }
        return Built(steps: try interleaver.steps(for: ready, library: library), missing: missing)
    }

    /// The prescribed load expressed for `kind`. Keeps edge size and added kg where they carry over; an edge snaps to
    /// the nearest available one at least as deep (easier), else the deepest.
    static func adapt(_ load: Load, to kind: LoadKind, edges: [Int], liftKg: Double?) -> Load {
        switch kind {
        case .bodyweight: return .bodyweight
        case .band: return .band
        case .addedKg: return .addedKg(load.addedKg)
        case .weight:
            if case .weight(let kg) = load { return .weight(kg) }
            return .weight(0)
        case .edge, .weightedEdge: return .edge(mm: snap(load.edgeMM, to: edges), kg: load.addedKg)
        case .edgeLift: return .edgeLift(mm: snap(load.edgeMM, to: edges), kg: liftKg ?? 0)
        }
    }

    static func snap(_ mm: Int, to edges: [Int]) -> Int {
        edges.filter { $0 >= mm }.min() ?? edges.max() ?? mm
    }
}

extension Load {
    /// Edge depth, or the 20 mm default for loads without one.
    var edgeMM: Int {
        switch self {
        case .edge(let mm, _), .edgeLift(let mm, _): mm
        default: 20
        }
    }

    /// Kg added to bodyweight (hangs, weighted calisthenics); zero otherwise.
    var addedKg: Double {
        switch self {
        case .addedKg(let kg), .edge(_, let kg): kg
        default: 0
        }
    }
}
