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
    /// Which part runs first.
    public let order: [SessionPart]
    let interleaver: Interleaver

    public init(
        library: [Exercise.ID: Exercise], location: Location, liftKg: Double? = nil,
        order: [SessionPart] = SessionPart.allCases, interleaver: Interleaver = Interleaver()
    ) {
        self.order = order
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
            guard let variant = exercise.variant(with: location.available) else {
                missing[exercise.id] = exercise.missing(from: location.available)
                continue
            }
            item.load = Self.adapt(item.load, to: variant.load, edges: location.edgesMM, liftKg: liftKg)
            ready.append(item)
        }
        // Each part is interleaved on its own, so a part runs whole before the next.
        let steps = try order.flatMap { part in
            try interleaver.steps(for: ready.filter { library[$0.exerciseID]!.part == part }, library: library)
        }
        return Built(steps: steps, missing: missing)
    }

    /// The prescribed load expressed for `kind`. Keeps edge size and added kg where they carry over; an edge snaps to
    /// the nearest available one at least as deep (easier), else the deepest.
    static func adapt(_ load: Load, to kind: LoadKind, edges: [Int], liftKg: Double?) -> Load {
        switch kind {
        case .bodyweight: return .bodyweight
        case .band: return .band
        case .weight:
            if case .weight(let kg) = load { return .weight(kg) }
            return .weight(0)
        case .addedKg, .edge, .weightedEdge, .edgeLift:
            let mm = snap(load.edgeMM ?? Load.defaultEdgeMM, to: edges)
            return Load(kind: kind, kg: kind == .edgeLift ? liftKg : load.addedKg, edgeMM: mm)
        }
    }

    static func snap(_ mm: Int, to edges: [Int]) -> Int {
        edges.filter { $0 >= mm }.min() ?? edges.max() ?? mm
    }
}
